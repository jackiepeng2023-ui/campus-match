package tw.edu.fcu.campus.ranking;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.MethodSource;
import tw.edu.fcu.campus.common.ApiException;

import java.math.BigInteger;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Stream;

import static org.junit.jupiter.api.Assertions.*;

/** 權重調整器規則的等價類與邊界值（FR-26）。案例編號對應 docs/3.1/測試/測試規格-排序引擎.md */
@DisplayName("權重調整器：等價類與邊界值")
class WeightTunerPartitionTest {
    private static final String RANGE = "權重須為 0–100 的整數（百分比）";

    private static Map<String, Object> with(Object s, Object rest) {
        Map<String, Object> m = new HashMap<>();
        m.put("S", s); m.put("T", rest); m.put("R", 0); m.put("P", 0); m.put("C", 0);
        return m;
    }

    @ParameterizedTest(name = "WT-V{index}：S={0}、T={1} → {2}")
    @CsvSource(nullValues = "-", value = {"-1, 101, " + RANGE, "0, 100, -", "1, 99, -", "50, 50, -", "99, 1, -", "100, 0, -", "101, -1, " + RANGE,
            "0, 99, 五項權重加起來必須是 100%（目前 99%）", "0, 100.0, -", "1, 100, 五項權重加起來必須是 100%（目前 101%）"})
    void range(double s, double t, String message) {
        if (message == null) assertEquals((int) s, WeightTuner.validate(with(s, t)).get("S"));
        else assertEquals(message, assertThrows(ApiException.class, () -> WeightTuner.validate(with(s, t))).getMessage());
    }

    /** 比 int 大的數字：只留下低 32 位元的話，2^32 + 40 會變成 40 而混過檢查 */
    static Stream<Object> hugeNumbers() {
        return Stream.of((1L << 32) + 40, -(1L << 32) + 40, BigInteger.ONE.shiftLeft(64).add(BigInteger.valueOf(40)), Double.POSITIVE_INFINITY, Double.NaN, 1e300);
    }

    @ParameterizedTest(name = "WT-H{index}：{0} 要被拒絕")
    @MethodSource("hugeNumbers")
    void rejectsNumbersThatDoNotFitInAnInt(Object huge) {
        assertEquals(RANGE, assertThrows(ApiException.class, () -> WeightTuner.validate(with(huge, 60))).getMessage());
    }

    @ParameterizedTest(name = "WT-W{index}：技能 {0}%、時間 {1}% → {2} 個警告")
    @CsvSource({"29, 41, 1", "30, 40, 0", "31, 39, 0", "60, 10, 0", "61, 9, 1", "39, 61, 1", "10, 60, 1", "9, 61, 2"})
    void warnings(int s, int t, int count) {
        assertEquals(count, WeightTuner.warnings(WeightTuner.ordered(s, t, 100 - s - t, 0, 0), Map.of()).size());
    }

    @Test
    @DisplayName("WT-S1：五個分項各自乘上自己的權重")
    void scoreUsesEveryPart() {
        var parts = Map.of("S", 0.9, "T", 0.8, "R", 0.7, "P", 0.6, "C", 0.5);
        assertEquals(76.3, WeightTuner.score(parts, new RankingEngine.Weights(0.35, 0.25, 0.18, 0.12, 0.10)), "31.5 + 20 + 12.6 + 7.2 + 5");
    }

    @Test
    @DisplayName("WT-S2：分項缺漏或不是數字時當成 0，不會整份失敗")
    void missingPartsCountAsZero() {
        assertEquals(0.0, WeightTuner.component(null, "S"));
        assertEquals(0.0, WeightTuner.component(Map.of("S", "0.5"), "S"));
        assertEquals(0.0, WeightTuner.component(Map.of(), "S"));
        assertEquals(20.0, WeightTuner.score(Map.of("T", 1), RankingEngine.Weights.DEFAULT));
    }

    @Test
    @DisplayName("WT-O1：分數高的在前面")
    void higherScoreFirst() {
        var rows = List.of(row(1, 0.2), row(2, 0.9), row(3, 0.5));
        assertEquals(List.of(2, 3, 1), WeightTuner.order(rows, RankingEngine.Weights.DEFAULT));
    }

    private static WeightTuner.Row row(int id, double s) { return new WeightTuner.Row(id, Map.of("S", s), 0); }

    @ParameterizedTest(name = "WT-C{index}：{0} 人的名單，第 {1} 名和下一名對調 → 第一名換人 {2}、前三名重疊 {3}、前十名變動 {4}")
    @CsvSource({"5, 1, true, 3, 2", "5, 3, false, 2, 2", "12, 9, false, 3, 2", "12, 10, false, 3, 2", "12, 11, false, 3, 0"})
    void compareLooksAtTopTenOnly(int n, int swap, boolean top1, int top3, int changed) {
        var before = new java.util.ArrayList<Integer>(java.util.stream.IntStream.rangeClosed(1, n).boxed().toList());
        var after = new java.util.ArrayList<>(before);
        java.util.Collections.swap(after, swap - 1, swap);
        assertEquals(new WeightTuner.Compare(top1, top3, changed), WeightTuner.compare(before, after));
    }

    @Test
    @DisplayName("WT-I1：影響力 = 權重 × 標準差，占比加起來是 1")
    void influenceIsWeightTimesSpread() {
        var rows = List.of(new WeightTuner.Row(1, Map.of("S", 0.2, "T", 0.0), 0), new WeightTuner.Row(2, Map.of("S", 0.8, "T", 0.4), 0));
        var inf = WeightTuner.influence(rows, new RankingEngine.Weights(0.5, 0.5, 0, 0, 0));
        assertEquals(0.3, inf.get("S").get("stdev")); assertEquals(0.2, inf.get("T").get("stdev"));
        assertEquals(0.6, inf.get("S").get("share")); assertEquals(0.4, inf.get("T").get("share"));
        assertEquals(0.5, inf.get("S").get("weight"));
        assertEquals(0.0, inf.get("C").get("share"));
    }
}
