package tw.edu.fcu.campus.ranking;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import java.time.LocalDate;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static tw.edu.fcu.campus.ranking.EngineFixture.*;

/**
 * 排序引擎的等價類分割（EP）與邊界值分析（BVA）。
 * 做法照三步驟：先分有效類（V）與無效類（I），再標出相鄰兩類的接縫，最後取「接縫兩側＋每個有效類一個一般值」。
 * 一次只放一個無效值，免得前一道門檻的結果蓋掉後面的。案例編號對應 docs/3.1/測試/測試規格-排序引擎.md。
 */
@DisplayName("排序引擎：等價類與邊界值")
class RankingEnginePartitionTest {
    private static final double EPS = 0.0005;      // 分項四捨五入到小數三位

    // ---------- G3 時間：每週時數（需求 6 小時） ----------
    @ParameterizedTest(name = "EP-H{index}：每週 {0} 小時 → 通過 {1}、時間分項 {2}")
    @CsvSource({
            "0,  false, 0.0",        // I：最小值
            "5,  false, 0.833",      // I：接縫下側（差 1 小時）
            "6,  true,  1.0",        // V：剛好等於需求
            "7,  true,  1.0",        // V：接縫上側
            "20, true,  1.0",        // V：一般值，超過需求不加分
    })
    void weeklyHours(int hours, boolean pass, double t) {
        var r = evaluate(role(), candidate().hours(hours));
        assertEquals(pass, r.passed(), r.blockedBy().toString());
        assertEquals(t, part(r, "T"), EPS);
        assertEquals(pass ? List.of() : List.of("G3：每週還能投入 " + hours + " 小時，低於需求 6 小時"), r.blockedBy());
    }

    @ParameterizedTest(name = "EP-N{index}：需求 {0} 小時、每週 {1} 小時 → 通過 {2}、時間分項 {3}")
    @CsvSource({"0, 0, true, 1.0", "1, 0, false, 0.0", "1, 1, true, 1.0", "2, 1, false, 0.5"})
    void requiredHoursAtTheLowEnd(int need, int hours, boolean pass, double t) {
        var r = evaluate(role().hours(need), candidate().hours(hours));
        assertEquals(pass, r.passed(), r.blockedBy().toString());
        assertEquals(t, part(r, "T"), EPS);
    }

    // ---------- G3 時間：可用期間（案件期間 42 天） ----------
    @ParameterizedTest(name = "EP-D{index}：{0} 到 {1} 有空 → 重疊 {2} 天")
    @CsvSource({
            "2026-10-01, 2026-11-08, 0",       // I：在開始日前一天結束
            "2026-10-01, 2026-11-09, 1",       // V：在開始日當天結束（重疊 1 天就算）
            "2026-10-01, 2026-11-10, 2",
            "2026-10-01, 2026-11-29, 21",      // V：一般值，一半
            "2026-11-10, 2026-12-31, 41",      // V：晚一天開始
            "2026-11-09, 2026-12-20, 42",      // V：剛好等於案件期間
            "2026-11-08, 2026-12-21, 42",      // V：前後各多一天，不會超過 100%
            "2026-12-20, 2027-01-31, 1",       // V：在結束日當天開始
            "2026-12-21, 2027-01-31, 0",       // I：在結束日隔天才開始
    })
    void availabilityOverlap(LocalDate from, LocalDate to, int days) {
        var r = evaluate(role(), candidate().available(from, to));
        assertEquals(days / 42.0, part(r, "T"), EPS);
        assertEquals(days > 0, r.passed());
        assertEquals(days == 0, r.blockedBy().contains("G3：可用期間與案件期間不重疊"));
        assertEquals(days > 0, r.reasons().stream().anyMatch(x -> x.equals("每週 8 小時（需求 6），期間重疊 " + Math.round(days / 42.0 * 100) + "%")), r.reasons().toString());
    }

    @Test
    @DisplayName("EP-D10～D15：日期沒填、期間顛倒、只有一天")
    void unusualPeriods() {
        LocalDate day = START;
        assertEquals(1.0, RankingEngine.overlapRatio(null, END, START, END), "案件沒有開始日：不限制期間");
        assertEquals(1.0, RankingEngine.overlapRatio(START, null, START, END), "案件沒有結束日：不限制期間");
        assertEquals(1.0, RankingEngine.overlapRatio(null, END, null, null), "案件沒有期間時，同學沒填也不擋");
        assertEquals(0.0, RankingEngine.overlapRatio(START, END, null, END), "同學沒填開始日：不能當成有空");
        assertEquals(0.0, RankingEngine.overlapRatio(START, END, START, null), "同學沒填結束日：不能當成有空");
        assertEquals(1.0, RankingEngine.overlapRatio(day, day, day, day), "只有一天的案件，那天有空就是 100%");
        assertEquals(0.5, RankingEngine.overlapRatio(day, day.plusDays(1), day, day), "兩天裡有一天有空");
        assertEquals(0.0, RankingEngine.overlapRatio(day, day.minusDays(1), day.minusDays(5), day.plusDays(5)), "結束日早於開始日：不通過，也不會除以零");
        assertEquals(0.0, RankingEngine.overlapRatio(day, day.minusDays(2), day.minusDays(5), day.plusDays(5)), "期間顛倒兩天以上也一樣");
    }

    // ---------- G2 必要技能：分數與階級（需求 中階，70 分起） ----------
    @ParameterizedTest(name = "EP-S{index}：Vue {0} 分 → {1}")
    @CsvSource(nullValues = "-", value = {
            "0,   G2：缺少必要技能 Vue",
            "1,   'G2：Vue 未達初階，未達 中階'",        // 有這項技能但分數最低
            "59,  'G2：Vue 未達初階，未達 中階'",
            "60,  'G2：Vue 初階，未達 中階'",
            "69,  'G2：Vue 初階，未達 中階'",            // I：接縫下側
            "70,  -",                                   // V：剛好到門檻
            "71,  -",
            "84,  -",
            "85,  -",                                   // V：進階的下緣
            "100, -",                                   // V：最大值
    })
    void requiredSkill(int score, String blocked) {
        var r = evaluate(role().skills(List.of(VUE_REQUIRED)), candidate().skill(VUE, score));
        assertEquals(blocked == null ? List.of() : List.of(blocked), r.blockedBy());
        assertEquals(blocked == null ? score / 100.0 : 0, part(r, "S"), EPS, "沒過門檻的必要技能一分都不算");
    }

    // ---------- 加分技能：半計的上下緣（需求 初階，60 分起） ----------
    @ParameterizedTest(name = "EP-B{index}：資料視覺化 {0} 分 → 技能分項 {1}")
    @CsvSource({"0, 0.0", "1, 0.008", "30, 0.25", "59, 0.492", "60, 0.6", "61, 0.61", "100, 1.0"})
    void optionalSkill(int score, double s) {
        var r = evaluate(role().skills(List.of(CHART_OPTIONAL)), candidate().skill(CHART, score));
        assertTrue(r.passed(), "加分技能不足不會被擋");
        assertEquals(s, part(r, "S"), EPS);
        String expected = score == 0 ? "資料視覺化 無此技能（加分項）" : score < 60 ? "資料視覺化 未達初階，未達 初階（加分項，半計）" : "資料視覺化 " + RankingEngine.tierName(tierOf(score)) + "（需求 初階）";
        assertEquals(expected, r.reasons().get(0));
    }

    @Test
    @DisplayName("EP-B8～B10：完全沒有技能條件、門檻分數為 0、必要技能算兩倍重")
    void skillWeightsAndEmptyRequirement() {
        assertEquals(0.0, part(evaluate(role().skills(List.of()), candidate()), "S"), "沒有技能條件時不會除以零");
        var zeroMin = new RankingEngine.RoleSkill(CHART, "資料視覺化", 1, 0, false);
        assertEquals(1.0, part(evaluate(role().skills(List.of(zeroMin)), candidate().skill(CHART, 2).level(CHART, 0)), "S"), EPS, "門檻分數沒設定時以 1 當分母");
        assertEquals((2 * 0.9 + 1 * 0.6) / 3, part(evaluate(role(), candidate().skill(CHART, 60)), "S"), EPS);
    }

    // ---------- G4 名額 ----------
    @ParameterizedTest(name = "EP-Q{index}：招募中 {0}、剩 {1} 位 → {2}")
    @CsvSource(nullValues = "-", value = {
            "true,  2,  -", "true,  1,  -", "true, 0, G4：此角色名額已滿", "true, -1, G4：此角色名額已滿",
            "false, 1, G4：案件不在招募中", "false, 0, G4：案件不在招募中"})
    void seats(boolean open, int seats, String blocked) {
        assertEquals(blocked == null ? List.of() : List.of(blocked), evaluate(role().open(open).seats(seats), candidate()).blockedBy());
    }

    // ---------- R 評價 ----------
    @ParameterizedTest(name = "EP-R{index}：互評 {0}、得獎 {1} → 評價分項 {2}")
    @CsvSource(nullValues = "-", value = {
            "-,   0,    0.375",       // 沒有互評：用 0.5
            "0,   0,    0.0",
            "0.5, 0,    0.375",
            "1,   0,    0.75",
            "1,   0.01, 0.753",
            "1,   0.99, 0.998",
            "1,   1,    1.0",         // 上緣
            "1,   1.01, 1.0",         // 超過 1 要封頂
            "1,   3,    1.0",
    })
    void reviewAndAward(Double peer, double award, double r) {
        var res = evaluate(role(), candidate().peer(peer).award(award));
        assertEquals(r, part(res, "R"), EPS);
        assertEquals(award > 0, res.reasons().contains("得獎加成 " + String.format("%.2f", Math.min(award, 1))));
        assertEquals(award > 0, res.reasons().stream().anyMatch(x -> x.startsWith("得獎加成")), "沒得獎就不寫這一句");
        assertEquals(peer == null, res.reasons().contains("尚無互評紀錄（冷啟動 0.5）"));
        assertEquals(peer != null, res.reasons().contains("合作標籤：平均每則互評 " + (peer == null ? "" : String.format("%.1f", peer * 3)) + " 個"));
    }

    // ---------- P 回應率 ----------
    @ParameterizedTest(name = "EP-P{index}：回應率 {0} → {1}")
    @CsvSource({"-0.01, 0.0, 0", "0, 0.0, 0", "0.01, 0.01, 1", "0.5, 0.5, 50", "0.99, 0.99, 99", "1, 1.0, 100", "1.01, 1.0, 100"})
    void responseRate(double rate, double p, int shown) {
        var r = evaluate(role(), candidate().response(rate));
        assertEquals(p, part(r, "P"), EPS);
        assertTrue(r.reasons().contains("回應率 " + shown + "%"), r.reasons().toString());
    }

    // ---------- 可信度係數 ----------
    @ParameterizedTest(name = "EP-K{index}：係數 {0} → 技能分項 {1}")
    @CsvSource({"0.6, 0.54, true", "0.99, 0.891, true", "1.0, 0.9, false"})
    void credibility(double c, double s, boolean explained) {
        var r = evaluate(role().skills(List.of(VUE_REQUIRED)), candidate().credibility(c));
        assertEquals(s, part(r, "S"), EPS);
        assertEquals(c, part(r, "credibility"));
        assertEquals(explained, r.reasons().contains("可信度係數 " + c + "（隊友評為與檔案不符）"));
    }

    // ---------- C 跨系 ----------
    @ParameterizedTest(name = "EP-C{index}：{0}／{1} → {2}")
    @CsvSource(nullValues = "-", value = {
            "資電學院, 資訊工程學系, 1.0, 跨學院（資電學院 ↔ 商學院）",
            "商學院, 行銷學系, 0.5, 同學院不同系（行銷學系）",
            "商學院, 企業管理學系, 0.0, 同系",
            "-, 企業管理學系, 1.0, 跨學院（null ↔ 商學院）",
            "商學院, -, 0.5, 同學院不同系（null）"})
    void crossDepartment(String college, String dept, double c, String reason) {
        var r = evaluate(role(), candidate().from(college, dept));
        assertEquals(c, part(r, "C"));
        assertEquals(reason, r.reasons().get(r.reasons().size() - 1));
    }

    // ---------- 分數與加權後的分項 ----------
    @Test
    @DisplayName("EP-W1：每一個加權後的分項都等於 100 × 權重 × 分項，加起來是總分")
    void weightedPartsAddUpToTheScore() {
        // 五個分項都不是 0 也不是 1，權重也都不一樣，任何一個乘號或加號寫錯都會露出來
        var w = new RankingEngine.Weights(0.35, 0.25, 0.18, 0.12, 0.10);
        var r = ENGINE.evaluate(role().hours(10).build(), candidate().hours(10).available(START, START.plusDays(20)).peer(0.6).award(0.4).response(0.7)
                .from("商學院", "行銷學系").build(), w);
        assertEquals(0.867, part(r, "S"), EPS); assertEquals(0.5, part(r, "T"), EPS); assertEquals(0.55, part(r, "R"), EPS);
        assertEquals(0.7, part(r, "P"), EPS); assertEquals(0.5, part(r, "C"), EPS);
        assertEquals(30.333, part(r, "S_weighted"), EPS); assertEquals(12.5, part(r, "T_weighted"), EPS); assertEquals(9.9, part(r, "R_weighted"), EPS);
        assertEquals(8.4, part(r, "P_weighted"), EPS); assertEquals(5.0, part(r, "C_weighted"), EPS);
        assertEquals(66.1, r.score(), "30.333 + 12.5 + 9.9 + 8.4 + 5 = 66.133，四捨五入到小數一位");
        assertTrue(r.passed());
    }

    @Test
    @DisplayName("EP-W2：使用者編號、手上隊伍數、技能的可信狀態照原樣帶出")
    void carriesIdentityAndTrustThrough() {
        var r = evaluate(role(), candidate().active(3).trust(VUE, "已驗證"));
        assertEquals(1, r.userId()); assertEquals(3, r.activeCases());
        assertEquals("Vue 進階・已驗證（需求 中階）", r.reasons().get(0));
        assertEquals("資料視覺化 中階（需求 初階）", r.reasons().get(1), "沒有可信狀態時不留分隔點");
    }

    @ParameterizedTest(name = "EP-T{index}：階級 {0} → {1}")
    @CsvSource({"-1, 未達初階", "0, 未達初階", "1, 初階", "2, 中階", "3, 進階", "4, 進階"})
    void tierNames(int tier, String name) { assertEquals(name, RankingEngine.tierName(tier)); }
}
