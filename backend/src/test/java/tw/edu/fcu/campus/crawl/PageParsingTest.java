package tw.edu.fcu.campus.crawl;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import java.net.URI;
import java.time.LocalDate;
import java.util.List;
import java.util.stream.Collectors;

import static org.junit.jupiter.api.Assertions.*;

/** 外部網站來的內容格式不可信：寫壞的 HTML、少見的寫法、不完整的 RSS 與 robots.txt 都要有明確的結果（D108–D110） */
class PageParsingTest {
    private static final URI BASE = URI.create("https://a.example/news/list.html");
    private static String links(String html) { return HtmlTool.links(html, BASE).stream().map(l -> l.text() + "→" + l.url()).collect(Collectors.joining(" | ")); }

    // ---------- 標題 ----------
    @Test
    void titlePrefersTheHeadingAndSurvivesBrokenTags() {
        assertEquals("", HtmlTool.title(null)); assertEquals("", HtmlTool.title("沒有標籤"));
        assertEquals("比賽", HtmlTool.title("<title>網站</title><h1 class=x>比<b>賽</b></h1>"));
        assertEquals("網站", HtmlTool.title("<h1> &nbsp; </h1><TITLE>網站</TITLE>"));             // h1 是空的：改用 title
        assertEquals("網站", HtmlTool.title("<h10>不是 h1</h10><title>網站</title>"));
        assertEquals("", HtmlTool.title("<h1"));                                                  // 標籤沒有關
        assertEquals("比賽 後面的文字", HtmlTool.title("<h1>比賽<br>後面的文字"));                // 沒有結尾標籤：最多取 300 字
        assertEquals(160, HtmlTool.title("<h1>" + "長".repeat(500) + "</h1>").length());
    }

    // ---------- 內文 ----------
    @ParameterizedTest(name = "{0}")
    @CsvSource(delimiter = '；', value = {
            "兩段分兩行；<p>甲</p><p>乙</p>；甲/乙", "句子裡的粗體不補空白；<p>甲<strong>乙</strong>丙</p>；甲乙丙", "不認得的標籤當空白；甲<x-y>乙；甲 乙", "小於符號不是標籤；1 < 2 與 3<4；1 < 2 與 3<4",
            "註解拿掉；甲<!-- 註 -->乙；甲 乙", "註解沒關：後面不算；甲<!-- 註乙；甲", "腳本拿掉；甲<script>var a='<p>x</p>'</script>乙；甲/乙", "腳本沒關：後面不算；甲<script>乙；甲",
            "自己關的 iframe 沒有內容；甲<iframe src=x/>乙；甲 乙", "選單拿掉；甲<nav>選單</nav>乙；甲/乙", "選單沒關：當成一般標籤；甲<nav>選單；甲 選單", "兩個都沒關的選單；甲<nav>一<nav>二；甲 一 二",
            "head 拿掉；<head><title>網站</title></head><body>甲；甲", "head 沒關：到 body 為止；<head><title>網站</title><body>甲；甲", "標籤沒關：後面不算；甲<p 乙；甲", "DOCTYPE 與處理指令；<!DOCTYPE html><?php x?>甲；甲",
            "結尾標籤沒關；甲<script>x</script；甲", "最後一個字是小於；甲<；甲<"})
    void text(String name, String html, String expected) { assertEquals(expected, HtmlTool.text(html).replace("\n", "/")); }

    @Test
    void nothingGivesNothing() {
        assertEquals("", HtmlTool.text(null)); assertEquals("", HtmlTool.plain(null)); assertEquals("", HtmlTool.unescape(null)); assertEquals("", HtmlTool.mask(null)); assertEquals("", HtmlTool.collapse(null));
        assertTrue(HtmlTool.links(null, BASE).isEmpty());
    }

    // ---------- 連結 ----------
    @Test
    void onlyWebLinksWithTextAreKept() {
        assertEquals("甲→https://a.example/news/a.html | 乙→https://a.example/b | 丙→https://b.example/c", links("<a href='a.html'>甲</a><a href=/b>乙</a><a href=\"https://b.example/c#top\">丙</a>"));
        assertEquals("", links("<a href=''>甲</a><a href='#x'>甲</a><a href='JavaScript:x()'>甲</a><a href='mailto:x@a.example'>甲</a><a href='tel:0412345678'>甲</a><a href='data:text/html,x'>甲</a>"
                + "<a href='ftp://a.example/x'>甲</a><a name=x>甲</a><a href='http://['>甲</a><a href='https:///x'>甲</a><a href='x'></a><a href='y' title=''></a><abbr href='z'>甲</abbr>"));
        assertEquals("標題甲→https://a.example/x | 標題乙→https://a.example/y", links("<a href=/x title='標題甲'><img></a><a href=/y title=\"標題乙\"></a>"));
        assertEquals("第一次→https://a.example/x", links("<a href=/x>第一次</a><a href=/x#2>第二次</a>"));      // 同一頁只留第一次
        assertEquals("空白→https://a.example/a%20b", links("<a href='/a b'>空白</a>"));
    }

    @Test
    void unreasonableLinksAreSkippedNotFollowed() {
        assertEquals("乙→https://a.example/b", links("<a href=/a " + "x".repeat(2100) + ">甲</a><a href=/b>乙</a>"));                    // 屬性太長
        assertEquals("", links("<a href=/a>" + "字".repeat(2100) + "</a>"));                                                             // 太久沒關
        assertEquals("", links("<a href=/a")); assertEquals("", links("<a href=/a>甲"));
        assertEquals(2000, HtmlTool.links("<a href=/%d>甲</a>".repeat(1).formatted(0) + java.util.stream.IntStream.range(1, 2100).mapToObj(i -> "<a href=/" + i + ">甲</a>").collect(Collectors.joining()), BASE).size());
    }

    // ---------- 符號 ----------
    @ParameterizedTest(name = "{0} → {1}")
    @CsvSource({"a&amp;b,a&b", "&LT;,<", "&#20013;,中", "&#x4e2d;,中", "&#X4E2D;,中", "a&#7;b,a b", "&#x1F600;,😀", "a&#x110000;b,a b", "&unknown;,&unknown;", "&;,&;", "a&b,a&b", "$1&amp;\\,$1&\\"})
    void entities(String in, String out) { assertEquals(out, HtmlTool.unescape(in)); }

    // ---------- 信箱 ----------
    @ParameterizedTest(name = "{0}")
    @CsvSource({"寄 a.b_c%d+e-f@x.example.org 報名,寄 [Email] 報名", "a @ x.example,[Email]", "a＠x.example,[Email]", "a  @  x.example,[Email]", "a   @x.example,a   @x.example", "@x.example,@x.example",
            "a@b,a@b", "a@b.,a@b.", "a@.b,a@.b", "a@b.c@d.e,[Email]@d.e", "a@b.c。x@y.z,[Email]。[Email]", "價格@100,價格@100", "a@,a@", "甲　a　@　x.example,甲　[Email]"})
    void emails(String in, String out) { assertEquals(out, HtmlTool.maskEmails(in)); }

    @Test
    void emailLengthLimits() {
        assertEquals("[Email]", HtmlTool.maskEmails("a".repeat(64) + "@x.example"));
        assertEquals("a[Email]", HtmlTool.maskEmails("a".repeat(65) + "@x.example"));            // 帳號最多 64 個字
        assertEquals("[Email].j.k", HtmlTool.maskEmails("x@a.b.c.d.e.f.g.h.i.j.k"));             // 網域最多看 8 個點
    }

    // ---------- RSS／Atom ----------
    private static String rss(String items) { return "<rss><channel>" + items + "</channel></rss>"; }

    @Test
    void itemsWithoutTitleOrLinkAreSkipped() {
        var l = FeedParser.parse(rss("<item><title>甲</title></item><item><link>https://a.example/1</link></item><item><title> </title><link>x</link></item><item><title>乙</title><link> </link></item>"
                + "<item><title>&lt;b&gt; &lt;/b&gt;</title><link>https://a.example/2</link></item><item><title>丙</title><link> https://a.example/3 </link></item>"));
        assertEquals(List.of(new FeedParser.Item("丙", "https://a.example/3", null)), l);
    }

    @Test
    void emptyFeedsAreFineOtherDocumentsAreNot() {
        assertTrue(FeedParser.parse(rss("")).isEmpty()); assertTrue(FeedParser.parse("<feed/>").isEmpty());
        for (String x : new String[]{null, "", "<html/>", "<a><b></a>", "文字"}) assertEquals("FEED_FORMAT", assertThrows(SafeFetcher.FetchException.class, () -> FeedParser.parse(x)).code);
    }

    @Test
    void atomPrefersTheAlternateLinkAndFallsBackToUpdated() {
        var l = FeedParser.parse("<feed><entry>文字<title>甲</title><link rel='self' href='s'/><link rel='alternate' href='https://a.example/1'/><link rel='edit' href='e'/><updated>2026-12-01T23:30:00Z</updated></entry>"
                + "<entry><title>乙</title><link href='https://a.example/2'/><published>2026-12-05</published><updated>2026-12-09</updated></entry><entry><title>丙</title></entry></feed>");
        assertEquals(List.of(new FeedParser.Item("甲", "https://a.example/1", LocalDate.of(2026, 12, 2)), new FeedParser.Item("乙", "https://a.example/2", LocalDate.of(2026, 12, 5))), l);      // 日期用臺灣時間
    }

    @ParameterizedTest(name = "{0} → {1}")
    @CsvSource(nullValues = "null", value = {"null,null", "'',null", "'Tue, 01 Dec 2026 20:00:00 GMT',2026-12-02", "2026-12-01T10:00:00+08:00,2026-12-01", "2026-12-01,2026-12-01", "2026-12-01 10:00,2026-12-01", "2026-12,null", "昨天,null", "2026-13-01,null"})
    void feedDates(String in, LocalDate out) { assertEquals(out, FeedParser.date(in)); }

    // ---------- robots.txt ----------
    private static boolean allowed(String rules, String path) { return Robots.parse("User-agent: *\n" + rules, "CampusMatchBot").allowed(path); }

    @ParameterizedTest(name = "{0} 對 {1} → {2}")
    @CsvSource(nullValues = "null", value = {"Disallow: /a,/a,false", "Disallow: /a,/b,true", "Disallow: /a$,/a,false", "Disallow: /a$,/ab,true", "Disallow: /a*b$,/a1b,false", "Disallow: /a*b$,/a1bc,true", "Disallow: /ab*b$,/ab,true",
            "Disallow: /a*b*c,/a1b2c3,false", "Disallow: /a*b*c,/a1c2b3,true", "Disallow: /x*y,/z,true", "Disallow: /,null,false", "Disallow: /,'',false", "Disallow: /%41,/A,false", "Disallow: /%zz,/%zz,false", "Disallow: /%4,/%4,false",
            "Disallow: /%c3%A9,/é,false", "Disallow: /%2D%2e%5F%7e,/-._~,false", "Disallow: /%30%39%5a%7A,/09Zz,false", "Disallow: /%2F,//,true", "Noindex: /a,/a,true", "Disallow /a,/a,true", ": /a,/a,true"})
    void robotsMatching(String rule, String path, boolean expected) { assertEquals(expected, allowed(rule, path)); }

    @Test
    void longestRuleWinsWhateverTheOrder() {
        for (String r : new String[]{"Disallow: /a\nAllow: /a/b", "Allow: /a/b\nDisallow: /a"}) { assertTrue(allowed(r, "/a/b/c")); assertFalse(allowed(r, "/a/c")); }
        for (String r : new String[]{"Disallow: /a\nAllow: /a", "Allow: /a\nDisallow: /a"}) assertTrue(allowed(r, "/a"));       // 一樣長：Allow 優先
        assertFalse(allowed("Allow: /%E7%AB%B6\nDisallow: /競賽", "/競賽/1"));                                                   // 長度用位元組算，寫法不影響
    }

    @ParameterizedTest(name = "Crawl-delay {0} → {1}")
    @CsvSource(nullValues = "null", value = {"0,0", "1.2,2", "86399,86399", "86400,null", "-1,null", "很久,null", "NaN,null"})
    void crawlDelays(String in, Integer out) { assertEquals(out, Robots.parse("User-agent: *\nCrawl-delay: " + in, "CampusMatchBot").crawlDelaySeconds()); }

    @Test
    void groupsAreReadByProductName() {
        String txt = "User-agent: Other\nUser-agent: campusmatchbot/9 (x)\nDisallow: /a\nUser-agent: x_y-1\nDisallow: /b\n\nUser-agent: 機器人\nDisallow: /c\n\nUser-agent: *\nDisallow: /d";
        Robots r = Robots.parse(txt, "CampusMatchBot");
        assertFalse(r.allowed("/a")); assertTrue(r.allowed("/b")); assertTrue(r.allowed("/c")); assertTrue(r.allowed("/d"));     // 有點名我們的那一組，就只看那一組
        assertFalse(Robots.parse(txt, "x_y-1").allowed("/b")); assertTrue(Robots.parse(txt, "x_y-1").allowed("/a"));
    }

    @Test
    void absurdlyLargeRuleFilesMeanStop() {
        assertFalse(allowed("Disallow: /x\n".repeat(20_000), "/ok"));                                                             // 規則多到不合理：不冒險
        assertTrue(allowed("Disallow: /" + "x".repeat(5000), "/" + "x".repeat(5000)));                                            // 單條長得不合理：略過那一條
    }
}
