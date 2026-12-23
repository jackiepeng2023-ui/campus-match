package tw.edu.fcu.campus.bdd.ranking;

import io.cucumber.datatable.DataTable;
import io.cucumber.java.zh_tw.假如;
import io.cucumber.java.zh_tw.當;
import io.cucumber.java.zh_tw.那麼;
import tw.edu.fcu.campus.ranking.RankingEngine;
import tw.edu.fcu.campus.ranking.RankingService;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/** features/ranking/ranking.feature 的步驟 */
public class RankingSteps {
    private static final LocalDate START = LocalDate.of(2026, 11, 9), END = LocalDate.of(2026, 12, 20);
    private static final Map<String, Integer> TIERS = Map.of("初階", 1, "中階", 2, "進階", 3), MIN_SCORE = Map.of("初階", 60, "中階", 70, "進階", 85);

    private final RankingEngine engine = new RankingEngine();
    private RankingEngine.Weights weights = RankingEngine.Weights.DEFAULT;
    private RankingEngine.RoleSkill need;
    private int hours, seats;
    private String college, dept;
    private RankingEngine.Candidate person;
    private RankingEngine.Result result;
    private final List<RankingEngine.Candidate> people = new ArrayList<>();
    private List<RankingEngine.Result> ranked;

    private static int tier(int score) { return score >= 85 ? 3 : score >= 70 ? 2 : score >= 60 ? 1 : 0; }

    private static RankingEngine.Candidate person(int id, String name, String college, String dept, int score, int hours) {
        return new RankingEngine.Candidate(id, name, college, dept, Map.of(1, score), Map.of(1, tier(score)), Map.of(), hours, START, END, null, 0, 1, 1, false, false, false, 0);
    }

    private RankingEngine.Result evaluate(RankingEngine.Candidate c) {
        return engine.evaluate(new RankingEngine.Role(hours, START, END, List.of(need), college, dept, true, seats), c, weights);
    }

    @假如("隊伍要找會 {string} 至少 {string} 的人，每週 {int} 小時，還缺 {int} 位")
    public void teamNeeds(String skill, String tier, int h, int n) { need = new RankingEngine.RoleSkill(1, skill, TIERS.get(tier), MIN_SCORE.get(tier), true); hours = h; seats = n; }

    @假如("隊長來自 {string} 的 {string}")
    public void ownerFrom(String c, String d) { college = c; dept = d; }

    @假如("隊伍已經沒有名額")
    public void teamIsFull() { seats = 0; }

    @假如("一位 {string} {string} 的同學，{string} {int} 分，每週有 {int} 小時")
    public void aStudent(String c, String d, String skill, int score, int h) { assertEquals(need.name(), skill); person = person(1, "同學", c, d, score, h); }

    @假如("有兩位同學，除了科系以外都一樣：")
    public void twoStudents(DataTable table) { for (var r : table.asMaps()) people.add(person(people.size() + 1, r.get("姓名"), r.get("學院"), r.get("科系"), 80, 8)); }

    @假如("權重是 技能 {int}、時間 {int}、評價 {int}、回應 {int}、跨系 {int}")
    public void weightsAre(int s, int t, int r, int p, int c) { weights = new RankingEngine.Weights(s / 100.0, t / 100.0, r / 100.0, p / 100.0, c / 100.0); }

    @當("系統評估這位同學")
    public void evaluateOne() { result = evaluate(person); }

    @當("系統排出名次")
    public void rankAll() { ranked = people.stream().map(this::evaluate).filter(RankingEngine.Result::passed).sorted(RankingService.ORDER).toList(); }

    @那麼("他在推薦名單裡")
    public void isListed() { assertTrue(result.passed(), result.blockedBy().toString()); }

    @那麼("他不在推薦名單裡")
    public void isNotListed() { assertFalse(result.passed()); }

    @那麼("理由包含 {string}")
    public void reasonContains(String text) { assertTrue(result.reasons().stream().anyMatch(x -> x.contains(text)), result.reasons().toString()); }

    @那麼("給隊長看的理由沒有出現 {string}")
    public void publicReasonHides(String text) { assertFalse(String.join("｜", RankingService.publicReasons(result.reasons())).contains(text)); }

    @那麼("被擋下的原因是 {string}")
    public void blockedBecause(String why) { assertEquals(why.isEmpty() ? List.of() : List.of(why), result.blockedBy()); }

    @那麼("名次是 {string}")
    public void orderIs(String names) { assertEquals(names, String.join("、", ranked.stream().map(r -> people.get(r.userId() - 1).name()).toList())); }

    @那麼("兩位的分數相同")
    public void sameScore() { assertEquals(2, ranked.size()); assertEquals(ranked.get(0).score(), ranked.get(1).score()); }
}
