package tw.edu.fcu.campus.ranking;

import net.jqwik.api.*;
import net.jqwik.api.constraints.DoubleRange;
import net.jqwik.api.constraints.IntRange;
import net.jqwik.api.constraints.Size;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static tw.edu.fcu.campus.ranking.EngineFixture.*;

/**
 * 排序引擎的屬性測試（jqwik）：不指定答案，改檢查不管輸入是什麼都要成立的規則。
 * 前半是不變量，後半是變質關係（改一個輸入，結果只能往一個方向變）與差分測試（和權重調整器的公式互相對照）。
 */
@Label("排序引擎：不變量與變質關係")
class RankingEnginePropertyTest {

    /** 隨機的職缺與同學：時數、期間、技能、評價、回應率、可信度、學院都會變 */
    record Pair(RoleBuilder role, CandidateBuilder candidate, RankingEngine.Weights weights) {
        RankingEngine.Result run() { return ENGINE.evaluate(role.build(), candidate.build(), weights); }
    }

    @Provide
    Arbitrary<RankingEngine.Weights> weights() {
        // 四個切點把 100 切成五段，加起來一定是 100
        return Arbitraries.integers().between(0, 100).list().ofSize(4).map(cuts -> {
            List<Integer> c = new ArrayList<>(cuts); Collections.sort(c);
            return new RankingEngine.Weights(c.get(0) / 100.0, (c.get(1) - c.get(0)) / 100.0, (c.get(2) - c.get(1)) / 100.0, (c.get(3) - c.get(2)) / 100.0, (100 - c.get(3)) / 100.0);
        });
    }

    @Provide
    Arbitrary<Pair> pairs() {
        List<List<RankingEngine.RoleSkill>> requirements = List.of(List.of(VUE_REQUIRED, CHART_OPTIONAL), List.of(CHART_OPTIONAL), List.of(VUE_REQUIRED), List.of());
        Arbitrary<RoleBuilder> roles = Combinators.combine(Arbitraries.integers().between(0, 40), Arbitraries.integers().between(-1, 3), Arbitraries.of(true, false), Arbitraries.of(requirements))
                .as((h, seats, open, skills) -> role().hours(h).seats(seats).open(open).skills(skills));
        Arbitrary<CandidateBuilder> people = Combinators.combine(Arbitraries.integers().between(0, 100), Arbitraries.integers().between(0, 100), Arbitraries.integers().between(0, 40),
                        Arbitraries.integers().between(-60, 60), Arbitraries.doubles().between(0, 1).injectNull(0.2), Arbitraries.doubles().between(0, 2),
                        Arbitraries.doubles().between(0, 1), Arbitraries.doubles().between(0.6, 1))
                .as((vue, chart, hours, shift, peer, award, response, cred) -> candidate().skill(VUE, vue).skill(CHART, chart).hours(hours)
                        .available(START.plusDays(shift), END.plusDays(shift)).peer(peer).award(award).response(response).credibility(cred));
        Arbitrary<String[]> homes = Arbitraries.of(new String[]{"資電學院", "資訊工程學系"}, new String[]{"商學院", "行銷學系"}, new String[]{"商學院", "企業管理學系"});
        return Combinators.combine(roles, people, homes, weights()).as((r, c, h, w) -> new Pair(r, c.from(h[0], h[1]), w));
    }

    // ---------- 不變量 ----------
    @Property
    @Label("PB-1：分數一定在 0 到 100，每個分項一定在 0 到 1")
    void scoreAndPartsStayInRange(@ForAll("pairs") Pair p) {
        var r = p.run();
        assertTrue(r.score() >= 0 && r.score() <= 100, "分數 " + r.score());
        for (String k : WeightTuner.KEYS) assertTrue(part(r, k) >= 0 && part(r, k) <= 1, k + " = " + part(r, k));
    }

    @Property
    @Label("PB-2：總分等於五個加權分項的和（誤差只來自四捨五入）")
    void scoreIsTheSumOfItsParts(@ForAll("pairs") Pair p) {
        var r = p.run();
        double sum = WeightTuner.KEYS.stream().mapToDouble(k -> part(r, k + "_weighted")).sum();
        assertEquals(sum, r.score(), 0.05 + 5 * 0.0005 + 1e-9);
    }

    @Property
    @Label("PB-3：能不能進名單和權重無關")
    void gatesDoNotDependOnWeights(@ForAll("pairs") Pair p, @ForAll("weights") RankingEngine.Weights other) {
        assertEquals(p.run().blockedBy(), ENGINE.evaluate(p.role().build(), p.candidate().build(), other).blockedBy());
    }

    @Property
    @Label("PB-4：通過 ⇔ 沒有任何被擋的原因；同樣的輸入得到同樣的結果")
    void passedMeansNothingBlockedAndResultIsRepeatable(@ForAll("pairs") Pair p) {
        var r = p.run();
        assertEquals(r.blockedBy().isEmpty(), r.passed());
        assertEquals(r, p.run());
    }

    @Property
    @Label("PB-5：給同學看的理由不會出現技能分數，也沒有互評算出來的句子")
    void publicReasonsNeverLeakScores(@ForAll @IntRange(min = 1, max = 100) int vue, @ForAll @IntRange(min = 1, max = 100) int chart, @ForAll @DoubleRange(min = 0.6, max = 0.99) double cred) {
        var r = evaluate(role(), candidate().skill(VUE, vue).skill(CHART, chart).credibility(cred).award(0.5));
        for (String x : RankingService.publicReasons(r.reasons())) {
            if (x.startsWith("Vue") || x.startsWith("資料視覺化")) assertFalse(x.matches(".*\\d.*"), "技能的理由不能有數字：" + x);
            for (String word : List.of("可信度", "互評", "合作標籤", "得獎")) assertFalse(x.contains(word), x);
        }
    }

    @Property
    @Label("PB-6：技能條件的先後順序不影響分數")
    void orderOfSkillsDoesNotMatter(@ForAll @IntRange(min = 0, max = 100) int a, @ForAll @IntRange(min = 0, max = 100) int b) {
        var c = candidate().skill(VUE, a).skill(CHART, b);
        assertEquals(evaluate(role().skills(List.of(VUE_REQUIRED, CHART_OPTIONAL)), c).score(), evaluate(role().skills(List.of(CHART_OPTIONAL, VUE_REQUIRED)), c).score());
    }

    // ---------- 變質關係：只改一個輸入 ----------
    @Property
    @Label("MR-1：某項技能的分數變高，總分不會變低")
    void moreSkillNeverHurts(@ForAll("pairs") Pair p, @ForAll boolean vue, @ForAll @IntRange(min = 0, max = 100) int x, @ForAll @IntRange(min = 0, max = 100) int y) {
        int id = vue ? VUE : CHART;
        p.candidate().skill(id, Math.min(x, y)); double low = p.run().score();
        p.candidate().skill(id, Math.max(x, y)); double high = p.run().score();
        assertTrue(high >= low, low + " → " + high);
    }

    @Property
    @Label("MR-2：每週時數變多，總分不會變低，原本通過的不會變成被擋")
    void moreHoursNeverHurt(@ForAll("pairs") Pair p, @ForAll @IntRange(min = 0, max = 30) int extra) {
        var before = p.run();
        p.candidate().hours(p.candidate().hours + extra);
        var after = p.run();
        assertTrue(after.score() >= before.score());
        if (before.passed()) assertTrue(after.passed());
    }

    @Property
    @Label("MR-3：互評、得獎、回應率變好，總分不會變低，也不影響能不能進名單")
    void betterRecordNeverHurts(@ForAll("pairs") Pair p, @ForAll @DoubleRange(min = 0, max = 1) double better, @ForAll @IntRange(min = 0, max = 2) int which) {
        double start = which == 0 ? (p.candidate().peer == null ? 0.5 : p.candidate().peer) : which == 1 ? p.candidate().award : p.candidate().response;
        var before = p.run();
        double next = Math.max(start, better);
        if (which == 0) p.candidate().peer(next); else if (which == 1) p.candidate().award(next); else p.candidate().response(next);
        var after = p.run();
        assertTrue(after.score() >= before.score());
        assertEquals(before.blockedBy(), after.blockedBy());
    }

    @Property
    @Label("MR-4：案件期間與可用期間一起往後移，結果不變")
    void shiftingBothPeriodsChangesNothing(@ForAll("pairs") Pair p, @ForAll @IntRange(min = -400, max = 400) int days) {
        var before = p.run();
        p.role().period(p.role().start.plusDays(days), p.role().end.plusDays(days));
        p.candidate().available(p.candidate().from.plusDays(days), p.candidate().to.plusDays(days));
        assertEquals(before, p.run());
    }

    // ---------- 差分測試：和權重調整器的公式互相對照 ----------
    @Property
    @Label("DF-1：調整器用存下來的分項重算，和引擎的分數最多差 0.1（分項只存到小數三位）")
    void tunerAgreesWithTheEngine(@ForAll("pairs") Pair p) {
        var r = p.run();
        assertEquals(r.score(), WeightTuner.score(r.breakdown(), p.weights()), 0.1 + 1e-9);
    }

    @Property
    @Label("DF-2：調整器排出來的名次，就是分數由高到低、同分時手上隊伍少的在前")
    void tunerOrderIsSorted(@ForAll @Size(min = 1, max = 12) List<@IntRange(min = 0, max = 1000) Integer> parts, @ForAll("weights") RankingEngine.Weights w) {
        List<WeightTuner.Row> rows = new ArrayList<>();
        for (int i = 0; i < parts.size(); i++) {
            double v = parts.get(i) / 1000.0;
            rows.add(new WeightTuner.Row(100 - i, Map.of("S", v, "T", 1 - v, "R", v / 2, "P", 0.5, "C", i % 2), i % 3));
        }
        List<Integer> order = WeightTuner.order(rows, w);
        assertEquals(rows.size(), order.size());
        for (int i = 1; i < order.size(); i++) {
            int a = order.get(i - 1), b = order.get(i);
            var ra = rows.stream().filter(r -> r.userId() == a).findFirst().orElseThrow(); var rb = rows.stream().filter(r -> r.userId() == b).findFirst().orElseThrow();
            double sa = WeightTuner.score(ra.breakdown(), w), sb = WeightTuner.score(rb.breakdown(), w);
            assertTrue(sa > sb || sa == sb && (ra.activeCases() < rb.activeCases() || ra.activeCases() == rb.activeCases() && a < b), a + " 在 " + b + " 前面");
        }
    }
}
