package tw.edu.fcu.campus.ranking;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Commitments;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.config.DemoClock;
import tw.edu.fcu.campus.profile.SkillProfileService;
import tw.edu.fcu.campus.safety.Blocks;
import tw.edu.fcu.campus.user.StatsService;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.Date;
import java.util.HexFormat;
import java.time.LocalDate;
import java.util.*;
import java.util.stream.Collectors;

/** 把資料庫裡的角色、候選人組成引擎輸入；雙向共用同一組閘門與公式（D17） */
@Service
public class RankingService {
    private final Db db;
    private final StatsService stats;
    private final DemoClock clock;
    private final SkillProfileService profile;
    private final Blocks blocks;
    private final RankingEngine engine = new RankingEngine();
    private final ObjectMapper json = new ObjectMapper();

    public RankingService(Db db, StatsService stats, DemoClock clock, SkillProfileService profile, Blocks blocks) {
        this.db = db; this.stats = stats; this.clock = clock; this.profile = profile; this.blocks = blocks;
    }

    public RankingEngine engine() { return engine; }

    public RankingEngine.Weights weights() {
        Map<String, Double> w = new HashMap<>();
        for (var r : db.list("SELECT key, value FROM ranking_weights")) w.put((String) r.get("key"), Db.d(r.get("value")));
        return new RankingEngine.Weights(w.getOrDefault("S", .4), w.getOrDefault("T", .2), w.getOrDefault("R", .2), w.getOrDefault("P", .1), w.getOrDefault("C", .1));
    }

    // ---------- 角色 ----------
    public record RoleCtx(int roleId, int caseId, int ownerId, String caseTitle, String caseType, String roleName,
                          int headcount, int filled, int pendingInvites, RankingEngine.Role role) {}

    public RoleCtx loadRole(int roleId) {
        var r = db.required("""
                SELECT cr.id, cr.case_id, cr.role_name, cr.headcount, cr.filled_count, cr.hours_per_week,
                       c.owner_id, c.title, c.type, c.status, c.start_date, c.end_date,
                       d.name dept, col.name college,
                       (SELECT count(*) FROM engagements e WHERE e.case_role_id = cr.id AND e.direction = 'INVITE' AND e.status = 'PENDING') pending_invites
                FROM case_roles cr JOIN cases c ON c.id = cr.case_id
                JOIN users u ON u.id = c.owner_id JOIN departments d ON d.id = u.department_id JOIN colleges col ON col.id = d.college_id
                WHERE cr.id = :id""", "找不到角色", "id", roleId);
        var bands = profile.bands();
        List<RankingEngine.RoleSkill> skills = db.list("""
                SELECT rs.skill_id, s.name, rs.min_level, rs.is_required FROM case_role_skills rs JOIN skills s ON s.id = rs.skill_id
                WHERE rs.case_role_id = :id ORDER BY rs.is_required DESC, s.name""", "id", roleId).stream()
                .map(x -> new RankingEngine.RoleSkill(Db.i(x.get("skill_id")), (String) x.get("name"), Db.i(x.get("min_level")),
                        bands.minScore(Db.i(x.get("min_level"))), (Boolean) x.get("is_required")))
                .toList();
        int headcount = Db.i(r.get("headcount")), filled = Db.i(r.get("filled_count")), pend = Db.i(r.get("pending_invites"));
        var role = new RankingEngine.Role(Db.i(r.get("hours_per_week")), ((Date) r.get("start_date")).toLocalDate(), ((Date) r.get("end_date")).toLocalDate(),
                skills, (String) r.get("college"), (String) r.get("dept"), "OPEN".equals(r.get("status")), headcount - filled);
        return new RoleCtx(roleId, Db.i(r.get("case_id")), Db.i(r.get("owner_id")), (String) r.get("title"), (String) r.get("type"),
                (String) r.get("role_name"), headcount, filled, pend, role);
    }

    // ---------- 候選人 ----------
    /** open：開放被邀請（FR-03）。關掉的人不進推薦名單，但他自己申請時照常評估 */
    /** hours：履歷填的每週可投入時數；committed：還沒結束的隊伍已經佔用的時數（6-b） */
    public record UserRow(int id, String name, String college, String dept, String degree, int year, int hours, LocalDate from, LocalDate to, boolean open, int committed) {
        public int freeHours() { return Math.max(0, hours - committed); }
    }

    public List<UserRow> loadStudents(Integer onlyUserId) {
        return db.list("""
                SELECT u.id, u.name, u.degree, u.year, d.name dept, col.name college, u.open_to_invite,
                       coalesce(a.hours_per_week, 0) hours, a.available_from, a.available_to, """ + Commitments.sql("u.id", "NULL") + """
                        committed
                FROM users u JOIN departments d ON d.id = u.department_id JOIN colleges col ON col.id = d.college_id
                LEFT JOIN user_availability a ON a.user_id = u.id
                WHERE u.role = 'STUDENT' AND u.deidentified_at IS NULL
                  AND (cast(:uid AS int) IS NULL OR u.id = :uid) AND (cast(:uid AS int) IS NOT NULL OR u.suspended_at IS NULL)""", "uid", onlyUserId)
                .stream().map(r -> new UserRow(Db.i(r.get("id")), (String) r.get("name"), (String) r.get("college"), (String) r.get("dept"),
                        (String) r.get("degree"), Db.i(r.get("year")), Db.i(r.get("hours")),
                        r.get("available_from") == null ? null : ((Date) r.get("available_from")).toLocalDate(),
                        r.get("available_to") == null ? null : ((Date) r.get("available_to")).toLocalDate(), Boolean.TRUE.equals(r.get("open_to_invite")),
                        Db.i(r.get("committed")))).toList();
    }

    /** 一位學生的 Skill Profile（供引擎與三個媒合 Agent 共用）：分數、階級、可信狀態標籤 */
    public record SkillSet(Map<Integer, Integer> scores, Map<Integer, Integer> levels, Map<Integer, String> trust) {
        public static final SkillSet EMPTY = new SkillSet(Map.of(), Map.of(), Map.of());
        public int score(int skillId) { return scores.getOrDefault(skillId, 0); }
        public int level(int skillId) { return levels.getOrDefault(skillId, 0); }
    }

    public Map<Integer, SkillSet> loadSkills(Integer onlyUserId) {
        Map<Integer, SkillSet> m = new HashMap<>();
        for (var r : db.list("SELECT user_id, skill_id, score, level, trust FROM user_skills WHERE cast(:uid AS int) IS NULL OR user_id = :uid", "uid", onlyUserId)) {
            SkillSet ss = m.computeIfAbsent(Db.i(r.get("user_id")), k -> new SkillSet(new HashMap<>(), new HashMap<>(), new HashMap<>()));
            int sid = Db.i(r.get("skill_id"));
            ss.scores().put(sid, Db.i(r.get("score"))); ss.levels().put(sid, Db.i(r.get("level")));
            ss.trust().put(sid, SkillProfileService.trustLabel((String) r.get("trust")));
        }
        return m;
    }

    public RankingEngine.Candidate candidate(UserRow u, SkillSet sk, StatsService.Stats st, int ownerId, Set<Integer> members, Set<Integer> pending) {
        if (sk == null) sk = SkillSet.EMPTY;
        return new RankingEngine.Candidate(u.id(), u.name(), u.college(), u.dept(), sk.scores(), sk.levels(), sk.trust(),
                u.freeHours(), u.from(), u.to(), st.peerScore(), st.awardScore(), st.responseRate(), st.credibility(),
                u.id() == ownerId, members.contains(u.id()), pending.contains(u.id()), st.activeCases());
    }

    private RankingEngine.Candidate candidate(UserRow u, SkillSet sk, StatsService.Stats st, RoleCtx ctx, Set<Integer> members, Set<Integer> pending) {
        return candidate(u, sk, st, ctx.ownerId(), members, pending);
    }

    private Set<Integer> members(int caseId) {
        return db.list("SELECT user_id FROM case_members WHERE case_id = :c", "c", caseId).stream().map(r -> Db.i(r.get("user_id"))).collect(Collectors.toSet());
    }

    private Set<Integer> pendingForRole(int roleId) {
        return db.list("SELECT user_id FROM engagements WHERE case_role_id = :r AND status = 'PENDING'", "r", roleId).stream().map(r -> Db.i(r.get("user_id"))).collect(Collectors.toSet());
    }

    /** 單一候選人對單一角色（申請／邀請時用） */
    public RankingEngine.Result evaluateOne(int roleId, int userId) {
        RoleCtx ctx = loadRole(roleId);
        List<UserRow> us = loadStudents(userId);
        if (us.isEmpty()) throw ApiException.notFound("找不到學生");
        var levels = loadSkills(userId).get(userId);
        var st = stats.of(userId);
        return engine.evaluate(ctx.role(), candidate(us.get(0), levels, st, ctx, members(ctx.caseId()), pendingForRole(roleId)), weights());
    }

    /** 一位學生對多個缺口（隊伍牆的「適合我」）：學生的技能與統計只讀一次。不是學生（管理員）時回傳空集合。 */
    public Map<Integer, RankingEngine.Result> evaluateRoles(int userId, Collection<Integer> roleIds) {
        List<UserRow> us = loadStudents(userId);
        if (us.isEmpty() || roleIds.isEmpty()) return Map.of();
        var skills = loadSkills(userId).get(userId);
        var st = stats.of(userId);
        var w = weights();
        Map<Integer, RankingEngine.Result> out = new LinkedHashMap<>();
        for (int roleId : roleIds) {
            RoleCtx ctx = loadRole(roleId);
            out.put(roleId, engine.evaluate(ctx.role(), candidate(us.get(0), skills, st, ctx, members(ctx.caseId()), pendingForRole(roleId)), w));
        }
        return out;
    }

    /** 排序：分數高的在前；同分時手上隊伍少的在前；再同分依會員編號。最後一關不能省：少了它，名次會跟著資料庫讀出來的先後變（缺陷報告 DEF-003） */
    public static final Comparator<RankingEngine.Result> ORDER = Comparator.comparingDouble(RankingEngine.Result::score).reversed()
            .thenComparingInt(RankingEngine.Result::activeCases).thenComparingInt(RankingEngine.Result::userId);

    /** 一個職缺的完整排序。passed：通過門檻的全部人（已排好）；blocked：被擋下的（已排好，不含「自己」「已是隊員」這類） */
    public record Ranked(RoleCtx ctx, List<RankingEngine.Result> passed, List<RankingEngine.Result> blocked, Map<Integer, UserRow> byId,
                         Map<Integer, StatsService.Stats> stats, RankingEngine.Weights weights) {}

    /** 只看開放被邀請的人（FR-03）；和隊長之間有封鎖的（FR-19）、停權的（FR-24）不出現 */
    public Ranked rank(RoleCtx ctx, RankingEngine.Weights w) {
        Set<Integer> hidden = blocks.related(ctx.ownerId());
        List<UserRow> users = loadStudents(null).stream().filter(u -> u.open() && !hidden.contains(u.id())).toList();
        var levels = loadSkills(null);
        var st = stats.all(users.stream().map(UserRow::id).toList());
        Set<Integer> members = members(ctx.caseId()), pending = pendingForRole(ctx.roleId());
        Map<Integer, UserRow> byId = users.stream().collect(Collectors.toMap(UserRow::id, u -> u));
        List<RankingEngine.Result> results = users.stream()
                .map(u -> engine.evaluate(ctx.role(), candidate(u, levels.get(u.id()), st.get(u.id()), ctx, members, pending), w)).toList();
        List<RankingEngine.Result> passed = results.stream().filter(RankingEngine.Result::passed).sorted(ORDER).toList();
        List<RankingEngine.Result> blocked = results.stream().filter(r -> !r.passed() && r.blockedBy().stream().noneMatch(b -> b.startsWith("G2") || b.startsWith("G1：發案方")))
                .sorted(ORDER).toList();
        return new Ranked(ctx, passed, blocked, byId, st, w);
    }

    @Transactional
    public Map<String, Object> recommendForRole(int roleId, int requesterId, boolean isAdmin) {
        RoleCtx ctx = loadRole(roleId);
        if (ctx.ownerId() != requesterId && !isAdmin) throw ApiException.forbidden("只有發案方能查看推薦名單");
        var w = weights();
        Ranked k = rank(ctx, w);
        List<RankingEngine.Result> passed = k.passed().stream().limit(SNAPSHOT_SIZE).toList();
        List<RankingEngine.Result> blocked = k.blocked().stream().limit(10).toList();
        // 快照（FR-23）：名單跟上一份不一樣才存，舊的不覆蓋
        saveSnapshot(snapshotOf(k, null, null), "VIEW", null);
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("role", Map.of("id", roleId, "roleName", ctx.roleName(), "headcount", ctx.headcount(), "filled", ctx.filled(),
                "pendingInvites", ctx.pendingInvites(), "invitable", Math.max(0, Commitments.inviteLimit(db, ctx.headcount() - ctx.filled()) - ctx.pendingInvites()),
                "skills", ctx.role().skills()));
        out.put("weights", w);
        out.put("recommended", passed.stream().map(r -> view(r, k.byId().get(r.userId()), k.stats().get(r.userId()), isAdmin)).toList());
        out.put("blocked", blocked.stream().map(r -> view(r, k.byId().get(r.userId()), k.stats().get(r.userId()), isAdmin)).toList());
        return out;
    }

    // ---------- 推薦快照（FR-23）：只新增、不覆蓋 ----------
    static final int SNAPSHOT_SIZE = 20;

    public record SnapshotItem(int userId, int rank, double score, int activeCases, Map<String, Double> breakdown) {}
    public record Snapshot(int roleId, RankingEngine.Weights weights, int candidates, List<SnapshotItem> items) {}

    /** 前 20 名；joiner（申請或被邀請的人）不在前 20 名時另外加上，名次是他在全部通過門檻的人裡的位置 */
    Snapshot snapshotOf(Ranked k, Integer joiner, RankingEngine.Result joinerResult) {
        List<SnapshotItem> items = new ArrayList<>();
        List<RankingEngine.Result> all = k.passed();
        for (int i = 0; i < Math.min(SNAPSHOT_SIZE, all.size()); i++) items.add(item(all.get(i), i + 1));
        if (joiner != null && items.stream().noneMatch(x -> x.userId() == joiner)) {
            int idx = -1;
            for (int i = 0; i < all.size(); i++) if (all.get(i).userId() == joiner) { idx = i; break; }
            if (idx >= 0) items.add(item(all.get(idx), idx + 1));
            else if (joinerResult != null && joinerResult.passed())
                items.add(item(joinerResult, 1 + (int) all.stream().filter(p -> ORDER.compare(p, joinerResult) < 0).count()));
        }
        return new Snapshot(k.ctx().roleId(), k.weights(), all.size(), items);
    }

    private static SnapshotItem item(RankingEngine.Result r, int rank) { return new SnapshotItem(r.userId(), rank, r.score(), r.activeCases(), r.breakdown()); }

    /** 申請或邀請建立之前呼叫（建立之後這個人會變成「已在等待回覆」，就不在名單裡了） */
    public Snapshot prepareSnapshot(int roleId, int joiner, RankingEngine.Result joinerResult) {
        return snapshotOf(rank(loadRole(roleId), weights()), joiner, joinerResult);
    }

    /** 存一份快照。trigger = VIEW 時，跟這個職缺上一份快照一模一樣就不存（隊長重新整理不會一直多一份） */
    public void saveSnapshot(Snapshot s, String trigger, Integer engagementId) {
        String hash = hash(s);
        if ("VIEW".equals(trigger) && hash.equals(db.scalar(String.class,
                "SELECT list_hash FROM recommendation_snapshots WHERE case_role_id = :r ORDER BY created_at DESC, id DESC LIMIT 1", "r", s.roleId()))) return;
        try {
            int id = db.insertReturningId("""
                    INSERT INTO recommendation_snapshots (case_role_id, trigger, engagement_id, weights_json, list_hash, candidates, created_at)
                    VALUES (:r, :tr, :e, cast(:w AS jsonb), :h, :n, :t) RETURNING id""",
                    "r", s.roleId(), "tr", trigger, "e", engagementId, "w", json.writeValueAsString(weightMap(s.weights())), "h", hash, "n", s.candidates(), "t", Db.ts(clock.instant()));
            for (var i : s.items())
                db.exec("INSERT INTO recommendation_snapshot_items (snapshot_id, user_id, rank, score, active_cases, breakdown_json) VALUES (:s, :u, :k, :sc, :a, cast(:b AS jsonb))",
                        "s", id, "u", i.userId(), "k", i.rank(), "sc", i.score(), "a", i.activeCases(), "b", json.writeValueAsString(i.breakdown()));
        } catch (com.fasterxml.jackson.core.JsonProcessingException e) { throw new IllegalStateException(e); }
    }

    public static Map<String, Double> weightMap(RankingEngine.Weights w) {
        Map<String, Double> m = new LinkedHashMap<>();
        m.put("S", w.s()); m.put("T", w.t()); m.put("R", w.r()); m.put("P", w.p()); m.put("C", w.c());
        return m;
    }

    static String hash(Snapshot s) {
        StringBuilder b = new StringBuilder(weightMap(s.weights()).toString()).append('|').append(s.candidates()).append('|');
        for (var i : s.items()) b.append(i.userId()).append(':').append(i.rank()).append(':').append(i.score()).append(',');
        try { return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(b.toString().getBytes(StandardCharsets.UTF_8))); }
        catch (Exception e) { throw new IllegalStateException(e); }
    }

    /**
     * 推薦名單裡的一位。順序已經排好；full 是管理員才有的完整版。
     * 隊長（其他同學）拿到的不含：排序分數與分項、評價平均、相符度、互評分數，以及由互評算出來的那幾句理由。
     * 這些是排序用的，畫面上本來就不顯示；互評表單寫明那一題「不會公開」，所以也不能出現在回給隊長的資料裡（規格書第 12 節）。
     */
    private Map<String, Object> view(RankingEngine.Result r, UserRow u, StatsService.Stats st, boolean full) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("userId", u.id()); m.put("name", u.name()); m.put("college", u.college()); m.put("dept", u.dept());
        m.put("degree", u.degree()); m.put("year", u.year()); m.put("hoursPerWeek", u.hours());
        m.put("freeHours", u.freeHours());              // 還能投入的每週時數（扣掉其他隊伍已經佔用的）
        m.put("score", full ? r.score() : null); m.put("breakdown", full ? r.breakdown() : Map.of());
        m.put("reasons", full ? r.reasons() : publicReasons(r.reasons())); m.put("blockedBy", r.blockedBy());
        m.put("stats", full ? st.toMap() : st.toPublicMap());
        return m;
    }

    /** 由互評算出來、或會透露對方沒有公開的資料的理由：只給管理員看 */
    private static final List<String> PRIVATE_REASONS = List.of("可信度係數", "合作標籤", "尚無互評紀錄", "得獎加成");      // i18n:skip 比對用的開頭

    /** 可以給其他同學看的理由：會哪些想找的技能、每週時數、回應率、是不是跨系 */
    public static List<String> publicReasons(List<String> reasons) {
        return reasons.stream().filter(x -> PRIVATE_REASONS.stream().noneMatch(x::startsWith)).toList();
    }

    /** 學生看：推薦給我的案件（同一組閘門與公式，查詢方向相反） */
    public List<Map<String, Object>> recommendCasesForUser(int userId) {
        List<UserRow> us = loadStudents(userId);
        if (us.isEmpty()) return List.of();
        UserRow u = us.get(0);
        var levels = loadSkills(userId).get(userId);
        var st = stats.of(userId);
        var w = weights();
        List<Map<String, Object>> out = new ArrayList<>();
        for (var r : db.list("""
                SELECT cr.id FROM case_roles cr JOIN cases c ON c.id = cr.case_id
                WHERE c.status = 'OPEN' AND c.owner_id <> :u AND cr.filled_count < cr.headcount
                  AND NOT EXISTS (SELECT 1 FROM case_members m WHERE m.case_id = c.id AND m.user_id = :u)
                  AND NOT EXISTS (SELECT 1 FROM users o WHERE o.id = c.owner_id AND o.suspended_at IS NOT NULL)
                  AND NOT """ + Blocks.sql("c.owner_id", ":u") + " ORDER BY cr.id", "u", userId)) {
            int roleId = Db.i(r.get("id"));
            RoleCtx ctx = loadRole(roleId);
            var res = engine.evaluate(ctx.role(), candidate(u, levels, st, ctx, members(ctx.caseId()), pendingForRole(roleId)), w);
            if (!res.passed()) continue;
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("caseId", ctx.caseId()); m.put("caseTitle", ctx.caseTitle()); m.put("caseType", ctx.caseType());
            m.put("roleId", roleId); m.put("roleName", ctx.roleName()); m.put("headcount", ctx.headcount()); m.put("filled", ctx.filled());
            m.put("skills", ctx.role().skills()); m.put("score", res.score()); m.put("reasons", publicReasons(res.reasons()));
            out.add(m);
        }
        out.sort((a, b) -> Double.compare((Double) b.get("score"), (Double) a.get("score")));
        // 分數只拿來排順序，不回給本人：分項裡有可信度係數（由隊友回答的「相符嗎」算出來，那一題連本人也看不到）
        for (var m : out) { m.put("score", null); m.put("breakdown", Map.of()); }
        return out.size() > 10 ? out.subList(0, 10) : out;
    }
}
