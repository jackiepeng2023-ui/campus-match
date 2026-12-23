package tw.edu.fcu.campus.ranking;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static tw.edu.fcu.campus.ranking.EngineFixture.*;

/**
 * 四道門檻的決策表。規則：四道都過才進名單；沒過的要把每一個原因都列出來（同學才知道要補什麼），順序固定是 G1 → G2 → G3 → G4。
 * 欄位：發案方本人、已是成員、有待處理、必要技能達標、時數夠、期間重疊、招募中、還有名額。
 */
@DisplayName("排序引擎：四道門檻的決策表")
class RankingEngineDecisionTableTest {
    @ParameterizedTest(name = "DT-{0}")
    @CsvSource(nullValues = "-", value = {
            // 編號, 本人, 成員, 待處理, 技能, 時數, 期間, 招募, 名額, 擋下的門檻
            "R1,  N, N, N, Y, Y, Y, Y, Y, -",
            "R2,  Y, N, N, Y, Y, Y, Y, Y, G1",
            "R3,  N, Y, N, Y, Y, Y, Y, Y, G1",
            "R4,  N, N, Y, Y, Y, Y, Y, Y, G1",
            "R5,  N, N, N, N, Y, Y, Y, Y, G2",
            "R6,  N, N, N, Y, N, Y, Y, Y, G3",
            "R7,  N, N, N, Y, Y, N, Y, Y, G3",
            "R8,  N, N, N, Y, Y, Y, N, Y, G4",
            "R9,  N, N, N, Y, Y, Y, Y, N, G4",
            "R10, N, N, N, N, N, Y, Y, Y, G2 G3",
            "R11, N, N, N, Y, N, N, Y, Y, G3 G3",
            "R12, N, N, N, Y, Y, Y, N, N, G4",             // 不在招募中就不再提名額，只列一個 G4
            "R13, Y, Y, Y, N, N, N, N, N, G1 G1 G1 G2 G3 G3 G4",
    })
    void gates(String rule, String owner, String member, String pending, String skill, String hours, String period, String open, String seat, String gates) {
        var c = candidate().identity(yes(owner), yes(member), yes(pending)).skill(VUE, yes(skill) ? 90 : 65).hours(yes(hours) ? 8 : 2);
        if (!yes(period)) c.available(END.plusDays(1), END.plusDays(30));
        var r = evaluate(role().open(yes(open)).seats(yes(seat) ? 1 : 0), c);
        List<String> expected = gates == null ? List.of() : List.of(gates.split(" "));
        assertEquals(expected, r.blockedBy().stream().map(x -> x.substring(0, 2)).toList(), rule + "：" + r.blockedBy());
        assertEquals(expected.isEmpty(), r.passed());
    }

    @org.junit.jupiter.api.Test
    @DisplayName("DT-G1：三種身分各有自己的說明")
    void identityMessages() {
        var r = evaluate(role(), candidate().identity(true, true, true));
        assertEquals(List.of("G1：發案方本人", "G1：已是本案成員", "G1：已有待處理的申請或邀請"), r.blockedBy());
    }

    private static boolean yes(String v) { return "Y".equals(v); }
}
