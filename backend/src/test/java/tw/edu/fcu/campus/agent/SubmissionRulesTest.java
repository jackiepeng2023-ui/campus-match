package tw.edu.fcu.campus.agent;

import org.junit.jupiter.api.Test;
import tw.edu.fcu.campus.common.ApiException;

import static org.junit.jupiter.api.Assertions.*;

/** 學生投稿比賽的網址規則（D105）：只收 http／https 的完整網址；比對重複時不分大小寫、結尾斜線與 # 之後的片段 */
class SubmissionRulesTest {
    @Test
    void officialUrlAcceptsOnlyHttpAndHttps() {
        assertEquals("https://contest.example.org/2027", StudentCompetitionService.officialUrl("  https://contest.example.org/2027 "));
        assertEquals("http://contest.example.org", StudentCompetitionService.officialUrl("http://contest.example.org"));
        for (String bad : new String[]{null, "", "contest.example.org", "javascript:alert(1)", "data:text/html,x", "ftp://example.org/a", "https://localhost/a",
                "https://user:pw@example.org/", "https://exa mple.org/", "mailto:a@example.org", "x".repeat(501)})
            assertThrows(ApiException.class, () -> StudentCompetitionService.officialUrl(bad), String.valueOf(bad));
    }

    @Test
    void normalizeIgnoresCaseTrailingSlashAndFragment() {
        String a = StudentCompetitionService.normalize("https://Contest.Example.org/Smart-Campus/");
        assertEquals("https://contest.example.org/smart-campus", a);
        assertEquals(a, StudentCompetitionService.normalize("https://contest.example.org/smart-campus#top"));
        assertEquals(a, StudentCompetitionService.normalize(" https://contest.example.org/smart-campus// "));
        assertNotEquals(a, StudentCompetitionService.normalize("https://contest.example.org/smart-campus?year=2027"));
    }
}
