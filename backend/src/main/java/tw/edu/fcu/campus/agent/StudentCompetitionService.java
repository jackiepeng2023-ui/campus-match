package tw.edu.fcu.campus.agent;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Commitments;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.notify.NotificationService;
import tw.edu.fcu.campus.profile.SkillProfileService;

import java.net.URI;
import java.time.LocalDate;
import java.util.*;

/**
 * 學生這一側的比賽清單（3.1 第 3 批）：
 *
 * 一、想參加的比賽：學生自己選；個人頁的成長方向先列這些，沒選才列系統推薦。
 * 二、投稿比賽：清單裡沒有的比賽，學生可以投稿。先以「未上架」存進競賽資料表（source=STUDENT、review_status=PENDING），
 *     管理員核對官方公告、補上需要的技能後核准，才會出現在「找比賽」、才能用來開隊；退回要寫原因，投稿人會收到通知。
 *     只收比賽的公開資訊與官方連結，不收聯絡人的姓名、電話這類個人資料。
 */
@Service
public class StudentCompetitionService {
    private final Db db;
    private final CatalogService catalog;
    private final CompetitionAgent agent;
    private final SkillProfileService profile;
    private final NotificationService notify;

    public StudentCompetitionService(Db db, CatalogService catalog, CompetitionAgent agent, SkillProfileService profile, NotificationService notify) {
        this.db = db; this.catalog = catalog; this.agent = agent; this.profile = profile; this.notify = notify;
    }

    // ======================= 想參加的比賽 =======================
    public Set<Integer> wantedIds(int uid) {
        Set<Integer> ids = new LinkedHashSet<>();
        for (var r : db.list("SELECT w.competition_id FROM wanted_competitions w JOIN competitions c ON c.id = w.competition_id WHERE w.user_id = :u AND c.approved", "u", uid))
            ids.add(Db.i(r.get("competition_id")));
        return ids;
    }

    private int wantedLimit() { return Math.max(1, profile.param("max_wanted_competitions", 20)); }

    /** 我想參加的比賽，各自還缺哪些技能。還能報名的照報名截止日排（近的在前，沒公告日期的接在後面），已截止的排最後 */
    public Map<String, Object> wanted(int uid) {
        List<Map<String, Object>> items = new ArrayList<>(agent.fitForAll(uid, wantedIds(uid)));
        for (var m : items) m.put("wanted", true);
        items.sort(Comparator.<Map<String, Object>>comparingInt(m -> "CLOSED".equals(m.get("status")) ? 1 : 0)
                .thenComparingInt(m -> {
                    Integer left = (Integer) m.get("daysLeft");
                    return left == null ? Integer.MAX_VALUE : left < 0 ? -left : left;          // 已截止的：最近截止的在前
                })
                .thenComparing(m -> String.valueOf(m.get("name"))));
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("items", items); out.put("count", items.size()); out.put("limit", wantedLimit());
        return out;
    }

    @Transactional
    public Map<String, Object> want(int uid, int competitionId) {
        Commitments.lockUser(db, uid);                                          // 同一個人連點時，上限才算得準
        if (db.count("SELECT count(*) FROM competitions WHERE id = :c AND approved", "c", competitionId) == 0) throw ApiException.notFound("找不到這場比賽");
        boolean has = db.count("SELECT count(*) FROM wanted_competitions WHERE user_id = :u AND competition_id = :c", "u", uid, "c", competitionId) > 0;
        if (!has) {
            int limit = wantedLimit();
            if (wantedIds(uid).size() >= limit) throw ApiException.conflict("WANTED_LIMIT", "「想參加的比賽」最多 " + limit + " 場，先移除幾場再加");
            db.exec("INSERT INTO wanted_competitions (user_id, competition_id, created_at) VALUES (:u, :c, :t) ON CONFLICT DO NOTHING", "u", uid, "c", competitionId, "t", Db.ts(catalog.now()));
        }
        return Map.of("competitionId", competitionId, "wanted", true, "count", wantedIds(uid).size(), "limit", wantedLimit());
    }

    @Transactional
    public Map<String, Object> unwant(int uid, int competitionId) {
        db.exec("DELETE FROM wanted_competitions WHERE user_id = :u AND competition_id = :c", "u", uid, "c", competitionId);
        return Map.of("competitionId", competitionId, "wanted", false, "count", wantedIds(uid).size(), "limit", wantedLimit());
    }

    // ======================= 學生投稿比賽 =======================
    public record SubmitIn(String name, String organizer, String url, String applyDeadline, Integer teamMin, Integer teamMax, Boolean advisorRequired,
                           String category, String description) {}

    private int pendingLimit() { return Math.max(1, profile.param("max_pending_submissions", 3)); }

    @Transactional
    public Map<String, Object> submit(int uid, SubmitIn in) {
        Commitments.lockUser(db, uid);
        String name = in.name() == null ? "" : in.name().trim().replaceAll("\\s+", " ");
        if (name.length() < 2) throw ApiException.badRequest("請填比賽名稱");
        if (name.length() > 160) throw ApiException.badRequest("比賽名稱最多 160 個字");
        String url = officialUrl(in.url());
        String organizer = in.organizer() == null ? "" : in.organizer().trim();
        if (organizer.length() > 200) throw ApiException.badRequest("主辦單位最多 200 個字");
        String desc = in.description() == null ? "" : in.description().trim();
        if (desc.length() > 600) throw ApiException.badRequest("簡介最多 600 個字");
        LocalDate deadline = null;
        if (in.applyDeadline() != null && !in.applyDeadline().isBlank()) {
            try { deadline = LocalDate.parse(in.applyDeadline().trim()); } catch (Exception e) { throw ApiException.badRequest("報名截止日的格式是 YYYY-MM-DD"); }
            if (deadline.isBefore(catalog.today())) throw ApiException.badRequest("這場比賽的報名已經截止，不用投稿");
        }
        Integer min = in.teamMin(), max = in.teamMax();
        if ((min != null && (min < 1 || min > 50)) || (max != null && (max < 1 || max > 50))) throw ApiException.badRequest("每隊人數要在 1 到 50 之間");
        if (min != null && max != null && min > max) throw ApiException.badRequest("每隊人數的下限不能比上限大");
        String category = "跨域";
        if (in.category() != null && !in.category().isBlank()
                && db.count("SELECT count(*) FROM competitions WHERE approved AND category = :c", "c", in.category().trim()) > 0) category = in.category().trim();

        // 重複：同名，或同一個官方連結
        var same = db.list("""
                SELECT id, coalesce(nullif(short_name, ''), name) display, approved, source, review_status, submitted_by, lower(btrim(name)) = lower(:n) same_name FROM competitions
                WHERE lower(btrim(name)) = lower(:n) OR lower(btrim(coalesce(short_name, ''))) = lower(:n)
                   OR lower(regexp_replace(split_part(coalesce(url, ''), '#', 1), '/+$', '')) = :u
                   OR lower(regexp_replace(split_part(coalesce(source_url, ''), '#', 1), '/+$', '')) = :u
                ORDER BY approved DESC, id""", "n", name, "u", normalize(url));
        Integer reuse = null;
        for (var s : same) {
            boolean student = "STUDENT".equals(s.get("source"));
            if (Boolean.TRUE.equals(s.get("approved"))) throw ApiException.conflict("DUPLICATE", "這場比賽已經在「找比賽」裡了：「" + s.get("display") + "」");
            if (student && "PENDING".equals(s.get("review_status")))
                throw ApiException.conflict("DUPLICATE_PENDING", s.get("submitted_by") != null && Db.i(s.get("submitted_by")) == uid
                        ? "你已經投稿過這場比賽，正在等管理員審核" : "已經有同學投稿這場比賽，正在等管理員審核");
            if (!(student && "REJECTED".equals(s.get("review_status"))))
                throw ApiException.conflict("DUPLICATE", "清單裡已經有這場比賽，但目前沒有上架（管理員還在整理，或已經停用）");
            // 退回過的可以改好再投一次：沿用那一筆。同名的那筆優先，名稱才不會撞到
            if (reuse == null || Boolean.TRUE.equals(s.get("same_name"))) reuse = Db.i(s.get("id"));
        }
        int limit = pendingLimit();
        if (db.count("SELECT count(*) FROM competitions WHERE submitted_by = :u AND source = 'STUDENT' AND review_status = 'PENDING'", "u", uid) >= limit)
            throw ApiException.conflict("SUBMISSION_LIMIT", "你有 " + limit + " 筆投稿還在等審核，等管理員處理完再投");

        var p = Db.params("n", name, "o", organizer.isEmpty() ? null : organizer, "c", category, "u", url, "d", desc, "tmin", min, "tmax", max,
                "adv", in.advisorRequired(), "dl", deadline, "by", uid, "t", Db.ts(catalog.now()));
        int id;
        if (reuse == null) {
            id = db.jdbc.queryForObject("""
                    INSERT INTO competitions (name, organizer, category, level, url, description, team_min, team_max, advisor_required, apply_deadline,
                        source, source_url, approved, submitted_by, submitted_at, review_status, created_at)
                    VALUES (:n, :o, :c, 'NATIONAL', :u, :d, :tmin, :tmax, :adv, :dl, 'STUDENT', :u, FALSE, :by, :t, 'PENDING', :t) RETURNING id""", p, Integer.class);
        } else {
            id = reuse; p.addValue("id", id);
            db.jdbc.update("""
                    UPDATE competitions SET name = :n, organizer = :o, category = :c, url = :u, source_url = :u, description = :d, team_min = :tmin, team_max = :tmax,
                        advisor_required = :adv, apply_deadline = :dl, submitted_by = :by, submitted_at = :t, review_status = 'PENDING', review_note = NULL, reviewed_at = NULL
                    WHERE id = :id""", p);
        }
        for (var a : db.list("SELECT id FROM users WHERE role = 'ADMIN' ORDER BY id"))
            notify.notify(Db.i(a.get("id")), "COMP_SUBMIT", "有同學投稿比賽", cut("「" + name + "」等待審核。請核對官方公告、補上需要的技能後核准，或退回並說明原因", 300), "/admin");
        notify.log(uid, "competition", id, reuse == null ? "SUBMITTED" : "RESUBMITTED", null);
        return one(uid, id);
    }

    /** 我投稿過的比賽與審核結果 */
    public Map<String, Object> mine(int uid) {
        var items = db.list(SUBMISSION_SQL + " WHERE c.submitted_by = :u AND c.source = 'STUDENT' ORDER BY c.submitted_at DESC, c.id DESC", "u", uid).stream().map(this::submission).toList();
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("items", items);
        out.put("pending", (int) items.stream().filter(i -> "PENDING".equals(i.get("status"))).count());
        out.put("limit", pendingLimit());
        return out;
    }

    private Map<String, Object> one(int uid, int id) {
        return submission(db.required(SUBMISSION_SQL + " WHERE c.id = :id AND c.submitted_by = :u", "找不到這筆投稿", "id", id, "u", uid));
    }

    /** 還在等審核的投稿，本人可以收回 */
    @Transactional
    public void withdraw(int uid, int id) {
        var s = db.one("SELECT review_status, approved FROM competitions WHERE id = :id AND submitted_by = :u AND source = 'STUDENT' FOR UPDATE", "id", id, "u", uid);
        if (s == null) throw ApiException.notFound("找不到這筆投稿");
        if (!"PENDING".equals(s.get("review_status")) || Boolean.TRUE.equals(s.get("approved"))) throw ApiException.conflict("INVALID_STATE", "已經審核過的投稿不能收回");
        db.exec("DELETE FROM competitions WHERE id = :id", "id", id);
        notify.log(uid, "competition", id, "SUBMISSION_WITHDRAWN", null);
    }

    private static final String SUBMISSION_SQL = """
            SELECT c.id, c.name, c.organizer, c.url, c.apply_deadline, c.team_min, c.team_max, c.approved, c.review_status, c.review_note, c.submitted_at, c.reviewed_at
            FROM competitions c""";

    private Map<String, Object> submission(Map<String, Object> r) {
        Map<String, Object> m = new LinkedHashMap<>();
        boolean approved = Boolean.TRUE.equals(r.get("approved"));
        String rs = (String) r.get("review_status");
        m.put("id", Db.i(r.get("id"))); m.put("name", r.get("name")); m.put("organizer", r.get("organizer")); m.put("url", r.get("url"));
        m.put("applyDeadline", r.get("apply_deadline") == null ? null : r.get("apply_deadline").toString());
        m.put("teamMin", r.get("team_min")); m.put("teamMax", r.get("team_max"));
        // PENDING 等待審核、APPROVED 已上架、REJECTED 沒有通過、OFF 通過後又被管理員下架
        m.put("status", "APPROVED".equals(rs) && !approved ? "OFF" : rs);
        m.put("note", r.get("review_note"));
        m.put("submittedAt", r.get("submitted_at")); m.put("reviewedAt", r.get("reviewed_at"));
        return m;
    }

    // ======================= 管理員審核 =======================
    /** 競賽清單（管理員）每一筆多帶投稿資訊：誰投的、什麼時候、審核狀態 */
    public Map<Integer, Map<String, Object>> reviewInfo() {
        Map<Integer, Map<String, Object>> out = new HashMap<>();
        for (var r : db.list("""
                SELECT c.id, c.review_status, c.review_note, c.submitted_at, c.reviewed_at, u.name, d.name dept
                FROM competitions c LEFT JOIN users u ON u.id = c.submitted_by LEFT JOIN departments d ON d.id = u.department_id WHERE c.source = 'STUDENT'""")) {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("reviewStatus", r.get("review_status")); m.put("reviewNote", r.get("review_note"));
            m.put("submittedAt", r.get("submitted_at")); m.put("reviewedAt", r.get("reviewed_at"));
            m.put("submittedBy", r.get("name") == null ? null : r.get("name") + (r.get("dept") == null ? "" : "（" + r.get("dept") + "）"));
            out.put(Db.i(r.get("id")), m);
        }
        return out;
    }

    public Map<String, Object> adminView(int id) {
        Map<String, Object> v = catalog.view(catalog.competition(id));
        var info = reviewInfo().get(id);
        if (info != null) v.putAll(info);
        return v;
    }

    /** 管理員新增或編輯一筆比賽；存成上架時，如果是等審核的學生投稿就一併結案並通知投稿人 */
    @Transactional
    public Map<String, Object> adminSave(Integer id, CatalogService.CompIn in, int adminId) {
        Map<String, Object> v = catalog.saveCompetition(id, in, "MANUAL");
        int cid = (int) v.get("id");
        if (Boolean.TRUE.equals(v.get("approved"))) settleApproved(cid, adminId);
        notify.log(adminId, "competition", cid, id == null ? "ADMIN_CREATED" : "ADMIN_UPDATED", null);
        return adminView(cid);
    }

    /** 核准（上架）或停用（下架） */
    @Transactional
    public Map<String, Object> adminApprove(int id, boolean approved, int adminId) {
        if (approved && db.count("SELECT count(*) FROM competition_skills WHERE competition_id = :c AND importance = 'CORE'", "c", id) == 0
                && db.count("SELECT count(*) FROM competitions WHERE id = :c", "c", id) > 0)
            throw ApiException.conflict("INCOMPLETE", "這筆比賽還沒有需要的技能：請先按「編輯」核對官方公告、補上至少一項核心技能，再上架");
        catalog.approveCompetition(id, approved);
        if (approved) settleApproved(id, adminId);
        notify.log(adminId, "competition", id, approved ? "APPROVED" : "DISABLED", null);
        return adminView(id);
    }

    private void settleApproved(int id, int adminId) {
        var c = db.one("SELECT name, source, review_status, submitted_by FROM competitions WHERE id = :c FOR UPDATE", "c", id);
        if (c == null || !"STUDENT".equals(c.get("source")) || "APPROVED".equals(c.get("review_status"))) return;
        db.exec("UPDATE competitions SET review_status = 'APPROVED', review_note = NULL, reviewed_at = :t, checked_at = :d WHERE id = :c",
                "t", Db.ts(catalog.now()), "d", catalog.today(), "c", id);
        if (c.get("submitted_by") != null)
            notify.notify(Db.i(c.get("submitted_by")), "COMP_REVIEW", "你投稿的比賽上架了", cut("「" + c.get("name") + "」通過審核，現在可以在「找比賽」看到，也可以用它開隊", 300), "/competitions/" + id);
    }

    public record RejectIn(String note) {}

    /** 退回學生投稿：要寫原因，投稿人會收到 */
    @Transactional
    public Map<String, Object> adminReject(int id, RejectIn in, int adminId) {
        String note = in == null || in.note() == null ? "" : in.note().trim();
        if (note.isEmpty()) throw ApiException.badRequest("請寫退回的原因，投稿的同學會看到");
        if (note.length() > 200) throw ApiException.badRequest("退回的原因最多 200 個字");
        var c = db.one("SELECT name, source, review_status, approved, submitted_by FROM competitions WHERE id = :c FOR UPDATE", "c", id);
        if (c == null) throw ApiException.notFound("找不到競賽");
        if (!"STUDENT".equals(c.get("source")) || !"PENDING".equals(c.get("review_status")) || Boolean.TRUE.equals(c.get("approved")))
            throw ApiException.conflict("INVALID_STATE", "只有等待審核的學生投稿可以退回");
        db.exec("UPDATE competitions SET review_status = 'REJECTED', review_note = :n, reviewed_at = :t WHERE id = :c", "n", note, "t", Db.ts(catalog.now()), "c", id);
        if (c.get("submitted_by") != null)
            notify.notify(Db.i(c.get("submitted_by")), "COMP_REVIEW", "你投稿的比賽沒有通過", cut("「" + c.get("name") + "」：" + note, 300), "/competitions?submit=1");
        notify.log(adminId, "competition", id, "SUBMISSION_REJECTED", null);
        return adminView(id);
    }

    /** 還沒上架的比賽，學生看不到；例外是自己已經有隊伍連到這場比賽（上架時開的隊，之後比賽被停用） */
    public boolean linkedTo(int uid, int competitionId) {
        return db.count("SELECT count(*) FROM case_members m JOIN cases c ON c.id = m.case_id WHERE m.user_id = :u AND c.competition_id = :c", "u", uid, "c", competitionId) > 0;
    }

    // ---------- 小工具 ----------
    /** 官方連結只收 http／https 的完整網址：這個連結之後會直接顯示成可以點的連結 */
    static String officialUrl(String raw) {
        String s = raw == null ? "" : raw.trim();
        if (s.isEmpty()) throw ApiException.badRequest("請貼比賽的官方網址，管理員要用它核對");
        if (s.length() > 500) throw ApiException.badRequest("網址最多 500 個字");
        try {
            URI u = new URI(s);
            String scheme = u.getScheme() == null ? "" : u.getScheme().toLowerCase();
            if (!(scheme.equals("http") || scheme.equals("https")) || u.getHost() == null || !u.getHost().contains(".") || u.getUserInfo() != null)
                throw new IllegalArgumentException();
            return s;
        } catch (Exception e) { throw ApiException.badRequest("官方網址要是 http:// 或 https:// 開頭的完整網址"); }
    }

    /** 比對重複用：去掉 # 之後的片段與結尾的斜線，轉小寫 */
    static String normalize(String url) {
        String s = url.trim();
        int hash = s.indexOf('#');
        if (hash >= 0) s = s.substring(0, hash);
        return s.replaceAll("/+$", "").toLowerCase();
    }

    private static String cut(String s, int n) { return s.length() > n ? s.substring(0, n) : s; }
}
