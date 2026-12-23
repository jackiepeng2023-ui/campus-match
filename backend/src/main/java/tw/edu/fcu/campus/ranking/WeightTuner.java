package tw.edu.fcu.campus.ranking;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.config.DemoClock;
import tw.edu.fcu.campus.notify.NotificationService;

import java.math.BigDecimal;
import java.util.*;

/**
 * 權重調整器（FR-26，規格書 8.7）。
 * <ul>
 * <li>權重用 0–100 的整數百分比，五項加起來必須是 100；超出範圍、不是整數、總和不對，伺服器一律拒絕。</li>
 * <li>技能符合度低於 30%、或任何一項超過 60% 時給警告（仍可儲存）。</li>
 * <li>預覽：挑招募中的職缺，用目前的權重與新權重各排一次，比第一名有沒有換人、前三名重疊幾位、前十名裡名次變了幾位，
 *     並列出每個人的五個分項。分數是五個分項的加權和，門檻與權重無關，所以兩次用的是同一批通過門檻的人。</li>
 * <li>實際影響力 = 權重 × 這個分項在候選人之間的標準差：大家分數都一樣的分項，權重再高也拉不開名次。</li>
 * <li>回放：用推薦快照（FR-23）裡存的分項重算，看被核准的人在新權重下會排第幾。快照只存前 20 名，所以是近似值。</li>
 * <li>儲存要寫原因，舊值、新值、原因、誰、什麼時候寫進 ranking_weight_changes，也寫進操作紀錄。</li>
 * </ul>
 */
@Service
public class WeightTuner {
    public static final List<String> KEYS = List.of("S", "T", "R", "P", "C");
    public static final Map<String, Integer> DEFAULTS = ordered(40, 20, 20, 10, 10);

    private final Db db;
    private final RankingService ranking;
    private final DemoClock clock;
    private final NotificationService notify;
    private final ObjectMapper json = new ObjectMapper();

    public WeightTuner(Db db, RankingService ranking, DemoClock clock, NotificationService notify) {
        this.db = db; this.ranking = ranking; this.clock = clock; this.notify = notify;
    }

    static Map<String, Integer> ordered(int s, int t, int r, int p, int c) {
        Map<String, Integer> m = new LinkedHashMap<>();
        m.put("S", s); m.put("T", t); m.put("R", r); m.put("P", p); m.put("C", c);
        return m;
    }

    // ---------- 規則（純函式，有單元測試） ----------
    /** 檢查並轉成整數百分比；任何一項不合規就丟出 400 */
    static Map<String, Integer> validate(Map<String, ?> in) {
        if (in == null || !in.keySet().equals(new HashSet<>(KEYS))) throw ApiException.badRequest("權重須包含 S、T、R、P、C 五項");
        Map<String, Integer> out = new LinkedHashMap<>();
        int sum = 0;
        for (String k : KEYS) {
            Object v = in.get(k);
            // 範圍要在轉成 int 之前檢查：2^32 + 40 轉成 int 只剩 40，先轉再查會混過去（缺陷報告 DEF-001）
            if (!(v instanceof Number n) || !(n.doubleValue() >= 0 && n.doubleValue() <= 100) || n.doubleValue() != Math.rint(n.doubleValue()))
                throw ApiException.badRequest("權重須為 0–100 的整數（百分比）");
            int x = n.intValue();
            out.put(k, x);
            sum += x;
        }
        if (sum != 100) throw ApiException.badRequest("五項權重加起來必須是 100%（目前 " + sum + "%）");
        return out;
    }

    static List<String> warnings(Map<String, Integer> w, Map<String, String> labels) {
        List<String> out = new ArrayList<>();
        if (w.get("S") < 30) out.add("技能符合度低於 30%：推薦可能不再以能力為主");
        for (String k : KEYS) if (w.get(k) > 60) out.add(labels.getOrDefault(k, k) + "超過 60%：其他條件幾乎不影響名次");
        return out;
    }

    static RankingEngine.Weights toWeights(Map<String, Integer> p) {
        return new RankingEngine.Weights(p.get("S") / 100.0, p.get("T") / 100.0, p.get("R") / 100.0, p.get("P") / 100.0, p.get("C") / 100.0);
    }

    static Map<String, Integer> percents(RankingEngine.Weights w) {
        return ordered((int) Math.round(w.s() * 100), (int) Math.round(w.t() * 100), (int) Math.round(w.r() * 100), (int) Math.round(w.p() * 100), (int) Math.round(w.c() * 100));
    }

    static double component(Map<String, ?> breakdown, String key) {
        Object v = breakdown == null ? null : breakdown.get(key);
        return v instanceof Number n ? n.doubleValue() : 0;
    }

    /** 和 RankingEngine 一樣的公式：100 ×（各分項 × 權重的和），四捨五入到小數一位 */
    static double score(Map<String, ?> breakdown, RankingEngine.Weights w) {
        double s = 100 * (w.s() * component(breakdown, "S") + w.t() * component(breakdown, "T") + w.r() * component(breakdown, "R")
                + w.p() * component(breakdown, "P") + w.c() * component(breakdown, "C"));
        return Math.round(s * 10) / 10.0;
    }

    /** 一位候選人：五個分項與同分時的次序依據 */
    record Row(int userId, Map<String, ?> breakdown, int activeCases) {}

    /** 依權重排序，回傳使用者編號（分數高的在前；同分時手上隊伍少的在前；再同就編號小的在前，結果固定） */
    static List<Integer> order(List<Row> rows, RankingEngine.Weights w) {
        return rows.stream().sorted(Comparator.<Row>comparingDouble(r -> -score(r.breakdown(), w)).thenComparingInt(Row::activeCases).thenComparingInt(Row::userId))
                .map(Row::userId).toList();
    }

    record Compare(boolean top1Changed, int top3Overlap, int changedTop10) {}

    static Compare compare(List<Integer> before, List<Integer> after) {
        boolean top1 = !before.isEmpty() && !after.isEmpty() && !before.get(0).equals(after.get(0));
        Set<Integer> b3 = new HashSet<>(before.subList(0, Math.min(3, before.size())));
        int overlap = (int) after.subList(0, Math.min(3, after.size())).stream().filter(b3::contains).count();
        Set<Integer> union = new LinkedHashSet<>(before.subList(0, Math.min(10, before.size())));
        union.addAll(after.subList(0, Math.min(10, after.size())));
        int changed = (int) union.stream().filter(u -> before.indexOf(u) != after.indexOf(u)).count();
        return new Compare(top1, overlap, changed);
    }

    /** 實際影響力：權重 × 分項的標準差（母體），以及占五項合計的比例 */
    static Map<String, Map<String, Double>> influence(List<Row> rows, RankingEngine.Weights w) {
        Map<String, Double> weight = RankingService.weightMap(w);
        Map<String, Double> raw = new LinkedHashMap<>();
        Map<String, Double> sd = new LinkedHashMap<>();
        for (String k : KEYS) {
            double mean = rows.stream().mapToDouble(r -> component(r.breakdown(), k)).average().orElse(0);
            double var = rows.stream().mapToDouble(r -> Math.pow(component(r.breakdown(), k) - mean, 2)).average().orElse(0);
            sd.put(k, Math.sqrt(var));
            raw.put(k, weight.get(k) * Math.sqrt(var));
        }
        double total = raw.values().stream().mapToDouble(Double::doubleValue).sum();
        Map<String, Map<String, Double>> out = new LinkedHashMap<>();
        for (String k : KEYS) out.put(k, Map.of("weight", weight.get(k), "stdev", round3(sd.get(k)), "share", total == 0 ? 0 : round3(raw.get(k) / total)));
        return out;
    }

    static double round3(double x) { return Math.round(x * 1000) / 1000.0; }

    // ---------- 畫面資料 ----------
    private Map<String, String> labels() {
        Map<String, String> m = new LinkedHashMap<>();
        for (var r : db.list("SELECT key, label FROM ranking_weights")) m.put((String) r.get("key"), (String) r.get("label"));
        return m;
    }

    public Map<String, Object> state() {
        Map<String, Integer> cur = percents(ranking.weights());
        Map<String, String> labels = labels();
        Map<String, Object> out = new LinkedHashMap<>();
        List<Map<String, Object>> ws = new ArrayList<>();
        for (String k : KEYS) ws.add(Map.of("key", k, "label", labels.getOrDefault(k, k), "percent", cur.get(k)));
        out.put("weights", ws);
        out.put("defaults", DEFAULTS);
        int half = cur.get("C") / 2;
        out.put("presets", List.of(
                Map.of("key", "CURRENT", "label", "現行", "weights", cur),
                Map.of("key", "EQUAL", "label", "等權", "weights", ordered(20, 20, 20, 20, 20)),
                Map.of("key", "SKILL_FIRST", "label", "技能優先", "weights", ordered(60, 10, 10, 10, 10)),
                Map.of("key", "HALF_CROSS", "label", "跨系減半", "weights", ordered(cur.get("S") + cur.get("C") - half, cur.get("T"), cur.get("R"), cur.get("P"), half)),
                Map.of("key", "DEFAULT", "label", "預設值", "weights", DEFAULTS)));
        out.put("warnings", warnings(cur, labels));
        out.put("history", db.list("""
                SELECT w.id, w.old_json::text "old", w.new_json::text "new", w.reason, w.created_at "createdAt", u.name admin
                FROM ranking_weight_changes w LEFT JOIN users u ON u.id = w.admin_id ORDER BY w.created_at DESC, w.id DESC LIMIT 20"""));
        out.put("roles", recruitingRoles(30));
        out.put("snapshots", db.list("""
                SELECT s.id, s.case_role_id "roleId", c.title, r.role_name "roleName", s.trigger, s.engagement_id "engagementId", s.candidates, s.created_at "createdAt",
                       (SELECT count(*) FROM recommendation_snapshot_items i WHERE i.snapshot_id = s.id) items
                FROM recommendation_snapshots s JOIN case_roles r ON r.id = s.case_role_id JOIN cases c ON c.id = r.case_id
                ORDER BY s.created_at DESC, s.id DESC LIMIT 30"""));
        return out;
    }

    private List<Map<String, Object>> recruitingRoles(int limit) {
        return db.list("""
                SELECT r.id "roleId", c.id "caseId", c.title, r.role_name "roleName", r.headcount - r.filled_count seats
                FROM case_roles r JOIN cases c ON c.id = r.case_id
                WHERE c.status = 'OPEN' AND r.filled_count < r.headcount ORDER BY c.created_at DESC, r.id LIMIT :n""", "n", limit);
    }

    // ---------- 預覽 ----------
    public record PreviewIn(Map<String, Object> weights, Integer roleId) {}

    public Map<String, Object> preview(PreviewIn in) {
        Map<String, Integer> next = validate(in == null ? null : in.weights());
        Map<String, String> labels = labels();
        RankingEngine.Weights cur = ranking.weights(), nw = toWeights(next);
        List<Integer> roleIds = in.roleId() != null ? List.of(in.roleId())
                : recruitingRoles(3).stream().map(r -> Db.i(r.get("roleId"))).toList();
        List<Map<String, Object>> roles = new ArrayList<>();
        List<Row> everyone = new ArrayList<>();
        for (int roleId : roleIds) {
            var ctx = ranking.loadRole(roleId);
            var k = ranking.rank(ctx, cur);
            List<Row> rows = k.passed().stream().map(r -> new Row(r.userId(), r.breakdown(), r.activeCases())).toList();
            everyone.addAll(rows);
            List<Integer> before = order(rows, cur), after = order(rows, nw);
            Compare cmp = compare(before, after);
            Set<Integer> show = new LinkedHashSet<>(after.subList(0, Math.min(10, after.size())));
            show.addAll(before.subList(0, Math.min(10, before.size())));
            Map<Integer, Row> byId = new HashMap<>();
            for (Row r : rows) byId.put(r.userId(), r);
            List<Map<String, Object>> people = new ArrayList<>();
            for (int u : show.stream().sorted(Comparator.comparingInt(after::indexOf)).toList()) {
                Row r = byId.get(u);
                var row = k.byId().get(u);
                Map<String, Object> m = new LinkedHashMap<>();
                m.put("userId", u); m.put("name", row == null ? "" : row.name()); m.put("department", row == null ? "" : row.dept());
                m.put("oldRank", before.indexOf(u) + 1); m.put("newRank", after.indexOf(u) + 1);
                m.put("oldScore", score(r.breakdown(), cur)); m.put("newScore", score(r.breakdown(), nw));
                Map<String, Double> parts = new LinkedHashMap<>();
                for (String key : KEYS) parts.put(key, component(r.breakdown(), key));
                m.put("parts", parts);
                people.add(m);
            }
            Map<String, Object> one = new LinkedHashMap<>();
            one.put("roleId", roleId); one.put("title", ctx.caseTitle()); one.put("roleName", ctx.roleName()); one.put("candidates", rows.size());
            one.put("top1Changed", cmp.top1Changed()); one.put("top3Overlap", cmp.top3Overlap()); one.put("changedTop10", cmp.changedTop10());
            one.put("people", people);
            roles.add(one);
        }
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("current", percents(cur)); out.put("next", next);
        out.put("warnings", warnings(next, labels));
        out.put("roles", roles);
        out.put("influence", Map.of("current", influence(everyone, cur), "next", influence(everyone, nw)));
        out.put("replay", replay(cur, nw));
        return out;
    }

    /** 回放：最近 200 位被核准的人，各自那一份快照裡，用目前權重與新權重重排 */
    Map<String, Object> replay(RankingEngine.Weights cur, RankingEngine.Weights nw) {
        List<Map<String, Object>> picks = db.list("""
                SELECT e.user_id, s.id snapshot_id FROM engagements e
                JOIN LATERAL (
                    SELECT s.id FROM recommendation_snapshots s
                    WHERE s.case_role_id = e.case_role_id AND (s.engagement_id = e.id OR s.created_at <= e.created_at)
                    ORDER BY (s.engagement_id IS NOT DISTINCT FROM e.id) DESC, s.created_at DESC, s.id DESC LIMIT 1) s ON TRUE
                WHERE e.status = 'ACCEPTED' ORDER BY e.decided_at DESC NULLS LAST, e.id DESC LIMIT 200""");
        int n = 0, top5Cur = 0, top5New = 0; double sumCur = 0, sumNew = 0;
        for (var p : picks) {
            int uid = Db.i(p.get("user_id"));
            List<Row> rows = new ArrayList<>();
            for (var i : db.list("SELECT user_id, active_cases, breakdown_json::text b FROM recommendation_snapshot_items WHERE snapshot_id = :s", "s", p.get("snapshot_id"))) {
                try { rows.add(new Row(Db.i(i.get("user_id")), json.readValue((String) i.get("b"), new TypeReference<Map<String, Object>>() {}), Db.i(i.get("active_cases")))); }
                catch (Exception e) { /* 讀不到的那一列略過 */ }
            }
            if (rows.stream().noneMatch(r -> r.userId() == uid)) continue;
            int a = order(rows, cur).indexOf(uid) + 1, b = order(rows, nw).indexOf(uid) + 1;
            n++; sumCur += a; sumNew += b;
            if (a <= 5) top5Cur++;
            if (b <= 5) top5New++;
        }
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("accepted", n);
        out.put("currentAvgRank", n == 0 ? null : Math.round(sumCur / n * 100) / 100.0);
        out.put("nextAvgRank", n == 0 ? null : Math.round(sumNew / n * 100) / 100.0);
        out.put("currentTop5", top5Cur); out.put("nextTop5", top5New);
        return out;
    }

    // ---------- 儲存 ----------
    public record SaveIn(Map<String, Object> weights, String reason) {}

    @Transactional
    public Map<String, Object> save(int adminId, SaveIn in) {
        Map<String, Integer> next = validate(in == null ? null : in.weights());
        String reason = in.reason() == null ? "" : in.reason().strip();
        if (reason.isEmpty()) throw ApiException.badRequest("請寫下這次調整的原因");
        if (reason.length() > 300) throw ApiException.badRequest("調整原因最多 300 個字");
        db.list("SELECT key FROM ranking_weights ORDER BY key FOR UPDATE");
        Map<String, Integer> cur = percents(ranking.weights());
        if (cur.equals(next)) throw ApiException.badRequest("權重沒有變更");
        for (String k : KEYS) db.exec("UPDATE ranking_weights SET value = :v WHERE key = :k", "v", BigDecimal.valueOf(next.get(k), 2), "k", k);
        try {
            String oldJson = json.writeValueAsString(cur), newJson = json.writeValueAsString(next);
            int id = db.insertReturningId("""
                    INSERT INTO ranking_weight_changes (admin_id, old_json, new_json, reason, created_at)
                    VALUES (:a, cast(:o AS jsonb), cast(:n AS jsonb), :r, :t) RETURNING id""", "a", adminId, "o", oldJson, "n", newJson, "r", reason, "t", Db.ts(clock.instant()));
            notify.log(adminId, "ranking_weights", id, "UPDATE", "{\"old\":" + oldJson + ",\"new\":" + newJson + ",\"reason\":" + json.writeValueAsString(reason) + "}");
        } catch (com.fasterxml.jackson.core.JsonProcessingException e) { throw new IllegalStateException(e); }
        return state();
    }

    // ---------- 快照明細（FR-23：可追溯「當時為什麼推薦」） ----------
    public Map<String, Object> snapshot(int id) {
        var s = db.required("""
                SELECT s.id, s.case_role_id "roleId", c.title, r.role_name "roleName", s.trigger, s.engagement_id "engagementId", s.weights_json::text weights,
                       s.candidates, s.created_at "createdAt"
                FROM recommendation_snapshots s JOIN case_roles r ON r.id = s.case_role_id JOIN cases c ON c.id = r.case_id WHERE s.id = :id""", "找不到這份快照", "id", id);
        Map<String, Object> out = new LinkedHashMap<>(s);
        out.put("items", db.list("""
                SELECT i.rank, i.user_id "userId", u.name, d.name department, i.score, i.breakdown_json::text breakdown
                FROM recommendation_snapshot_items i JOIN users u ON u.id = i.user_id JOIN departments d ON d.id = u.department_id
                WHERE i.snapshot_id = :id ORDER BY i.rank""", "id", id));
        return out;
    }
}
