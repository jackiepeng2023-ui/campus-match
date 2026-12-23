package tw.edu.fcu.campus.review;

import org.springframework.context.ApplicationEventPublisher;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import tw.edu.fcu.campus.cases.CaseService;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.common.events.TeamEvents.TeamEnded;
import tw.edu.fcu.campus.config.DemoClock;
import tw.edu.fcu.campus.notify.NotificationService;
import tw.edu.fcu.campus.profile.SkillProfileService;

import java.sql.Date;
import java.time.Instant;
import java.time.LocalDate;
import java.util.*;

/** 比賽結束後自動結束隊伍，以及雙盲互評（D39、D40）。2.0 的結案投票已經移除 */
@Service
public class ReviewService {
    private final Db db;
    private final DemoClock clock;
    private final NotificationService notify;
    private final CaseService cases;
    private final SkillProfileService profile;
    private final ApplicationEventPublisher events;

    public ReviewService(Db db, DemoClock clock, NotificationService notify, CaseService cases, SkillProfileService profile, ApplicationEventPublisher events) {
        this.db = db; this.clock = clock; this.notify = notify; this.cases = cases; this.profile = profile; this.events = events;
    }

    private int param(String k, int d) { Integer v = db.scalar(Integer.class, "SELECT value FROM system_params WHERE key = :k", "k", k); return v == null ? d : v; }

    // ---------- 隊伍結束 ----------
    /** CLOSED：建立每一對成員的互評列，72 小時內完成，雙盲公開 */
    private void finalizeClose(int caseId, String result, Instant now) {
        db.exec("UPDATE cases SET status = 'CLOSED', close_result = :r, closed_at = :t WHERE id = :c", "r", result, "t", Db.ts(now), "c", caseId);
        List<Integer> members = db.list("SELECT user_id FROM case_members WHERE case_id = :c", "c", caseId).stream().map(r -> Db.i(r.get("user_id"))).toList();
        Instant due = now.plusSeconds(param("review_hours", 72) * 3600L);
        for (int a : members) for (int b : members) if (a != b)
            db.exec("INSERT INTO reviews (case_id, reviewer_id, reviewee_id, due_at) VALUES (:c, :a, :b, :d) ON CONFLICT DO NOTHING", "c", caseId, "a", a, "b", b, "d", Db.ts(due));
        var c = db.one("SELECT title FROM cases WHERE id = :c", "c", caseId);
        cases.releaseMembers(caseId);
        events.publishEvent(new TeamEnded(caseId, "CLOSED", (String) c.get("title")));
        if (members.size() > 1)
            for (int m : members) notify.notify(m, "REVIEW", "比賽結束了，給隊友一點回饋", "「" + c.get("title") + "」已經結束，請在 72 小時內評價隊友；雙方都送出後才會同時公開", "/cases/" + caseId + "/review");
        // 結案證據（CASE）要等互評雙盲公開、隊友相符度達門檻才產生：見 submit() 與 reviewTimeout()
        notify.log(null, "case", caseId, "CLOSED", "{\"result\":\"" + result + "\"}");
    }

    // ---------- 互評 ----------
    public Map<String, Object> pending(int caseId, int uid) {
        var c = db.required("SELECT id, title, type, owner_id, status FROM cases WHERE id = :id", "找不到案件", "id", caseId);
        List<Map<String, Object>> rows = db.list("""
                SELECT r.id, r.reviewee_id "revieweeId", u.name, d.name department, r.due_at "dueAt", r.submitted_at "submittedAt", r.missed,
                       (u.id = c.owner_id) "isOwner", r.satisfaction, r.match_score "matchScore", r.on_time "onTime", r.communication, r.attribution_kept "attributionKept", r.comment, r.tags
                FROM reviews r JOIN users u ON u.id = r.reviewee_id JOIN departments d ON d.id = u.department_id JOIN cases c ON c.id = r.case_id
                WHERE r.case_id = :c AND r.reviewer_id = :u ORDER BY u.name""", "c", caseId, "u", uid);
        for (var r : rows) r.put("tags", splitTags((String) r.get("tags")));
        return Map.of("caseId", caseId, "caseTitle", c.get("title"), "caseType", c.get("type"), "askAttribution", "RESEARCH".equals(c.get("type")), "items", rows,
                "tagOptions", ReviewTags.options(), "maxTags", ReviewTags.MAX_PER_REVIEW);
    }

    private static List<String> splitTags(String s) { return s == null || s.isBlank() ? List.of() : Arrays.asList(s.split(",")); }

    /**
     * 一則互評。3.1 的格式：tags（最多 3 個標籤代號）＋ matchScore（相符度 1–5）。
     * 沒有 tags、但有 satisfaction 的是 2.0 的四題格式（iOS 還在用）：照舊存下四個分數，並用固定規則換算成標籤。
     */
    public record ReviewIn(Integer revieweeId, List<String> tags, Integer satisfaction, Integer matchScore, Integer onTime, Integer communication, String attributionKept, String comment) {}

    @Transactional
    public Map<String, Object> submit(int caseId, int uid, List<ReviewIn> in) {
        var c = db.required("SELECT id, type, owner_id, status FROM cases WHERE id = :id", "找不到案件", "id", caseId);
        if (!"CLOSED".equals(c.get("status"))) throw ApiException.conflict("INVALID_STATE", "結案後才能互評");
        Instant now = clock.instant();
        for (ReviewIn r : in) {
            if (r.revieweeId() == null) throw ApiException.badRequest("請指定要評的隊友");
            boolean legacy = r.tags() == null && r.satisfaction() != null;
            List<String> tags;
            if (legacy) {
                for (Integer v : Arrays.asList(r.satisfaction(), r.matchScore(), r.onTime(), r.communication()))
                    if (v == null || v < 1 || v > 5) throw ApiException.badRequest("四題評分皆須為 1–5");
                tags = ReviewTags.fromRatings(r.satisfaction(), r.onTime(), r.communication());
            } else {
                if (r.matchScore() == null || r.matchScore() < 1 || r.matchScore() > 5) throw ApiException.badRequest("「實際能力和履歷相符嗎」要回答 1–5");
                try { tags = ReviewTags.normalize(r.tags()); } catch (IllegalArgumentException e) { throw ApiException.badRequest(e.getMessage()); }
            }
            if (r.comment() != null && r.comment().length() > 500) throw ApiException.badRequest("留言最多 500 個字");
            boolean askAttr = "RESEARCH".equals(c.get("type")) && r.revieweeId() == Db.i(c.get("owner_id"));
            String attr = askAttr ? r.attributionKept() : null;
            if (askAttr && !Set.of("YES", "PARTIAL", "NO").contains(attr)) throw ApiException.badRequest("研究協作須回答成果歸屬是否兌現（YES／PARTIAL／NO）");
            int n = db.exec("""
                    UPDATE reviews SET satisfaction = :s, match_score = :m, on_time = :o, communication = :co, tags = :tg, attribution_kept = :a, comment = :cm, submitted_at = :t
                    WHERE case_id = :c AND reviewer_id = :u AND reviewee_id = :r AND submitted_at IS NULL AND NOT missed""",
                    "s", legacy ? r.satisfaction() : null, "m", r.matchScore(), "o", legacy ? r.onTime() : null, "co", legacy ? r.communication() : null,
                    "tg", String.join(",", tags), "a", attr, "cm", r.comment() == null || r.comment().isBlank() ? null : r.comment().strip(), "t", Db.ts(now),
                    "c", caseId, "u", uid, "r", r.revieweeId());
            if (n == 0) throw ApiException.conflict("INVALID_STATE", "此評價已送出、逾期或不存在");
            // 雙盲：雙方都送出才同時公開（D40）
            if (db.count("SELECT count(*) FROM reviews WHERE case_id = :c AND reviewer_id = :r AND reviewee_id = :u AND submitted_at IS NOT NULL", "c", caseId, "r", r.revieweeId(), "u", uid) > 0)
                db.exec("UPDATE reviews SET revealed_at = :t WHERE case_id = :c AND revealed_at IS NULL AND ((reviewer_id = :u AND reviewee_id = :r) OR (reviewer_id = :r AND reviewee_id = :u))",
                        "t", Db.ts(now), "c", caseId, "u", uid, "r", r.revieweeId());
        }
        notify.log(uid, "review", caseId, "SUBMIT", "{\"count\":" + in.size() + "}");
        // 互評公開後重新盤點本案成員：相符度達門檻 → 角色技能得到「已驗證」的結案證據（D55）
        if (db.count("SELECT count(*) FROM reviews WHERE case_id = :c AND revealed_at = :t", "c", caseId, "t", Db.ts(now)) > 0) profile.rebuildForCase(caseId);
        return pending(caseId, uid);
    }

    /**
     * 我收到的互評：標籤累計，加上每支隊伍收到的標籤。相符度不公開，只用來算可信度（D40、規格書第 12 節）。
     * 少於 3 人的隊伍只併入累計，不單獨列出（只有一位隊友時，等於知道是誰給的）。雙方都送出或逾時後才計入。
     */
    public Map<String, Object> received(int uid) {
        List<Map<String, Object>> rows = db.list("""
                SELECT c.id "caseId", c.title, c.closed_at "closedAt", (SELECT count(*) FROM case_members m WHERE m.case_id = c.id) members, r.tags,
                       r.comment
                FROM reviews r JOIN cases c ON c.id = r.case_id
                WHERE r.reviewee_id = :u AND r.submitted_at IS NOT NULL AND r.revealed_at IS NOT NULL ORDER BY c.closed_at DESC, r.id""", "u", uid);
        Map<String, Integer> total = new HashMap<>();
        Map<Integer, Map<String, Object>> byCase = new LinkedHashMap<>();
        Map<Integer, Map<String, Integer>> caseTags = new HashMap<>();
        Map<Integer, List<String>> caseComments = new HashMap<>();
        for (var r : rows) {
            int id = Db.i(r.get("caseId"));
            byCase.computeIfAbsent(id, k -> { Map<String, Object> m = new LinkedHashMap<>(); m.put("caseId", id); m.put("title", r.get("title")); m.put("closedAt", r.get("closedAt"));
                m.put("members", r.get("members")); m.put("n", 0); return m; }).merge("n", 1, (x, y) -> (Integer) x + 1);
            for (String t : splitTags((String) r.get("tags"))) { total.merge(t, 1, Integer::sum); caseTags.computeIfAbsent(id, k -> new HashMap<>()).merge(t, 1, Integer::sum); }
            String cm = (String) r.get("comment");
            if (cm != null && !cm.isBlank()) caseComments.computeIfAbsent(id, k -> new ArrayList<>()).add(cm);
        }
        List<Map<String, Object>> cases = new ArrayList<>();
        for (var e : byCase.entrySet()) {
            Map<String, Object> m = e.getValue();
            boolean hidden = Db.i(m.remove("members")) < 3;
            m.put("hidden", hidden);
            if (hidden) m.put("note", "少於 3 人的隊伍只併入累計，不單獨列出");
            else { m.put("tags", ReviewTags.view(caseTags.getOrDefault(e.getKey(), Map.of()))); m.put("comments", caseComments.getOrDefault(e.getKey(), List.of())); }
            cases.add(m);
        }
        Map<String, Object> overall = new LinkedHashMap<>();
        overall.put("n", rows.size()); overall.put("tags", ReviewTags.view(total));
        return Map.of("overall", overall, "cases", cases);
    }

    // ---------- 排程 ----------
    @Transactional
    public int autoClose() {
        int days = param("auto_close_days", 7);
        LocalDate today = LocalDate.now(clock);
        // 3.1：比賽結束後自動結束隊伍（取代 2.0 的結案投票）。已標記報名的算完成；成隊但沒有標記報名的算未完成。
        var rows = db.list("""
                SELECT id, competition_id, registered_at FROM cases
                WHERE status IN ('FORMED','IN_PROGRESS') AND end_date + cast(:d AS int) <= cast(:today AS date) ORDER BY id FOR NO KEY UPDATE""", "d", days, "today", today);
        for (var r : rows) {
            int caseId = Db.i(r.get("id"));
            Instant now = clock.instant();
            String result = r.get("competition_id") == null || r.get("registered_at") != null ? "COMPLETED" : "INCOMPLETE";
            db.exec("INSERT INTO close_requests (case_id, result, auto, status, requested_at, due_at, decided_at) VALUES (:c, :r, TRUE, 'PASSED', :t, :t, :t)",
                    "c", caseId, "r", result, "t", Db.ts(now));
            finalizeClose(caseId, result, now);
        }
        return rows.size();
    }

    @Transactional
    public int reviewTimeout() {
        Instant now = clock.instant();
        int missed = db.exec("UPDATE reviews SET missed = TRUE WHERE submitted_at IS NULL AND NOT missed AND due_at <= :t", "t", Db.ts(now));
        var cases = db.list("SELECT DISTINCT case_id FROM reviews WHERE submitted_at IS NOT NULL AND revealed_at IS NULL AND due_at <= :t", "t", Db.ts(now));
        db.exec("UPDATE reviews SET revealed_at = :t WHERE submitted_at IS NOT NULL AND revealed_at IS NULL AND due_at <= :t", "t", Db.ts(now));
        for (var c : cases) profile.rebuildForCase(Db.i(c.get("case_id")));
        return missed;
    }
}
