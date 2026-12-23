package tw.edu.fcu.campus.ranking;

import java.time.LocalDate;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * 排序引擎測試共用的基準資料：一個會通過四道門檻的組合。
 * 每個測試只改一個欄位（單一錯誤假設），其餘維持基準值，失敗時就知道是哪一個條件造成的。
 */
final class EngineFixture {
    static final LocalDate START = LocalDate.of(2026, 11, 9), END = LocalDate.of(2026, 12, 20);      // 頭尾都算，共 42 天
    static final int VUE = 8, CHART = 13;
    /** Vue 必要、至少中階（70 分起）；資料視覺化 加分、至少初階（60 分起） */
    static final RankingEngine.RoleSkill VUE_REQUIRED = new RankingEngine.RoleSkill(VUE, "Vue", 2, 70, true);
    static final RankingEngine.RoleSkill CHART_OPTIONAL = new RankingEngine.RoleSkill(CHART, "資料視覺化", 1, 60, false);

    static final RankingEngine ENGINE = new RankingEngine();
    static final RankingEngine.Weights W = RankingEngine.Weights.DEFAULT;

    private EngineFixture() {}

    static int tierOf(int score) { return score >= 85 ? 3 : score >= 70 ? 2 : score >= 60 ? 1 : 0; }

    static final class RoleBuilder {
        int hours = 6, seats = 1;
        LocalDate start = START, end = END;
        List<RankingEngine.RoleSkill> skills = List.of(VUE_REQUIRED, CHART_OPTIONAL);
        String college = "商學院", dept = "企業管理學系";
        boolean open = true;

        RoleBuilder hours(int v) { hours = v; return this; }
        RoleBuilder seats(int v) { seats = v; return this; }
        RoleBuilder open(boolean v) { open = v; return this; }
        RoleBuilder period(LocalDate s, LocalDate e) { start = s; end = e; return this; }
        RoleBuilder skills(List<RankingEngine.RoleSkill> v) { skills = v; return this; }
        RoleBuilder owner(String c, String d) { college = c; dept = d; return this; }
        RankingEngine.Role build() { return new RankingEngine.Role(hours, start, end, skills, college, dept, open, seats); }
    }

    static final class CandidateBuilder {
        final Map<Integer, Integer> scores = new HashMap<>(Map.of(VUE, 90, CHART, 80)), levels = new HashMap<>();
        final Map<Integer, String> trust = new HashMap<>();
        int hours = 8, active = 0;
        LocalDate from = START.minusDays(10), to = END.plusDays(10);
        Double peer = 0.8;
        double award = 0, response = 1, credibility = 1;
        String college = "資電學院", dept = "資訊工程學系";
        boolean owner, member, pending;

        CandidateBuilder skill(int id, int score) { scores.put(id, score); return this; }
        CandidateBuilder level(int id, int level) { levels.put(id, level); return this; }
        CandidateBuilder noSkill(int id) { scores.remove(id); return this; }
        CandidateBuilder trust(int id, String label) { trust.put(id, label); return this; }
        CandidateBuilder hours(int v) { hours = v; return this; }
        CandidateBuilder available(LocalDate f, LocalDate t) { from = f; to = t; return this; }
        CandidateBuilder peer(Double v) { peer = v; return this; }
        CandidateBuilder award(double v) { award = v; return this; }
        CandidateBuilder response(double v) { response = v; return this; }
        CandidateBuilder credibility(double v) { credibility = v; return this; }
        CandidateBuilder from(String c, String d) { college = c; dept = d; return this; }
        CandidateBuilder identity(boolean isOwner, boolean isMember, boolean hasPending) { owner = isOwner; member = isMember; pending = hasPending; return this; }
        CandidateBuilder active(int v) { active = v; return this; }
        RankingEngine.Candidate build() {
            Map<Integer, Integer> lv = new HashMap<>();
            scores.forEach((k, v) -> lv.put(k, tierOf(v)));
            lv.putAll(levels);
            return new RankingEngine.Candidate(1, "A", college, dept, scores, lv, trust, hours, from, to, peer, award, response, credibility, owner, member, pending, active);
        }
    }

    static RoleBuilder role() { return new RoleBuilder(); }
    static CandidateBuilder candidate() { return new CandidateBuilder(); }
    static RankingEngine.Result evaluate(RoleBuilder r, CandidateBuilder c) { return ENGINE.evaluate(r.build(), c.build(), W); }
    static double part(RankingEngine.Result r, String key) { return r.breakdown().get(key); }
}
