package tw.edu.fcu.campus;

import org.junit.jupiter.api.Test;
import tw.edu.fcu.campus.cases.TeamService;
import tw.edu.fcu.campus.ranking.RankingEngine;

import java.time.LocalDate;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/** 推薦排序引擎：閘門與公式的單元測試（對應 D37、D38、D41、D53） */
class RankingEngineTest {
    private final RankingEngine engine = new RankingEngine();
    private final LocalDate s = LocalDate.of(2026, 11, 9), e = LocalDate.of(2026, 12, 20);
    // Vue 必要、至少中階（70）；資料視覺化 加分、至少初階（60）
    private final RankingEngine.Role role = new RankingEngine.Role(6, s, e,
            List.of(new RankingEngine.RoleSkill(8, "Vue", 2, 70, true), new RankingEngine.RoleSkill(13, "資料視覺化", 1, 60, false)),
            "商學院", "企業管理學系", true, 1);

    private static int tier(int score) { return score >= 85 ? 3 : score >= 70 ? 2 : score >= 60 ? 1 : 0; }

    private RankingEngine.Candidate cand(Map<Integer, Integer> scores, int hours, Double peer, double award, double resp, double cred,
                                         String college, String dept, boolean owner, boolean member, boolean pending) {
        Map<Integer, Integer> levels = new HashMap<>();
        Map<Integer, String> trust = new HashMap<>();
        scores.forEach((k, v) -> { levels.put(k, tier(v)); trust.put(k, "修課成績"); });
        return new RankingEngine.Candidate(1, "A", college, dept, scores, levels, trust, hours, s.minusDays(10), e.plusDays(10),
                peer, award, resp, cred, owner, member, pending, 0);
    }

    @Test
    void passesAllGatesAndScoresByFormula() {
        var r = engine.evaluate(role, cand(Map.of(8, 95, 13, 80), 8, null, 0, 1.0, 1.0, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertTrue(r.passed(), r.blockedBy().toString());
        // S = (2×0.95 + 1×0.80)/3 = 0.9；T = 1；R = 0.75×0.5 = 0.375；P = 1；C = 1
        double expected = 100 * (0.40 * 0.9 + 0.20 * 1 + 0.20 * 0.375 + 0.10 * 1 + 0.10 * 1);
        assertEquals(expected, r.score(), 0.05);
        assertEquals(0.9, r.breakdown().get("S"), 0.001);
        assertEquals(1.0, r.breakdown().get("C"));
    }

    @Test
    void reasonsShowTierAndTrustButNeverScores() {
        var r = engine.evaluate(role, cand(Map.of(8, 95, 13, 80), 8, null, 0, 1.0, 1.0, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        String all = String.join("｜", r.reasons());
        assertTrue(all.contains("Vue 進階・修課成績（需求 中階）"), all);
        assertFalse(all.contains("95"), "理由不得揭露技能分數（D16）：" + all);
    }

    /** 互評表單寫明「實際能力和履歷相符嗎」不會公開：隊長拿到的推薦名單裡，不能有由互評算出來的數字與理由（規格書第 12 節） */
    @Test
    void whatOtherStudentsGetHasNothingDerivedFromPeerReviews() {
        // 這位同學有互評、得過獎，而且被隊友評為與檔案不符（可信度係數 0.6）
        var r = engine.evaluate(role, cand(Map.of(8, 95, 13, 80), 8, 0.67, 0.5, 0.9, 0.6, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        String full = String.join("｜", r.reasons());
        assertTrue(full.contains("可信度係數 0.6") && full.contains("合作標籤") && full.contains("得獎加成"), "管理員看的完整理由：" + full);
        var shown = tw.edu.fcu.campus.ranking.RankingService.publicReasons(r.reasons());
        String all = String.join("｜", shown);
        for (String word : List.of("可信度", "相符", "互評", "合作標籤", "得獎", "冷啟動")) assertFalse(all.contains(word), "不該給其他同學看：" + all);
        assertTrue(all.contains("Vue 進階・修課成績（需求 中階）") && all.contains("回應率 90%") && all.contains("跨學院"), all);
        // 沒有互評紀錄的人也一樣不寫出來
        var cold = engine.evaluate(role, cand(Map.of(8, 95), 8, null, 0, 1.0, 1.0, "商學院", "行銷學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertFalse(String.join("｜", tw.edu.fcu.campus.ranking.RankingService.publicReasons(cold.reasons())).contains("互評"));

        var st = new tw.edu.fcu.campus.user.StatsService.Stats(0.67, 3.8, 2.0, 4, 0.5, 0.9, 9, 1, 0.6, 3, 1);
        var pub = st.toPublicMap();
        assertNull(pub.get("avgRating")); assertNull(pub.get("avgMatch")); assertNull(pub.get("peerScore"));
        assertEquals(1.0, pub.get("credibility")); assertEquals(0.0, pub.get("awardScore"));
        assertEquals(0.9, pub.get("responseRate")); assertEquals(3, pub.get("closedCases"));
        assertEquals(st.toMap().keySet(), pub.keySet(), "欄位都留著，舊的用戶端把它們當成必填");
        assertEquals(2.0, st.toMap().get("avgMatch"), "本人與管理員的版本不變");
    }

    @Test
    void requiredSkillBelowTierIsBlocked() {
        var r = engine.evaluate(role, cand(Map.of(8, 65), 8, null, 0, 1, 1, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertFalse(r.passed());
        assertEquals("G2：Vue 初階，未達 中階", r.blockedBy().get(0));
        var none = engine.evaluate(role, cand(Map.of(13, 90), 8, null, 0, 1, 1, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertEquals("G2：缺少必要技能 Vue", none.blockedBy().get(0));
    }

    @Test
    void optionalSkillBelowTierCountsHalfProportionally() {
        // 加分技能 50 分（未達初階 60）：0.5 × 50/60 = 0.4167；S = (2×0.9 + 0.4167)/3
        var r = engine.evaluate(role, cand(Map.of(8, 90, 13, 50), 8, null, 0, 1, 1, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertTrue(r.passed());
        assertEquals((2 * 0.9 + 0.5 * 50 / 60.0) / 3, r.breakdown().get("S"), 0.001);
    }

    @Test
    void insufficientHoursIsBlockedByTimeGate() {
        var r = engine.evaluate(role, cand(Map.of(8, 95), 2, null, 0, 1, 1, "創意設計學院", "創意設計學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertFalse(r.passed());
        assertTrue(r.blockedBy().stream().anyMatch(b -> b.startsWith("G3")));
    }

    @Test
    void ownerMemberAndPendingAreBlockedByIdentityGate() {
        assertFalse(engine.evaluate(role, cand(Map.of(8, 95), 8, null, 0, 1, 1, "x", "y", true, false, false), RankingEngine.Weights.DEFAULT).passed());
        assertFalse(engine.evaluate(role, cand(Map.of(8, 95), 8, null, 0, 1, 1, "x", "y", false, true, false), RankingEngine.Weights.DEFAULT).passed());
        assertFalse(engine.evaluate(role, cand(Map.of(8, 95), 8, null, 0, 1, 1, "x", "y", false, false, true), RankingEngine.Weights.DEFAULT).passed());
    }

    @Test
    void credibilityCoefficientLowersSkillScore() {
        var honest = engine.evaluate(role, cand(Map.of(8, 93), 8, 0.9, 0, 1, 1.0, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        var inflated = engine.evaluate(role, cand(Map.of(8, 93), 8, 0.9, 0, 1, 0.6, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertTrue(inflated.score() < honest.score());
        assertEquals(honest.breakdown().get("S") * 0.6, inflated.breakdown().get("S"), 0.01);
    }

    @Test
    void awardsLiftColdStartAboveNewcomerWithoutAwards() {
        var plain = engine.evaluate(role, cand(Map.of(8, 80), 8, null, 0, 1, 1, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        var awarded = engine.evaluate(role, cand(Map.of(8, 80), 8, null, 0.8, 1, 1, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertEquals(0.375, plain.breakdown().get("R"), 0.001);
        assertEquals(0.575, awarded.breakdown().get("R"), 0.001);
        assertTrue(awarded.score() > plain.score());
    }

    @Test
    void crossDepartmentBonusTiers() {
        double other = engine.evaluate(role, cand(Map.of(8, 80), 8, null, 0, 1, 1, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT).breakdown().get("C");
        double sameCollege = engine.evaluate(role, cand(Map.of(8, 80), 8, null, 0, 1, 1, "商學院", "行銷學系", false, false, false), RankingEngine.Weights.DEFAULT).breakdown().get("C");
        double sameDept = engine.evaluate(role, cand(Map.of(8, 80), 8, null, 0, 1, 1, "商學院", "企業管理學系", false, false, false), RankingEngine.Weights.DEFAULT).breakdown().get("C");
        assertEquals(1.0, other); assertEquals(0.5, sameCollege); assertEquals(0.0, sameDept);
    }

    @Test
    void fullRoleIsBlockedBySeatGate() {
        var full = new RankingEngine.Role(6, s, e, role.skills(), "商學院", "企業管理學系", true, 0);
        var r = engine.evaluate(full, cand(Map.of(8, 95), 8, null, 0, 1, 1, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertTrue(r.blockedBy().stream().anyMatch(b -> b.startsWith("G4")));
    }

    /**
     * 每週時數的閘門看的是「還能投入」的時數（履歷填的時數扣掉其他隊伍已經佔用的，待改進事項 6-b）；
     * 引擎輸出的原因要能改寫成給學生看的白話：本人看到自己還能投入幾小時，隊長看別人時不透露對方的時數。
     */
    @Test
    void hoursGateSpeaksOfRemainingHoursAndReadsPlainly() {
        var r = engine.evaluate(role, cand(Map.of(8, 95), 2, null, 0, 1, 1, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT);
        assertFalse(r.passed());
        assertEquals(List.of("G3：每週還能投入 2 小時，低於需求 6 小時"), r.blockedBy());
        assertEquals(List.of("每週時數不夠：你還能投入 2 小時，這支隊伍需要 6 小時"), TeamService.plain(r.blockedBy()));
        var other = TeamService.plain(r.blockedBy(), true);
        assertEquals(List.of("這位同學每週還能投入的時數不夠（這支隊伍每週需要 6 小時）"), other);
        assertFalse(other.get(0).contains("2 小時"));
        // 剛好夠就通過
        assertTrue(engine.evaluate(role, cand(Map.of(8, 95), 6, null, 0, 1, 1, "資電學院", "資訊工程學系", false, false, false), RankingEngine.Weights.DEFAULT).passed());
    }
}
