package tw.edu.fcu.campus.safety;

import org.springframework.context.ApplicationEventPublisher;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.common.events.TeamEvents.EngagementClosed;
import tw.edu.fcu.campus.config.DemoClock;
import tw.edu.fcu.campus.notify.NotificationService;

import java.time.Instant;
import java.util.*;

/**
 * 檢舉與封鎖（FR-19）、檢舉處理與停權（FR-24）。
 * <ul>
 * <li>只能檢舉自己看得到的對話裡、別人傳的文字訊息。檢舉當下複製那一則的內容：管理員只看得到被檢舉的那一則，沒有瀏覽整段對話的 API。</li>
 * <li>封鎖是單方面的：被封鎖的人不會收到通知。兩人之間還在等回覆的申請或邀請，封鎖時一起取消（不計入任何人的回應紀錄）。</li>
 * <li>停權：之後每個請求回 403，登入也被擋；即時連線立刻斷開。他還在等回覆的申請、邀請一起取消；他開的隊伍從隊伍牆隱藏。</li>
 * <li>處理檢舉、停權、解除停權都寫進操作紀錄（event_logs）：誰、什麼時候、做了什麼、原因。</li>
 * </ul>
 */
@Service
public class SafetyService {
    public static final Map<String, String> REASONS = new LinkedHashMap<>();
    static {
        REASONS.put("HARASSMENT", "騷擾或攻擊");
        REASONS.put("SPAM", "廣告或洗版");
        REASONS.put("INAPPROPRIATE", "不當內容");
        REASONS.put("OTHER", "其他");
    }
    static final int REPORTS_PER_DAY = 20;

    /** 停權已提交：即時連線閘道收到後斷開這個人的連線 */
    public record AccountSuspended(int userId) {}

    private final Db db;
    private final DemoClock clock;
    private final NotificationService notify;
    private final AccountStatus status;
    private final AccountGuard guard;
    private final ApplicationEventPublisher events;

    public SafetyService(Db db, DemoClock clock, NotificationService notify, AccountStatus status, AccountGuard guard, ApplicationEventPublisher events) {
        this.db = db; this.clock = clock; this.notify = notify; this.status = status; this.guard = guard; this.events = events;
    }

    // ---------- 封鎖 ----------
    @Transactional
    public Map<String, Object> block(int uid, int target) {
        if (uid == target) throw ApiException.badRequest("不能封鎖自己");
        var t = db.one("SELECT id, role FROM users WHERE id = :u AND deidentified_at IS NULL", "u", target);
        if (t == null || !"STUDENT".equals(t.get("role"))) throw ApiException.notFound("找不到這位同學");
        Instant now = clock.instant();
        db.exec("INSERT INTO user_blocks (blocker_id, blocked_id, created_at) VALUES (:a, :b, :t) ON CONFLICT DO NOTHING", "a", uid, "b", target, "t", Db.ts(now));
        int closed = closePendingBetween(uid, target, now, uid);
        return Map.of("blocked", true, "closedEngagements", closed);
    }

    @Transactional
    public Map<String, Object> unblock(int uid, int target) {
        db.exec("DELETE FROM user_blocks WHERE blocker_id = :a AND blocked_id = :b", "a", uid, "b", target);
        return Map.of("blocked", false);
    }

    public List<Map<String, Object>> myBlocks(int uid) {
        return db.list("""
                SELECT b.blocked_id "userId", u.name, d.name department, col.name college, b.created_at "createdAt"
                FROM user_blocks b JOIN users u ON u.id = b.blocked_id JOIN departments d ON d.id = u.department_id JOIN colleges col ON col.id = d.college_id
                WHERE b.blocker_id = :u ORDER BY b.created_at DESC""", "u", uid);
    }

    /** 兩人之間（一方是隊長、一方是申請或被邀請的人）還在等回覆的，全部取消 */
    private int closePendingBetween(int a, int b, Instant now, Integer actor) {
        int n = 0;
        for (var e : db.list("""
                SELECT e.id, e.user_id, e.direction, r.case_id, c.owner_id, c.title
                FROM engagements e JOIN case_roles r ON r.id = e.case_role_id JOIN cases c ON c.id = r.case_id
                WHERE e.status = 'PENDING' AND ((e.user_id = :a AND c.owner_id = :b) OR (e.user_id = :b AND c.owner_id = :a))
                ORDER BY e.id FOR UPDATE OF e""", "a", a, "b", b)) n += withdraw(e, now, actor);
        return n;
    }

    private int withdraw(Map<String, Object> e, Instant now, Integer actor) {
        int id = Db.i(e.get("id"));
        if (db.exec("UPDATE engagements SET status = 'WITHDRAWN', decided_at = :t WHERE id = :id AND status = 'PENDING'", "t", Db.ts(now), "id", id) == 0) return 0;
        events.publishEvent(new EngagementClosed(id, Db.i(e.get("case_id")), Db.i(e.get("user_id")), Db.i(e.get("owner_id")), (String) e.get("direction"), "WITHDRAWN", actor, (String) e.get("title")));
        return 1;
    }

    // ---------- 檢舉 ----------
    public record ReportIn(String reason, String note, Boolean block) {}

    @Transactional
    public Map<String, Object> report(long messageId, int uid, ReportIn in) {
        String reason = in == null || in.reason() == null ? "" : in.reason().strip().toUpperCase(Locale.ROOT);
        if (!REASONS.containsKey(reason)) throw ApiException.badRequest("檢舉原因須為 HARASSMENT、SPAM、INAPPROPRIATE 或 OTHER");
        String note = in.note() == null ? "" : in.note().strip();
        if (note.length() > 300) throw ApiException.badRequest("補充說明最多 300 個字");
        var m = db.one("""
                SELECT m.id, m.conversation_id, m.sender_id, m.kind, m.body, m.created_at, m.deleted_at, m.removed_at
                FROM messages m JOIN conversation_members cm ON cm.conversation_id = m.conversation_id AND cm.user_id = :u AND cm.left_at IS NULL
                WHERE m.id = :m AND m.id > cm.since_message_id""", "m", messageId, "u", uid);
        if (m == null) throw ApiException.notFound("找不到訊息");
        if (!"TEXT".equals(m.get("kind")) || m.get("sender_id") == null) throw ApiException.badRequest("系統訊息不能檢舉");
        int sender = Db.i(m.get("sender_id"));
        if (sender == uid) throw ApiException.badRequest("不能檢舉自己的訊息");
        if (m.get("removed_at") != null) throw ApiException.conflict("REMOVED", "這則訊息已經被管理員移除");
        if (m.get("deleted_at") != null) throw ApiException.conflict("EXPIRED", "這則訊息已過保存期限，無法檢舉");
        Instant now = clock.instant();
        if (db.count("SELECT count(*) FROM message_reports WHERE reporter_id = :u AND created_at > :d", "u", uid, "d", Db.ts(now.minusSeconds(86_400))) >= REPORTS_PER_DAY)
            throw new ApiException(429, "TOO_MANY", "今天的檢舉已經達到 " + REPORTS_PER_DAY + " 則，請明天再試；緊急狀況請直接寫信給管理員");
        List<Map<String, Object>> ins = db.list("""
                INSERT INTO message_reports (message_id, conversation_id, sender_id, reporter_id, message_body, message_at, reason, note, created_at)
                VALUES (:m, :c, :s, :u, :b, :at, :r, :n, :t) ON CONFLICT (message_id, reporter_id) DO NOTHING RETURNING id""",
                "m", messageId, "c", m.get("conversation_id"), "s", sender, "u", uid, "b", m.get("body"), "at", m.get("created_at"), "r", reason, "n", note, "t", Db.ts(now));
        if (ins.isEmpty()) throw ApiException.conflict("ALREADY_REPORTED", "你已經檢舉過這則訊息，管理員會處理");
        int id = Db.i(ins.get(0).get("id"));
        boolean blocked = false;
        if (Boolean.TRUE.equals(in.block())) { block(uid, sender); blocked = true; }
        // 通知管理員：不放訊息內容，到管理頁看
        for (var a : db.list("SELECT id FROM users WHERE role = 'ADMIN' AND deidentified_at IS NULL"))
            notify.notify(Db.i(a.get("id")), "REPORT", "有一則訊息被檢舉", "原因：" + REASONS.get(reason) + "。請到管理頁的「檢舉處理」查看", "/admin");
        notify.log(uid, "message_report", id, "REPORT", "{\"reason\":\"" + reason + "\"}");
        return Map.of("id", id, "status", "OPEN", "blocked", blocked);
    }

    // ---------- 管理員：檢舉處理 ----------
    public List<Map<String, Object>> reports(String statusFilter) {
        String s = statusFilter == null || statusFilter.isBlank() ? "OPEN" : statusFilter.strip().toUpperCase(Locale.ROOT);
        if (!Set.of("OPEN", "DISMISSED", "ACTIONED", "ALL").contains(s)) throw ApiException.badRequest("status 須為 OPEN、DISMISSED、ACTIONED 或 ALL");
        return db.list("""
                SELECT r.id, r.reason, r.note, r.status, r.action, r.handler_note "handlerNote", r.created_at "createdAt", r.handled_at "handledAt",
                       h.name handler, r.reporter_id "reporterId", ru.name reporter,
                       r.message_id "messageId", r.message_body "messageBody", r.message_at "messageAt", (m.removed_at IS NOT NULL) "messageRemoved",
                       r.sender_id "senderId", su.name sender, sd.name "senderDepartment", (su.suspended_at IS NOT NULL) "senderSuspended",
                       (SELECT count(*) FROM message_reports x WHERE x.message_id = r.message_id) "sameMessageReports",
                       (SELECT count(*) FROM message_reports x WHERE x.sender_id = r.sender_id) "senderReports",
                       (SELECT count(*) FROM message_reports x WHERE x.sender_id = r.sender_id AND x.status = 'ACTIONED') "senderActioned"
                FROM message_reports r
                LEFT JOIN messages m ON m.id = r.message_id
                LEFT JOIN users h ON h.id = r.handled_by
                JOIN users ru ON ru.id = r.reporter_id
                LEFT JOIN users su ON su.id = r.sender_id LEFT JOIN departments sd ON sd.id = su.department_id
                WHERE (:s = 'ALL' OR r.status = :s)
                ORDER BY (r.status = 'OPEN') DESC, r.created_at DESC LIMIT 200""", "s", s);
    }

    public record ResolveIn(String action, String note) {}

    /** DISMISS 不成立；REMOVE 移除訊息；SUSPEND 移除訊息並停權傳訊息的人（要寫原因）。同一則訊息還沒處理的檢舉一起結案 */
    @Transactional
    public Map<String, Object> resolve(int reportId, int adminId, ResolveIn in) {
        String action = in == null || in.action() == null ? "" : in.action().strip().toUpperCase(Locale.ROOT);
        if (!Set.of("DISMISS", "REMOVE", "SUSPEND").contains(action)) throw ApiException.badRequest("處理方式須為 DISMISS、REMOVE 或 SUSPEND");
        String note = in.note() == null ? "" : in.note().strip();
        if (note.length() > 300) throw ApiException.badRequest("處理說明最多 300 個字");
        if ("SUSPEND".equals(action) && note.isEmpty()) throw ApiException.badRequest("停權要寫原因（會寄給對方）");
        var r = db.one("SELECT id, message_id, sender_id, status FROM message_reports WHERE id = :id FOR UPDATE", "id", reportId);
        if (r == null) throw ApiException.notFound("找不到這筆檢舉");
        if (!"OPEN".equals(r.get("status"))) throw ApiException.conflict("INVALID_STATE", "這筆檢舉已經處理過了");
        Instant now = clock.instant();
        Object messageId = r.get("message_id");
        if (!"DISMISS".equals(action) && messageId != null)
            db.exec("UPDATE messages SET removed_at = coalesce(removed_at, :t) WHERE id = :m", "t", Db.ts(now), "m", messageId);
        List<Map<String, Object>> closed = db.list("""
                UPDATE message_reports SET status = :st, action = :a, handled_by = :h, handled_at = :t, handler_note = :n
                WHERE status = 'OPEN' AND (id = :id OR (message_id IS NOT NULL AND message_id = :m)) RETURNING id, reporter_id""",
                "st", "DISMISS".equals(action) ? "DISMISSED" : "ACTIONED", "a", action, "h", adminId, "t", Db.ts(now), "n", note, "id", reportId, "m", messageId);
        if ("SUSPEND".equals(action) && r.get("sender_id") != null) {
            int sender = Db.i(r.get("sender_id"));
            if (!suspendedNow(sender)) suspend(sender, adminId, note);
        }
        Set<Integer> reporters = new HashSet<>();
        for (var c : closed) reporters.add(Db.i(c.get("reporter_id")));
        for (int u : reporters) notify.notify(u, "REPORT_DONE", "你的檢舉已經處理", "管理員已經看過你檢舉的訊息，謝謝你的回報", "/messages");
        notify.log(adminId, "message_report", reportId, "RESOLVE_" + action, "{\"reports\":" + closed.size() + "}");
        return Map.of("id", reportId, "action", action, "closed", closed.size());
    }

    // ---------- 管理員：停權 ----------
    public List<Map<String, Object>> findUsers(String q) {
        String kw = q == null ? "" : q.strip();
        if (kw.length() < 1) return List.of();
        return db.list("""
                SELECT u.id, u.name, u.student_no "studentNo", u.email, u.role, d.name department, u.suspended_at "suspendedAt", u.suspend_reason "suspendReason",
                       (u.email_verified_at IS NOT NULL) "emailVerified"
                FROM users u JOIN departments d ON d.id = u.department_id
                WHERE u.deidentified_at IS NULL AND (u.name ILIKE '%' || :q || '%' OR u.student_no ILIKE :q || '%' OR u.email ILIKE :q || '%')
                ORDER BY u.name LIMIT 20""", "q", kw);
    }

    public List<Map<String, Object>> suspended() {
        return db.list("""
                SELECT u.id, u.name, u.student_no "studentNo", d.name department, u.suspended_at "suspendedAt", u.suspend_reason "suspendReason", a.name "suspendedBy"
                FROM users u JOIN departments d ON d.id = u.department_id LEFT JOIN users a ON a.id = u.suspended_by
                WHERE u.suspended_at IS NOT NULL AND u.deidentified_at IS NULL ORDER BY u.suspended_at DESC""");
    }

    public record SuspendIn(String reason) {}

    @Transactional
    public Map<String, Object> suspendUser(int target, int adminId, SuspendIn in) {
        String reason = in == null || in.reason() == null ? "" : in.reason().strip();
        if (reason.isEmpty()) throw ApiException.badRequest("停權要寫原因（會寄給對方）");
        if (reason.length() > 200) throw ApiException.badRequest("停權原因最多 200 個字");
        if (target == adminId) throw ApiException.badRequest("不能停權自己");
        var u = db.one("SELECT role, suspended_at FROM users WHERE id = :u AND deidentified_at IS NULL FOR UPDATE", "u", target);
        if (u == null) throw ApiException.notFound("找不到使用者");
        if ("ADMIN".equals(u.get("role"))) throw ApiException.badRequest("管理員帳號不能停權");
        if (u.get("suspended_at") != null) throw ApiException.conflict("INVALID_STATE", "這個帳號已經停權");
        suspend(target, adminId, reason);
        return Map.of("id", target, "suspended", true);
    }

    @Transactional
    public Map<String, Object> unsuspendUser(int target, int adminId, SuspendIn in) {
        String note = in == null || in.reason() == null ? "" : in.reason().strip();
        if (note.length() > 200) throw ApiException.badRequest("說明最多 200 個字");
        if (db.exec("UPDATE users SET suspended_at = NULL, suspend_reason = NULL, suspended_by = NULL WHERE id = :u AND suspended_at IS NOT NULL", "u", target) == 0)
            throw ApiException.conflict("INVALID_STATE", "這個帳號沒有停權");
        status.forget(target);
        notify.notify(target, "ACCOUNT", "你的帳號已恢復使用", "管理員已解除停權，可以重新登入 Fomo鬆", "/account");
        notify.log(adminId, "user", target, "UNSUSPEND", json("note", note));
        return Map.of("id", target, "suspended", false);
    }

    private boolean suspendedNow(int uid) {
        return Boolean.TRUE.equals(db.scalar(Boolean.class, "SELECT suspended_at IS NOT NULL FROM users WHERE id = :u", "u", uid));
    }

    private void suspend(int target, int adminId, String reason) {
        Instant now = clock.instant();
        String r = reason.length() > 200 ? reason.substring(0, 200) : reason;
        db.exec("UPDATE users SET suspended_at = :t, suspend_reason = :r, suspended_by = :a WHERE id = :u", "t", Db.ts(now), "r", r, "a", adminId, "u", target);
        // 他送出的、等他回覆的申請與邀請一起取消（他已經不能回覆）
        for (var e : db.list("""
                SELECT e.id, e.user_id, e.direction, r.case_id, c.owner_id, c.title
                FROM engagements e JOIN case_roles r ON r.id = e.case_role_id JOIN cases c ON c.id = r.case_id
                WHERE e.status = 'PENDING' AND (e.user_id = :u OR c.owner_id = :u) ORDER BY e.id FOR UPDATE OF e""", "u", target)) withdraw(e, now, null);
        status.forget(target);
        notify.notify(target, "ACCOUNT", "你的 Fomo鬆 帳號已停權", "原因：" + r + "。如有疑問，請寫信到 " + guard.contact(), null);
        notify.log(adminId, "user", target, "SUSPEND", json("reason", r));
        events.publishEvent(new AccountSuspended(target));
    }

    static String json(String key, String value) {
        return "{\"" + key + "\":\"" + value.replace("\\", "\\\\").replace("\"", "\\\"").replaceAll("[\\x00-\\x1f]", " ") + "\"}";
    }
}
