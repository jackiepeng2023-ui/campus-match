package tw.edu.fcu.campus.ranking;

import org.junit.jupiter.api.Test;
import tw.edu.fcu.campus.common.ApiException;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/** 權重調整器（FR-26）：伺服器端的範圍檢查、警告、和排序引擎同一條公式、名次比較與實際影響力 */
class WeightTunerTest {
    private static Map<String, Object> w(Object s, Object t, Object r, Object p, Object c) {
        Map<String, Object> m = new HashMap<>();
        m.put("S", s); m.put("T", t); m.put("R", r); m.put("P", p); m.put("C", c);
        return m;
    }

    private static String rejected(Map<String, ?> in) {
        return assertThrows(ApiException.class, () -> WeightTuner.validate(in)).getMessage();
    }

    @Test
    void acceptsIntegerPercentagesThatAddUpTo100() {
        assertEquals(Map.of("S", 40, "T", 20, "R", 20, "P", 10, "C", 10), WeightTuner.validate(w(40, 20, 20, 10, 10)));
        assertEquals(Map.of("S", 100, "T", 0, "R", 0, "P", 0, "C", 0), WeightTuner.validate(w(100, 0, 0, 0, 0)), "0 與 100 都在範圍內");
        assertEquals(40, WeightTuner.validate(w(40.0, 20, 20, 10, 10)).get("S"), "JSON 的 40.0 也是整數");
    }

    @Test
    void rejectsEverythingOutOfRange() {
        assertTrue(rejected(w(40, 20, 20, 10, 11)).contains("目前 101%"));
        assertTrue(rejected(w(40, 20, 20, 10, 9)).contains("目前 99%"));
        assertEquals("權重須為 0–100 的整數（百分比）", rejected(w(40.5, 19.5, 20, 10, 10)));
        assertEquals("權重須為 0–100 的整數（百分比）", rejected(w(120, -20, 0, 0, 0)));
        assertEquals("權重須為 0–100 的整數（百分比）", rejected(w("40", 20, 20, 10, 10)));
        assertEquals("權重須為 0–100 的整數（百分比）", rejected(w(null, 20, 20, 10, 50)));
        var four = w(40, 20, 20, 20, 0); four.remove("C");
        assertEquals("權重須包含 S、T、R、P、C 五項", rejected(four));
        var six = w(40, 20, 20, 10, 10); six.put("X", 0);
        assertEquals("權重須包含 S、T、R、P、C 五項", rejected(six));
        assertEquals("權重須包含 S、T、R、P、C 五項", rejected(null));
    }

    @Test
    void warnsWhenSkillIsBelow30OrAnyOneIsAbove60() {
        var labels = Map.of("S", "技能符合度", "T", "時間配合");
        assertEquals(List.of(), WeightTuner.warnings(WeightTuner.ordered(40, 20, 20, 10, 10), labels));
        assertEquals(List.of("技能符合度低於 30%：推薦可能不再以能力為主"), WeightTuner.warnings(WeightTuner.ordered(29, 20, 21, 20, 10), labels));
        assertEquals(List.of("技能符合度超過 60%：其他條件幾乎不影響名次"), WeightTuner.warnings(WeightTuner.ordered(61, 9, 10, 10, 10), labels));
        assertEquals(2, WeightTuner.warnings(WeightTuner.ordered(10, 70, 10, 5, 5), labels).size(), "技能太低又有一項太高：兩個警告");
        assertEquals(List.of(), WeightTuner.warnings(WeightTuner.ordered(60, 10, 10, 10, 10), labels), "剛好 60% 不警告");
    }

    @Test
    void rescoringFromStoredPartsMatchesTheEngine() {
        var parts = Map.of("S", 0.8, "T", 1.0, "R", 0.5, "P", 0.75, "C", 0.5);
        var d = RankingEngine.Weights.DEFAULT;
        assertEquals(Math.round(100 * (0.4 * 0.8 + 0.2 * 1.0 + 0.2 * 0.5 + 0.1 * 0.75 + 0.1 * 0.5) * 10) / 10.0, WeightTuner.score(parts, d));
        assertEquals(80.0, WeightTuner.score(parts, new RankingEngine.Weights(1, 0, 0, 0, 0)));
        assertEquals(WeightTuner.ordered(40, 20, 20, 10, 10), WeightTuner.percents(WeightTuner.toWeights(WeightTuner.ordered(40, 20, 20, 10, 10))));
    }

    @Test
    void orderBreaksTiesByFewerActiveTeamsThenById() {
        var same = Map.of("S", 0.5, "T", 0.5, "R", 0.5, "P", 0.5, "C", 0.5);
        var rows = List.of(new WeightTuner.Row(7, same, 2), new WeightTuner.Row(3, same, 1), new WeightTuner.Row(5, same, 1));
        assertEquals(List.of(3, 5, 7), WeightTuner.order(rows, RankingEngine.Weights.DEFAULT));
    }

    @Test
    void comparisonCountsTopOneTopThreeAndRankChanges() {
        var c = WeightTuner.compare(List.of(1, 2, 3, 4, 5), List.of(2, 1, 3, 5, 4));
        assertTrue(c.top1Changed());
        assertEquals(3, c.top3Overlap());
        assertEquals(4, c.changedTop10(), "1、2 互換，4、5 互換");
        var none = WeightTuner.compare(List.of(1, 2, 3), List.of(1, 2, 3));
        assertFalse(none.top1Changed());
        assertEquals(0, none.changedTop10());
        var empty = WeightTuner.compare(List.of(), List.of());
        assertFalse(empty.top1Changed());
        assertEquals(0, empty.top3Overlap());
    }

    @Test
    void aPartEveryoneSharesHasNoRealInfluenceHoweverHeavy() {
        var rows = List.of(
                new WeightTuner.Row(1, Map.of("S", 0.9, "T", 1.0, "R", 0.5, "P", 0.5, "C", 0.0), 0),
                new WeightTuner.Row(2, Map.of("S", 0.3, "T", 1.0, "R", 0.5, "P", 0.5, "C", 1.0), 0));
        var inf = WeightTuner.influence(rows, new RankingEngine.Weights(0.2, 0.6, 0.0, 0.0, 0.2));
        assertEquals(0.0, inf.get("T").get("share"), "時間配合大家都一樣：權重 60% 也拉不開名次");
        assertEquals(0.3, inf.get("S").get("stdev"));
        assertEquals(1.0, inf.get("S").get("share") + inf.get("C").get("share"), 1e-9);
        assertTrue(inf.get("C").get("share") > inf.get("S").get("share"), "跨系的差距比技能大，同樣 20% 權重時影響比較大");
        assertEquals(0.0, WeightTuner.influence(List.of(), RankingEngine.Weights.DEFAULT).get("S").get("share"), "沒有候選人時不除以零");
    }
}
