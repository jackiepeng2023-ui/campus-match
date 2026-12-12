package tw.edu.fcu.campus.user;

import org.springframework.stereotype.Service;
import tw.edu.fcu.campus.cases.TeamService;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Commitments;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.profile.SkillProfileService;
import tw.edu.fcu.campus.ranking.RankingEngine;
import tw.edu.fcu.campus.ranking.RankingService;
import tw.edu.fcu.campus.ranking.RankingService.SkillSet;
import tw.edu.fcu.campus.ranking.RankingService.UserRow;
import tw.edu.fcu.campus.review.ReviewTags;
import tw.edu.fcu.campus.safety.Blocks;

import java.util.*;
import java.util.stream.Collectors;

/**
 * 找同學（FR-08、FR-09）與別人看得到的履歷。
 *
 * 兩個端點都只回傳規格書第 12 節允許其他學生看到的資料：姓名、系所、年級、技能階級與可信狀態、合作標籤，
 * 加上本人自己寫來給別人看的合作偏好與自我介紹。不回傳成績、技能分數、排序分數、相符度、學號、Email。
 * 「找同學」只列開放被邀請的人；名次只用來決定順序與前三名的獎牌，不回傳數字。
 */
@Service
public class PeopleService {
    private final Db db;
    private final RankingService ranking;
    private final StatsService stats;
    private final SkillProfileService profile;
    private final Blocks blocks;

    public PeopleService(Db db, RankingService ranking, StatsService stats, SkillProfileService profile, Blocks blocks) {
        this.db = db; this.ranking = ranking; this.stats = stats; this.profile = profile; this.blocks = blocks;
    }

    // ---------------------------------------------------------------------------------------------------------------
    // 履歷（別人看到的樣子）
    // ---------------------------------------------------------------------------------------------------------------

    /** viewerId 是本人時 isMe = true，證照與得獎一律列出（方便預覽「打開公開之後別人會看到什麼」由前端另外標示） */
    public Map<String, Object> resume(int userId, int viewerId) {
        var u = db.one("""
                SELECT u.id, u.name, u.degree, u.year, d.name department, c.name college, u.role, u.deidentified_at,
                       u.open_to_invite "openToInvite", u.intro, u.avatar, u.pref_team "prefTeam", u.pref_comm "prefComm", u.pref_plan "prefPlan",
                       u.desired_roles "desiredRoles", u.time_slots, u.show_records "showRecords",
                       (SELECT a.hours_per_week FROM user_availability a WHERE a.user_id = u.id) "hoursPerWeek"
                FROM users u JOIN departments d ON d.id = u.department_id JOIN colleges c ON c.id = d.college_id WHERE u.id = :u""", "u", userId);
        if (u == null || u.get("deidentified_at") != null || !"STUDENT".equals(u.get("role"))) throw ApiException.notFound("找不到這位同學");
        boolean isMe = userId == viewerId;
        Map<String, Object> m = new LinkedHashMap<>();
        for (String k : List.of("id", "name", "degree", "year", "department", "college", "openToInvite", "intro", "avatar", "prefTeam", "prefComm", "prefPlan", "desiredRoles", "hoursPerWeek"))
            m.put(k, u.get(k));
        m.put("timeSlots", slots((String) u.get("time_slots")));
        m.put("isMe", isMe);
        // 技能：只有階級、可信狀態、佐證的種類（沿用 D16）
        Map<Integer, String> notes = new HashMap<>();                              // 技能自評時寫的一句佐證（FR-02）
        for (var n : db.list("""
                SELECT cs.skill_id, c.note FROM user_credentials c JOIN credential_skills cs ON cs.credential_id = c.id
                WHERE c.user_id = :u AND c.type = 'SELF' AND c.note IS NOT NULL AND c.note <> ''""", "u", userId)) notes.put(Db.i(n.get("skill_id")), (String) n.get("note"));
        List<Map<String, Object>> skills = new ArrayList<>();
        for (var s : profile.publicSkills(userId)) {
            Map<String, Object> x = new LinkedHashMap<>();
            for (String k : List.of("skillId", "name", "category", "tier", "trustLabel", "evidenceTypes")) x.put(k, s.get(k));
            x.put("note", notes.get(Db.i(s.get("skillId"))));
            skills.add(x);
        }
        m.put("skills", skills);
        // 合作標籤：雙方都送出之後才計入（D40）
        Map<Integer, Map<String, Integer>> tags = tagCounts(List.of(userId));
        m.put("tags", ReviewTags.view(tags.getOrDefault(userId, Map.of())));
        m.put("reviewCount", db.count("SELECT count(*) FROM reviews WHERE reviewee_id = :u AND submitted_at IS NOT NULL AND revealed_at IS NOT NULL", "u", userId));
        // 參賽紀錄：在這個平台上成隊、完成報名而且已經結束的比賽
        m.put("teams", db.list("""
                SELECT c.id, c.title, coalesce(nullif(cp.short_name, ''), cp.name) competition, c.closed_at "closedAt", (c.owner_id = :u) "isOwner"
                FROM case_members mb JOIN cases c ON c.id = mb.case_id JOIN competitions cp ON cp.id = c.competition_id
                WHERE mb.user_id = :u AND c.status = 'CLOSED' AND c.close_result = 'COMPLETED' ORDER BY c.closed_at DESC""", "u", userId));
        // 證照、作品集、得獎的名稱：預設給別人看，本人可以關（D89，2026-12-08 改成預設公開）；證明連結與分數不回傳
        boolean show = Boolean.TRUE.equals(u.get("showRecords"));
        m.put("showRecords", show);
        if (show || isMe) {
            m.put("credentials", db.list("""
                    SELECT c.id, c.type, c.title, c.issuer, c.obtained_on "obtainedOn", c.verified,
                           (SELECT string_agg(s.name, '、' ORDER BY s.name) FROM credential_skills cs JOIN skills s ON s.id = cs.skill_id WHERE cs.credential_id = c.id) skills
                    FROM user_credentials c WHERE c.user_id = :u AND c.type IN ('CERTIFICATE','PORTFOLIO') ORDER BY c.type, c.obtained_on DESC NULLS LAST, c.id DESC""", "u", userId));
            m.put("awards", db.list("""
                    SELECT a.id, a.competition, a.level, a.rank, a.award_date "awardDate", a.verified,
                           (SELECT string_agg(s.name, '、' ORDER BY s.name) FROM award_skills ak JOIN skills s ON s.id = ak.skill_id WHERE ak.award_id = a.id) skills
                    FROM user_awards a WHERE a.user_id = :u ORDER BY a.award_date DESC""", "u", userId));
        } else { m.put("credentials", List.of()); m.put("awards", List.of()); }
        return m;
    }

    /** "0-3,1-3" → ["0-3", "1-3"] */
    public static List<String> slots(String s) {
        return s == null || s.isBlank() ? List.of() : Arrays.stream(s.split(",")).map(String::trim).filter(x -> !x.isEmpty()).toList();
    }

    /** 每個人收到的標籤累計（只算雙方都送出的互評） */
    public Map<Integer, Map<String, Integer>> tagCounts(Collection<Integer> userIds) {
        Map<Integer, Map<String, Integer>> out = new HashMap<>();
        if (userIds.isEmpty()) return out;
        for (var r : db.list("SELECT reviewee_id, tags FROM reviews WHERE reviewee_id IN (:ids) AND submitted_at IS NOT NULL AND revealed_at IS NOT NULL AND tags IS NOT NULL AND tags <> ''",
                "ids", new ArrayList<>(userIds))) {
            Map<String, Integer> m = out.computeIfAbsent(Db.i(r.get("reviewee_id")), k -> new HashMap<>());
            for (String t : ((String) r.get("tags")).split(",")) if (ReviewTags.LABEL.containsKey(t)) m.merge(t, 1, Integer::sum);
        }
        return out;
    }

    // ---------------------------------------------------------------------------------------------------------------
    // 找同學
    // ---------------------------------------------------------------------------------------------------------------

    /**
     * 開放被邀請的同學清單。
     * caseId 有值（而且是我當隊長、還在招募的隊伍）時，用排序引擎對這支隊伍的缺口算一遍：通過條件的排前面（前三名有獎牌），
     * 其餘的接在後面並說明為什麼現在不能邀請。沒有隊伍時依系所遠近排（跨學院 → 同學院不同系 → 同系）。
     * skillId：只看具備這項技能的人；q：姓名、系所、技能名稱。
     */
    public Map<String, Object> people(int uid, Integer caseId, Integer skillId, String q, Integer page, Integer size) {
        var me = db.one("""
                SELECT u.role, d.name dept, c.name college FROM users u JOIN departments d ON d.id = u.department_id JOIN colleges c ON c.id = d.college_id WHERE u.id = :u""", "u", uid);
        if (me == null || !"STUDENT".equals(me.get("role"))) throw ApiException.forbidden("找同學只給學生帳號使用");

        // 我當隊長、還在招募的隊伍：畫面上「推薦給哪一隊」的選項，也是邀請時的對象
        List<Map<String, Object>> myTeams = db.list("""
                SELECT c.id "caseId", c.title, coalesce(nullif(cp.short_name, ''), cp.name) competition,
                       (SELECT r.id FROM case_roles r WHERE r.case_id = c.id AND r.filled_count < r.headcount ORDER BY r.id LIMIT 1) "roleId"
                FROM cases c JOIN competitions cp ON cp.id = c.competition_id
                WHERE c.owner_id = :u AND c.status = 'OPEN' ORDER BY c.created_at DESC""", "u", uid);
        myTeams.removeIf(t -> t.get("roleId") == null);
        Map<String, Object> team = null;
        if (caseId != null) {
            team = myTeams.stream().filter(t -> Db.i(t.get("caseId")) == caseId).findFirst().orElse(null);
            if (team == null) throw ApiException.forbidden("只有這支隊伍的隊長，而且隊伍還在招募時，才能看推薦名單");
        }

        Set<Integer> hidden = blocks.related(uid);                       // FR-19：有封鎖關係的人互相看不到
        List<UserRow> users = ranking.loadStudents(null).stream().filter(u -> u.open() && u.id() != uid && !hidden.contains(u.id())).toList();
        Map<Integer, SkillSet> skills = ranking.loadSkills(null);
        Map<Integer, String> skillName = new HashMap<>();
        for (var s : db.list("SELECT id, name FROM skills")) skillName.put(Db.i(s.get("id")), (String) s.get("name"));
        var bands = profile.bands();

        // 有隊伍：同一顆排序引擎（D17）。名次只在伺服器內使用。
        Map<Integer, RankingEngine.Result> results = new HashMap<>();
        List<RankingEngine.RoleSkill> wanted = List.of();
        Map<Integer, Map<String, Object>> pendingBy = new HashMap<>();
        Set<Integer> members = Set.of();
        int invitable = 0;
        if (team != null) {
            int roleId = Db.i(team.get("roleId"));
            RankingService.RoleCtx ctx = ranking.loadRole(roleId);
            wanted = ctx.role().skills();
            invitable = Math.max(0, Commitments.inviteLimit(db, ctx.headcount() - ctx.filled()) - ctx.pendingInvites());     // 可以多邀：上限是缺額的幾倍（題 6-d）
            members = db.list("SELECT user_id FROM case_members WHERE case_id = :c", "c", ctx.caseId()).stream().map(r -> Db.i(r.get("user_id"))).collect(Collectors.toSet());
            for (var e : db.list("SELECT id, user_id, direction FROM engagements WHERE case_role_id = :r AND status = 'PENDING'", "r", roleId))
                pendingBy.put(Db.i(e.get("user_id")), Map.of("id", e.get("id"), "direction", e.get("direction")));
            var st = stats.all(users.stream().map(UserRow::id).toList());
            var w = ranking.weights();
            for (UserRow u : users)
                results.put(u.id(), ranking.engine().evaluate(ctx.role(), ranking.candidate(u, skills.get(u.id()), st.get(u.id()), ctx.ownerId(), members, pendingBy.keySet()), w));
        }
        final Set<Integer> teamMembers = members;
        final List<RankingEngine.RoleSkill> need = wanted;
        final Set<Integer> needIds = need.stream().map(RankingEngine.RoleSkill::skillId).collect(Collectors.toSet());

        // 順序
        List<UserRow> ordered = new ArrayList<>(users.stream().filter(u -> !teamMembers.contains(u.id())).toList());
        Comparator<UserRow> byName = Comparator.comparing(UserRow::name).thenComparingInt(UserRow::id);
        Comparator<UserRow> farFirst = Comparator.comparingInt(u -> relationRank(u, me));
        Map<Integer, Integer> medal = new HashMap<>();
        if (team != null) {
            // 已經送出邀請、還在等回覆的人仍然留在推薦那一段（他們是因為「已經有一筆在等回覆」才沒通過）
            Comparator<UserRow> order = Comparator.<UserRow>comparingInt(u -> recommended(results.get(u.id())) ? 0 : 1)
                    .thenComparingDouble(u -> -results.get(u.id()).score()).thenComparingInt(u -> results.get(u.id()).activeCases()).thenComparing(byName);
            ordered.sort(order);
            int k = 0;
            for (UserRow u : ordered) { if (!results.get(u.id()).passed()) continue; if (++k > 3) break; medal.put(u.id(), k); }
        } else if (skillId != null) {
            ordered.sort(Comparator.<UserRow>comparingInt(u -> -skills.getOrDefault(u.id(), SkillSet.EMPTY).level(skillId)).thenComparing(farFirst).thenComparing(byName));
        } else ordered.sort(farFirst.thenComparing(byName));

        // 篩選：技能、關鍵字（在排好順序之後做，獎牌不會因為篩選而換人）
        String kw = q == null || q.isBlank() ? null : q.trim().toLowerCase();
        List<UserRow> hit = ordered.stream()
                .filter(u -> skillId == null || skills.getOrDefault(u.id(), SkillSet.EMPTY).level(skillId) >= 1)
                .filter(u -> kw == null || (u.name() + " " + u.dept() + " " + u.college() + " " + skills.getOrDefault(u.id(), SkillSet.EMPTY).levels().entrySet().stream()
                        .filter(e -> e.getValue() >= 1).map(e -> skillName.getOrDefault(e.getKey(), "")).collect(Collectors.joining(" "))).toLowerCase().contains(kw))
                .toList();
        int sz = size == null ? 12 : Math.max(1, Math.min(size, 50)), pages = Math.max(1, (hit.size() + sz - 1) / sz);
        int pg = page == null ? 1 : Math.max(1, Math.min(page, pages)), from = Math.min((pg - 1) * sz, hit.size()), to = Math.min(from + sz, hit.size());
        List<UserRow> pageRows = hit.subList(from, to);

        // 這一頁的人：頭像、時段、合作偏好、標籤
        List<Integer> ids = pageRows.stream().map(UserRow::id).toList();
        Map<Integer, Map<String, Object>> extra = new HashMap<>();
        if (!ids.isEmpty()) for (var r : db.list("SELECT id, avatar, time_slots, intro FROM users WHERE id IN (:ids)", "ids", ids)) extra.put(Db.i(r.get("id")), r);
        Map<Integer, Map<String, Integer>> tags = tagCounts(ids);

        List<Map<String, Object>> items = new ArrayList<>();
        for (UserRow u : pageRows) {
            SkillSet sk = skills.getOrDefault(u.id(), SkillSet.EMPTY);
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("userId", u.id()); m.put("name", u.name()); m.put("department", u.dept()); m.put("college", u.college()); m.put("degree", u.degree()); m.put("year", u.year());
            m.put("avatar", extra.getOrDefault(u.id(), Map.of()).get("avatar"));
            m.put("intro", extra.getOrDefault(u.id(), Map.of()).get("intro"));
            m.put("hoursPerWeek", u.hours());
            m.put("freeHours", u.freeHours());          // 還能投入的每週時數（扣掉其他隊伍已經佔用的）
            m.put("timeSlots", slots((String) extra.getOrDefault(u.id(), Map.of()).get("time_slots")));
            m.put("relation", relationRank(u, me) == 0 ? "CROSS_COLLEGE" : relationRank(u, me) == 1 ? "CROSS_DEPT" : "SAME_DEPT");
            // 技能：隊伍要找的排最前面，其次是篩選的那一項，再依階級；最多 4 項，其餘只給數量
            List<Map.Entry<Integer, Integer>> have = sk.levels().entrySet().stream().filter(e -> e.getValue() >= 1)
                    .sorted(Comparator.<Map.Entry<Integer, Integer>>comparingInt(e -> needIds.contains(e.getKey()) ? 0 : skillId != null && skillId.equals(e.getKey()) ? 1 : 2)
                            .thenComparingInt(e -> -e.getValue()).thenComparingInt(e -> -sk.score(e.getKey())).thenComparing(e -> skillName.getOrDefault(e.getKey(), ""))).toList();
            m.put("skills", have.stream().limit(4).map(e -> Map.of("skillId", e.getKey(), "name", skillName.getOrDefault(e.getKey(), ""), "tier", bands.nameOf(e.getValue()),
                    "wanted", needIds.contains(e.getKey()))).toList());
            m.put("moreSkills", Math.max(0, have.size() - 4));
            m.put("tags", ReviewTags.view(tags.getOrDefault(u.id(), Map.of())));
            RankingEngine.Result r = results.get(u.id());
            m.put("medal", medal.get(u.id()));
            m.put("recommended", r != null && r.passed());
            m.put("reasons", r == null ? List.of() : reasons(u, sk, need, me));
            m.put("blocked", r == null || r.passed() ? List.of() : TeamService.plain(r.blockedBy(), true));
            m.put("pending", pendingBy.get(u.id()));
            items.add(m);
        }

        Map<String, Object> basis = new LinkedHashMap<>();
        basis.put("type", team != null ? "TEAM" : skillId != null ? "SKILL" : "DEPARTMENT");
        basis.put("caseId", team == null ? null : team.get("caseId")); basis.put("teamTitle", team == null ? null : team.get("title"));
        basis.put("roleId", team == null ? null : team.get("roleId")); basis.put("invitable", invitable);
        basis.put("needs", need.stream().map(n -> Map.of("skillId", n.skillId(), "name", n.name(), "required", n.required())).toList());
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("basis", basis);
        out.put("myTeams", myTeams);
        out.put("total", ordered.size());
        out.put("recommendedTotal", team == null ? 0 : (int) ordered.stream().filter(u -> results.get(u.id()).passed()).count());
        out.put("filtered", hit.size());
        out.put("page", pg); out.put("size", sz); out.put("pages", pages);
        out.put("items", items);
        return out;
    }

    /** 留在「推薦」那一段的人：通過全部條件，或唯一沒通過的原因是「已經有一筆申請或邀請在等回覆」 */
    private static boolean recommended(RankingEngine.Result r) {
        return r.passed() || r.blockedBy().stream().allMatch(b -> b.startsWith("G1：已有待處理"));
    }

    /** 0 跨學院、1 同學院不同系、2 同系 */
    private static int relationRank(UserRow u, Map<String, Object> me) {
        return !Objects.equals(u.college(), me.get("college")) ? 0 : !Objects.equals(u.dept(), me.get("dept")) ? 1 : 2;
    }

    /** 卡片上的白話理由：會隊伍要找的哪幾項、是不是跨系。不出現分數。 */
    private static List<String> reasons(UserRow u, SkillSet sk, List<RankingEngine.RoleSkill> need, Map<String, Object> me) {
        List<String> out = new ArrayList<>();
        List<String> has = need.stream().filter(n -> sk.level(n.skillId()) >= n.minLevel()).map(RankingEngine.RoleSkill::name).toList();
        if (!need.isEmpty()) {
            if (has.size() == need.size()) out.add(need.size() == 1 ? "會你們要找的「" + has.get(0) + "」" : "你們要找的 " + need.size() + " 項他都會");
            else if (!has.isEmpty()) out.add("會你們要找的「" + String.join("」「", has) + "」");
        }
        int rel = relationRank(u, me);
        if (rel == 0) out.add("跨學院"); else if (rel == 1) out.add("不同系");
        return out;
    }
}
