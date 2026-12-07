package tw.edu.fcu.campus.assistant;

import org.junit.jupiter.api.Test;

import java.util.*;

import static org.junit.jupiter.api.Assertions.*;

/**
 * AI 助理給學生看的內容（規格書第 11、12 節）：卡片不帶分數與分項，回覆文字不出現系統內部用語。
 * 這裡測的是「進卡片之前」的那一層；三個媒合 Agent 自己的計算在 MatchingAgentsTest。
 */
class StudentFacingTest {
    /** 卡片裡任何一層都不能有這些欄位 */
    private static final Set<String> SCORE_KEYS = Set.of("fit", "score", "coverage", "depth", "breakdown", "confidence", "activeCases", "platformTeams", "trace");

    private static void assertNoScores(Object o, String path) {
        if (o instanceof Map<?, ?> m) for (var e : m.entrySet()) {
            assertFalse(SCORE_KEYS.contains(String.valueOf(e.getKey())), "卡片不該有 " + path + "." + e.getKey());
            assertNoScores(e.getValue(), path + "." + e.getKey());
        } else if (o instanceof List<?> l) for (Object x : l) assertNoScores(x, path + "[]");
    }

    private static Map<String, Object> map(Object... kv) {
        Map<String, Object> m = new LinkedHashMap<>();
        for (int i = 0; i < kv.length; i += 2) m.put((String) kv[i], kv[i + 1]);
        return m;
    }

    @Test
    void competitionCardKeepsSkillsAndNotesButNoScore() {
        Map<String, Object> c = map("id", 3, "name", "全國資料創新應用競賽", "shortName", "資料創新賽", "fit", 71.4, "coverage", 0.686, "depth", 0.9, "eligible", true,
                "blockedBy", List.of(), "coreMet", 1, "coreTotal", 2, "strengths", List.of(), "weaknesses", List.of(), "gaps", List.of(),
                "reasons", List.of("核心技能 2 項裡已具備 1 項：Python（進階・已驗證）", "還缺：簡報設計 → 可以找互補的隊友補上"));
        Map<String, Object> card = AssistantTools.studentCompetition(c);
        assertNoScores(card, "competition");
        assertEquals(true, card.get("rated"));
        assertEquals(c.get("reasons"), card.get("notes"));
        assertFalse(card.containsKey("reasons"));
        assertEquals(1, card.get("coreMet")); assertEquals("資料創新賽", card.get("shortName"));
        assertEquals(71.4, c.get("fit"), "原本的資料不能被改到（同一份還要給排序用）");

        Map<String, Object> listed = AssistantTools.studentCompetition(map("id", 4, "name", "只列出、沒有評估的比賽", "skills", List.of()));
        assertEquals(false, listed.get("rated"));
        assertFalse(listed.containsKey("notes"));
    }

    @Test
    void candidateCardHasReasonsAndHoursButNoRankingNumbers() {
        Map<String, Object> c = map("userId", 12, "name", "陳同學", "department", "企業管理學系", "college", "商學院", "degree", "BACHELOR", "year", 3,
                "score", 78.6, "breakdown", Map.of("S", 0.8, "T", 1.0, "R", 0.5, "P", 0.9, "C", 1.0), "activeCases", 1,
                "fills", List.of(map("skillId", 5, "name", "商業企劃")), "partial", List.of(),
                "complementReasons", List.of("補上團隊缺口：商業企劃（中階・修課成績）［核心］", "跨學院：商學院・企業管理學系"),
                "reasons", List.of("商業企劃 中階（需求 中階）", "每週 8 小時（需求 4），期間重疊 100%", "尚無互評紀錄（冷啟動 0.5）", "回應率 90%", "可信度係數 0.6（隊友評為與檔案不符）"));
        Map<String, Object> card = AssistantTools.studentCandidate(c);
        assertNoScores(card, "candidate");
        assertEquals(Set.of("userId", "name", "department", "college", "degree", "year", "fills", "partial", "why", "hoursPerWeek"), card.keySet());
        assertEquals(8, card.get("hoursPerWeek"));
        assertEquals(c.get("complementReasons"), card.get("why"));
        assertFalse(String.valueOf(card).contains("可信度") || String.valueOf(card).contains("回應率") || String.valueOf(card).contains("冷啟動"), "排序分項的說明不進卡片：" + card);
    }

    @Test
    void candidateWithoutHoursReasonSimplyHasNoHours() {
        Map<String, Object> card = AssistantTools.studentCandidate(map("userId", 1, "name", "林同學", "department", "資訊工程學系", "college", "資訊電機學院", "degree", "MASTER", "year", 1,
                "score", 50.0, "fills", List.of(), "partial", List.of(), "complementReasons", List.of(), "reasons", List.of("同系")));
        assertFalse(card.containsKey("hoursPerWeek"));
    }

    @Test
    void teacherCardHasReasonsAndThingsToConfirmButNoScore() {
        Map<String, Object> t = map("teacherId", 9, "name", "王老師", "title", "教授", "department", "資訊工程學系", "college", "資訊電機學院",
                "fit", 82.5, "breakdown", Map.of("E", 0.9, "G", 1.0, "D", 1.0, "K", 0.4), "platformTeams", 2,
                "matchedSkills", List.of(map("skillId", 2, "name", "機器學習", "importance", "CORE", "confidence", 0.9)), "missingSkills", List.of("簡報設計"),
                "expertise", "機器學習、電腦視覺", "research", "醫療影像", "coaching", "指導學生參加資料創新賽", "profileUrl", "https://example.edu/t/9", "sourceUrl", "https://example.edu/cs",
                "crawledAt", "2026-11-01", "reasons", List.of("專長涵蓋需求技能 1／2：機器學習［核心］"), "toConfirm", List.of("老師本學期是否還能指導隊伍（平台沒有教師的時間與名額資料）"));
        Map<String, Object> card = AssistantTools.studentTeacher(t);
        assertNoScores(card, "teacher");
        assertEquals(List.of(Map.of("skillId", 2, "name", "機器學習", "importance", "CORE")), card.get("matchedSkills"));
        assertEquals(t.get("reasons"), card.get("reasons")); assertEquals(t.get("toConfirm"), card.get("toConfirm"));
        assertEquals("王老師", card.get("name")); assertEquals("https://example.edu/t/9", card.get("profileUrl"));
    }

    @Test
    void replyTextSwapsInternalTermsForPlainWords() {
        String out = AssistantService.plainWords("競賽 Agent 依契合度排序；你的 Skill Profile 通過資格閘門。我用 recommend_teammates 找了隊友，媒合分數最高的是 [[S1]]。目前是規則模式。");
        for (String bad : List.of("契合度", "Agent", "Skill Profile", "閘門", "媒合分數", "規則模式", "recommend_teammates")) assertFalse(out.contains(bad), bad + " 還在：" + out);
        assertTrue(out.contains("適合程度") && out.contains("找隊友") && out.contains("[[S1]]"), out);
    }

    @Test
    void replyTextLeavesCompetitionNamesAndRulesAlone() {
        // 比賽名稱或簡章裡真的有 Agent、權重、分數這些字：不能改到
        String s = "「生成式 AI Agent 創新應用競賽」報名截止 2026-12-20。簡章寫：評分權重為創意 40%、技術 60%，初賽 70 分以上進決賽。";
        assertEquals(s, AssistantService.plainWords(s));
        assertNull(AssistantService.plainWords(null));
    }
}
