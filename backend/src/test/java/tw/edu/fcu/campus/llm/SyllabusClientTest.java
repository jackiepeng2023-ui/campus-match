package tw.edu.fcu.campus.llm;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import java.net.http.HttpRequest;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;

/** 課綱擷取：用替身回應，不會連到學校的網站。看它挑哪一門課、什麼時候放棄、節錄裡有沒有個人聯絡資料 */
class SyllabusClientTest {
    private static final List<int[]> TERMS = List.of(new int[]{115, 1}, new int[]{114, 2});
    private static final String ENTRY = "<meta http-equiv=refresh content='0;url=https://coursesearch04.fcu.edu.tw/main.aspx?token=ab.c-1'>";
    private static final String DETAIL = """
            {"d":"{\\"success\\":true,\\"teachersInfo\\":[{\\"name\\":\\"不該出現的老師\\",\\"email\\":\\"x@fcu.edu.tw\\"}],
            \\"description\\":{\\"describe_ch\\":\\"<p>教 Python&nbsp;程式設計</p><br/>有問題寄 a.b@mail.fcu.edu.tw 或打 04-24517250 分機 3700\\"},
            \\"targets\\":[{\\"describe_ch\\":\\"會寫迴圈\\"},{\\"describe_ch\\":\\" \\"},{\\"describe_ch\\":\\"會用函式\\"}],
            \\"courseBankC\\":[{\\"core_item\\":\\"專業知能\\"},{\\"core_item\\":\\"專業知能\\"}],
            \\"iSoftwares\\":[{\\"soft_name\\":\\"PyCharm\\"}],\\"assistSoftwares\\":[{\\"soft_name\\":\\"\\"},{\\"soft_name\\":\\"Jupyter\\"}],
            \\"weeklyScds\\":[{\\"tpd_reading\\":\\"變數<br>型別\\"},{\\"tpd_reading\\":\\"\\"}]}"}""".replace("\n", "");

    /** 學校網站的替身：search 是查課的回應，page 是課綱頁的 Location，detail 是課綱 JSON */
    private static final class School {
        final List<HttpRequest> seen = new ArrayList<>();
        String entry = ENTRY, search = items(course("程式設計", "ICE101", "1234", 3)), location = "https://x/?token=a%2Eb#!/fullVer/cht", detail = DETAIL;
        int status = 200;
        Exception fail;
        SyllabusClient client() { return new SyllabusClient(true, 0, this::reply); }
        private SyllabusClient.Reply reply(HttpRequest r) throws Exception {
            seen.add(r); if (fail != null) throw fail;
            String u = r.uri().toString();
            return u.endsWith("GetType2Result") ? new SyllabusClient.Reply(status, search, "") : u.contains("SyllabusFullVer") ? new SyllabusClient.Reply(302, "", location)
                    : u.endsWith("GetCourseDetail") ? new SyllabusClient.Reply(200, detail, "") : new SyllabusClient.Reply(200, entry, "");
        }
        long searches() { return seen.stream().filter(r -> r.uri().toString().endsWith("GetType2Result")).count(); }
    }
    private static String course(String name, String code, String sel, double credit) {
        return "{\"sub_name\":\"" + name + "\",\"sub_id3\":\"" + code + "\",\"cls_name\":\"資訊一甲\",\"scr_selcode\":\"" + sel + "\",\"scr_credit\":" + credit + "}";
    }
    private static String items(String... c) { return "{\"items\":[" + String.join(",", c) + "]}"; }

    @Test
    void takesTheExcerptWithoutTeachersOrContactDetails() {
        School s = new School();
        SyllabusClient.Syllabus r = s.client().fetch("程式設計", null, TERMS).orElseThrow();
        assertEquals("程式設計", r.course()); assertEquals(115, r.year()); assertEquals(1, r.sms());
        assertTrue(r.sourceUrl().endsWith("?courseid=11511234&lang=cht"));
        assertEquals("""
                【課程描述】教 Python 程式設計
                有問題寄 [email] 或打 [電話] [電話]
                【課程目標】會寫迴圈；會用函式
                【核心能力】專業知能
                【學習工具】PyCharm、Jupyter
                【授課進度】變數 型別""", r.text());
        assertFalse(r.text().contains("不該出現的老師"));
        assertTrue(s.seen.stream().allMatch(q -> q.uri().getHost().endsWith(".fcu.edu.tw") && q.uri().getScheme().equals("https")));
    }

    @Test
    void theNodeIsAskedForOnceAndReused() {
        School s = new School(); SyllabusClient c = s.client();
        c.fetch("程式設計", null, TERMS); int first = s.seen.size();
        c.fetch("程式設計", null, TERMS);
        assertEquals(5, first);                                                 // 入口、進節點、查課、課綱頁、課綱
        assertEquals(3, s.seen.size() - first);
    }

    @ParameterizedTest(name = "{0} 對 {1} → {2}")
    @CsvSource({"程式設計,程式設計,4", "程式設計,程式 設計,4", "程式設計,程式設計(一),3", "程式設計,程式設計（二）,3", "微積分,微積分上,3", "程式設計,進階程式設計,2", "程式設計,程式設計與應用,2",
            "設計,程式設計實習,1", "程式設計,演算法,0", "ＡＩ概論,AI概論,4"})
    void nameScores(String query, String name, int score) { assertEquals(score, SyllabusClient.nameScore(query, name)); }

    @Test
    void picksTheMatchingCodeFirstThenTheSameNameWithCredits() {
        School s = new School();
        s.search = items(course("資料庫", "A1", "1111", 0), course("資料庫", "A2", "2222", 3), course("資料庫系統", "B9", "3333", 3), course("會計學", "B9", "4444", 3));
        assertTrue(s.client().fetch("資料庫", null, TERMS).orElseThrow().sourceUrl().contains("=11512222&"));       // 同名：有學分的優先
        assertTrue(s.client().fetch("資料庫", " ", TERMS).orElseThrow().sourceUrl().contains("=11512222&"));        // 沒有編碼一樣
        assertTrue(s.client().fetch("資料庫", "b9", TERMS).orElseThrow().sourceUrl().contains("=11513333&"));       // 編碼相符優先；名稱完全不像的不算（會計學）
    }

    @Test
    void looseNamesAreNotAcceptedAndEveryTermIsTried() {
        School s = new School(); s.search = items(course("程式設計與應用", "X", "1", 3), course("演算法", "Y", "2", 3));
        assertTrue(s.client().fetch("程式設計", null, TERMS).isEmpty());
        assertEquals(2, s.searches());
    }

    @Test
    void triesTheNextTermWhenThisOneHasNoUsableSyllabus() {
        for (String loc : new String[]{"https://x/noCourse.aspx"}) { School s = new School(); s.location = loc; assertTrue(s.client().fetch("程式設計", null, TERMS).isEmpty()); assertEquals(2, s.searches()); }
        for (String d : new String[]{"{\"success\":false}", "{}", "{\"success\":true}", "{\"success\":true,\"description\":{\"describe_ch\":\"<p> </p>\"}}"}) {
            School s = new School(); s.detail = d;
            assertTrue(s.client().fetch("程式設計", null, TERMS).isEmpty(), d); assertEquals(2, s.searches(), d);
        }
    }

    @ParameterizedTest(name = "HTTP {0}")
    @CsvSource({"401", "403", "429"})
    void stopsAtOnceWhenTheSiteRefuses(int status) {
        School s = new School(); s.status = status;
        assertTrue(s.client().fetch("程式設計", null, TERMS).isEmpty());
        assertEquals(1, s.searches());                                          // 不重試，也不換下一個學期
    }

    @Test
    void stopsWhenTheAnswerIsNotWhatIsExpected() {
        School html = new School(); html.search = "<html>維護中</html>";
        assertTrue(html.client().fetch("程式設計", null, TERMS).isEmpty()); assertEquals(1, html.searches());
        School entry = new School(); entry.entry = "<html></html>";
        assertTrue(entry.client().fetch("程式設計", null, TERMS).isEmpty()); assertEquals(0, entry.searches());
        School token = new School(); token.location = "https://x/login";
        assertTrue(token.client().fetch("程式設計", null, TERMS).isEmpty()); assertEquals(1, token.searches());
        School net = new School(); net.fail = new java.io.IOException("測試：斷線");
        assertTrue(net.client().fetch("程式設計", null, TERMS).isEmpty());
    }

    @Test
    void interruptionIsPassedOn() {
        School s = new School(); s.fail = new InterruptedException();
        assertEquals(Optional.empty(), s.client().fetch("程式設計", null, TERMS));
        assertTrue(Thread.interrupted());                                       // 中斷旗標要還回去（同時清掉，不影響下一個測試）
    }

    @Test
    void doesNothingWhenOffOrWhenTheNameIsTooShort() {
        School s = new School();
        SyllabusClient off = new SyllabusClient(false, 0, s::reply);
        assertFalse(off.enabled()); assertTrue(off.fetch("程式設計", null, TERMS).isEmpty());
        assertTrue(s.client().enabled());
        for (String n : new String[]{null, "", " 甲 "}) assertTrue(s.client().fetch(n, null, TERMS).isEmpty());
        assertTrue(s.seen.isEmpty());
        assertFalse(new SyllabusClient(false).enabled());
    }

    @Test
    void requestsAreSpacedOut() {
        School s = new School();
        long t0 = System.nanoTime();
        new SyllabusClient(true, 40, s::reply).fetch("程式設計", null, TERMS);
        assertEquals(5, s.seen.size());
        assertTrue((System.nanoTime() - t0) / 1_000_000 >= 4 * 40 - 5, "五個請求之間要有四段間隔");
    }

    @Test
    void excerptIsCappedAndCleanHandlesNothing() throws Exception {
        String longText = "字".repeat(3000);
        String e = SyllabusClient.excerpt(new ObjectMapper().readTree("{\"description\":{\"describe_ch\":\"" + longText + "\"}}"));
        assertEquals(SyllabusClient.EXCERPT, e.length()); assertTrue(e.endsWith("…"));
        assertEquals("", SyllabusClient.clean(null));
        assertEquals("a<b & \"c\"", SyllabusClient.clean("a&lt;b &amp; &quot;c&quot;&zwj;"));
    }
}
