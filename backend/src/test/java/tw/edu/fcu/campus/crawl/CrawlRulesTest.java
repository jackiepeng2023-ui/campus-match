package tw.edu.fcu.campus.crawl;

import org.junit.jupiter.api.Test;

import java.net.InetAddress;
import java.net.URI;
import java.time.LocalDate;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;

/** 比賽抓取的規矩（D108 至 D111）：robots.txt、內部位址、網址格式、RSS 與網頁的解析、來源啟用的條件 */
class CrawlRulesTest {
    private static SafeFetcher fetcher(String allowHosts) { return new SafeFetcher("admin@campus.test", "CampusMatchBot/3.1 (student project)", allowHosts, 1_048_576, 15, 0, 0); }

    // ---------- robots.txt ----------
    @Test
    void robotsLongestRuleWinsAndAllowBreaksTies() {
        Robots r = Robots.parse("User-agent: *\nDisallow: /private/\nAllow: /private/open/\nDisallow: /tmp\nAllow: /tmp\n", "CampusMatchBot");
        assertTrue(r.allowed("/"));
        assertTrue(r.allowed("/news/1"));
        assertFalse(r.allowed("/private/a"));
        assertTrue(r.allowed("/private/open/a"));                              // 比較長的 Allow 蓋過 Disallow
        assertTrue(r.allowed("/tmp/x"));                                       // 一樣長：Allow 優先
    }

    @Test
    void robotsGroupNamingUsReplacesTheStarGroup() {
        String txt = "User-agent: *\nDisallow: /\n\nUser-agent: CampusMatchBot\nDisallow: /admin\nCrawl-delay: 7\n";
        Robots mine = Robots.parse(txt, "CampusMatchBot"), other = Robots.parse(txt, "SomeOtherBot");
        assertTrue(mine.allowed("/events"));
        assertFalse(mine.allowed("/admin/x"));
        assertEquals(7, mine.crawlDelaySeconds());
        assertFalse(other.allowed("/events"));
        assertNull(other.crawlDelaySeconds());
    }

    @Test
    void robotsWildcardsCommentsAndEmptyDisallow() {
        Robots r = Robots.parse("# 註解\nUser-agent: *   # 全部\nDisallow: /*.pdf$\nDisallow: /search?*q=\nDisallow:\n", "CampusMatchBot");
        assertFalse(r.allowed("/files/a.pdf"));
        assertTrue(r.allowed("/files/a.pdf?download=1"));                      // $ 表示結尾要剛好是 .pdf
        assertFalse(r.allowed("/search?page=2&q=abc"));
        assertTrue(r.allowed("/events-list/?id=ABC"));
        assertTrue(Robots.parse("", "CampusMatchBot").allowed("/anything"));
        assertTrue(Robots.allowAll().allowed("/x"));
        assertFalse(Robots.denyAll().allowed("/"));
    }

    @Test
    void robotsGroupsForOtherCrawlersDoNotApplyAndEncodingIsNormalised() {
        String txt = "User-agent: bot\nDisallow: /\n\nUser-agent: Googlebot\nDisallow: /\n\nUser-agent: *\nDisallow: /競賽/內部\nDisallow: /a%2fb\nDisallow: /%7Euser/\nCrawl-delay: 2.5\n";
        Robots r = Robots.parse(txt, "CampusMatchBot");
        assertTrue(r.allowed("/news"));                                        // 「bot」不是我們的名稱：用 * 那一組
        assertFalse(r.allowed("/%E7%AB%B6%E8%B3%BD/%E5%85%A7%E9%83%A8/1"));    // 規則寫中文、網址是 %XX：算同一個
        assertTrue(r.allowed("/%E7%AB%B6%E8%B3%BD/"));
        assertFalse(r.allowed("/a%2Fb/x"));                                    // 十六進位大小寫不同：算同一個
        assertTrue(r.allowed("/a/b/x"));                                       // 編碼過的斜線不等於斜線
        assertFalse(r.allowed("/~user/home"));                                 // %7E 就是 ~
        assertEquals(3, r.crawlDelaySeconds());
        assertTrue(Robots.parse("User-agent: CampusMatchBot/3.1\nAllow: /\n\nUser-agent: *\nDisallow: /\n", "CampusMatchBot").allowed("/x"));     // 名稱後面帶版本也認得
        // 同一條規則一邊寫中文、一邊寫 %XX：一樣具體，Allow 優先；比它長的規則照樣贏
        Robots same = Robots.parse("User-agent: *\nDisallow: /%E7%AB%B6%E8%B3%BD\nAllow: /競賽\nDisallow: /競賽/內部\n", "CampusMatchBot");
        assertTrue(same.allowed("/%E7%AB%B6%E8%B3%BD/2027"));
        assertFalse(same.allowed("/%E7%AB%B6%E8%B3%BD/%E5%85%A7%E9%83%A8"));
    }

    @Test
    void hostileRobotsFilesAreHandledQuicklyAndConservatively() {
        StringBuilder many = new StringBuilder("User-agent: *\n");
        for (int i = 0; i < 2500; i++) many.append("Allow: /p").append(i).append("\n");
        assertFalse(Robots.parse(many.toString(), "CampusMatchBot").allowed("/p1"));     // 規則多到不合理：當成全部不准
        String stars = "User-agent: *\nDisallow: /" + "*a".repeat(400) + "*b$\n";
        String target = "/" + "a".repeat(1900);
        long t0 = System.nanoTime();
        assertTrue(Robots.parse(stars, "CampusMatchBot").allowed(target));               // 很多 * 的規則不會讓比對卡住
        assertFalse(Robots.parse(stars, "CampusMatchBot").allowed(target + "b"));
        assertTrue((System.nanoTime() - t0) / 1_000_000 < 2000, "比對花太久");
    }

    // ---------- RSS／Atom ----------
    @Test
    void rssWithBomCdataAndRfc822DateIsParsed() {
        String xml = "﻿<?xml version=\"1.0\" encoding=\"utf-8\"?><rss version=\"2.0\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:d1p1=\"xsi\"><channel><title>即時新聞</title>"
                + "<item><title><![CDATA[全國大專校院創意競賽 開始徵件]]></title><link>https://www.example.org/News_Content.aspx?n=1&amp;s=AB</link>"
                + "<description><![CDATA[<p>內文&nbsp;不會被讀取</p>]]></description><pubDate>Tue, 08 Dec 2026 17:30:00 GMT</pubDate><category.theme /></item>"
                + "<item><title>沒有連結的不收</title></item></channel></rss>";
        List<FeedParser.Item> items = FeedParser.parse(xml);
        assertEquals(1, items.size());
        assertEquals("全國大專校院創意競賽 開始徵件", items.get(0).title());
        assertEquals("https://www.example.org/News_Content.aspx?n=1&s=AB", items.get(0).link());
        assertEquals(LocalDate.of(2026, 12, 9), items.get(0).date());          // 格林威治 17:30 是台北隔天凌晨
    }

    @Test
    void atomEntriesAreParsed() {
        String xml = "<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>公告</title><entry><title>黑客松報名</title><link rel=\"alternate\" href=\"https://a.example.org/p/1\"/>"
                + "<updated>2026-12-01T09:00:00+08:00</updated></entry></feed>";
        List<FeedParser.Item> items = FeedParser.parse(xml);
        assertEquals(1, items.size());
        assertEquals("https://a.example.org/p/1", items.get(0).link());
        assertEquals(LocalDate.of(2026, 12, 1), items.get(0).date());
    }

    @Test
    void feedWithDoctypeOrThatIsNotAFeedIsRejected() {
        String xxe = "<?xml version=\"1.0\"?><!DOCTYPE rss [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><rss><channel><item><title>&x;</title><link>https://a.example.org/</link></item></channel></rss>";
        assertEquals("FEED_FORMAT", assertThrows(SafeFetcher.FetchException.class, () -> FeedParser.parse(xxe)).code);
        assertEquals("FEED_FORMAT", assertThrows(SafeFetcher.FetchException.class, () -> FeedParser.parse("<html><body>不是 RSS</body></html>")).code);
        assertEquals("FEED_FORMAT", assertThrows(SafeFetcher.FetchException.class, () -> FeedParser.parse("這不是 XML")).code);
        assertEquals(0, FeedParser.parse("<rss><channel><title>空的</title></channel></rss>").size());
    }

    // ---------- 網頁 ----------
    @Test
    void linksAreResolvedFilteredAndContactsMasked() {
        String html = "<nav><a href='/about'>關於</a></nav><ul>"
                + "<li><a class=\"t\" href=\"?id=ABC123\">【2027 創新競賽】報名開跑　洽 someone@unit.example.org</a></li>"
                + "<li><a href=\"https://other.example.org/x#top\"><span>外站 <b>比賽</b></span></a></li>"
                + "<li><a href=\"javascript:void(0)\">不是連結</a><a href=\"mailto:a@b.example.org\">寄信</a><a href=\"#sec\">錨點</a><a href=\"/img.png\"><img src=x></a></li>"
                + "<li><a href=\"?id=ABC123\">重複的網址只留第一次</a></li></ul><script>var a = '<a href=\"/evil\">假的</a>';</script>";
        List<HtmlTool.Link> links = HtmlTool.links(html, URI.create("https://unit.example.org/events-list/?category=x"));
        assertEquals(List.of("https://unit.example.org/about", "https://unit.example.org/events-list/?id=ABC123", "https://other.example.org/x"), links.stream().map(HtmlTool.Link::url).toList());
        assertEquals("【2027 創新競賽】報名開跑 洽 [Email]", links.get(1).text());
        assertEquals("外站 比賽", links.get(2).text());
    }

    @Test
    void pageTextDropsScriptsAndMasksEmailAndPhone() {
        String html = "<html><head><title>某某競賽｜主辦單位</title><style>p{color:red}</style></head><body><h1>某某&amp;創意競賽</h1><script>alert('x')</script>"
                + "<p>報名至 2027-01-15，每隊 2&ndash;4 人。</p><div>聯絡人：王小姐 (04)2451-7250 分機 1234，手機 0912-345-678，信箱 abc@unit.example.org</div><!-- 註解 --></body></html>";
        assertEquals("某某&創意競賽", HtmlTool.title(html));
        String text = HtmlTool.text(html);
        assertTrue(text.contains("報名至 2027-01-15，每隊 2–4 人。"), text);
        assertFalse(text.contains("alert") || text.contains("color:red") || text.contains("註解") || text.contains("主辦單位"), text);      // head 裡的標題不算內文
        assertFalse(text.contains("2451") || text.contains("0912") || text.contains("abc@") || text.contains("1234"), text);
        assertTrue(text.contains("[電話]") && text.contains("[Email]"), text);
        assertTrue(text.contains("聯絡人：[姓名]") && !text.contains("王小姐"), text);
        assertEquals("只有 title 的頁面", HtmlTool.title("<title> 只有 title 的頁面 </title><p>x</p>"));
        assertEquals(160, HtmlTool.title("<h1>" + "很長的標題".repeat(40) + " a@b.example.org</h1>").length());        // 遮過之後再截，長度不會超過欄位寬度
        assertEquals("", HtmlTool.title("<p>沒有標題</p>"));
    }

    @Test
    void contactNamesInTheCommonFormAreMasked() {
        assertEquals("承辦人 [姓名]，請於上班時間來電", HtmlTool.mask("承辦人 林大明老師，請於上班時間來電"));
        assertEquals("聯絡人:[姓名]（課外組）", HtmlTool.mask("聯絡人:陳小華（課外組）"));
        assertEquals("聯絡人：[姓名]", HtmlTool.mask("聯絡人：王大明同學"));
        assertEquals("聯絡窗口：學務處課外活動組", HtmlTool.mask("聯絡窗口：學務處課外活動組"));          // 單位名稱不是姓名：留著
        assertEquals("承辦人員請洽系辦", HtmlTool.mask("承辦人員請洽系辦"));
        assertEquals("[電話] 是國際寫法", HtmlTool.mask("+886-4-2451-7250 是國際寫法"));
        assertEquals("信箱 [Email]，或 [Email]；[Email]。", HtmlTool.mask("信箱 abc @ unit.example.org，或 a.b+c@x-y.example.org；z_1＠unit.example.org。"));
        assertEquals("[Email],[Email]", HtmlTool.mask("first@unit.example.org,second@unit.example.org"));
        assertEquals("在 @ 現場、a@b、@unit.example.org 都不是信箱", HtmlTool.mask("在 @ 現場、a@b、@unit.example.org 都不是信箱"));
        assertEquals("報名日期 2026-12-01 至 2027-01-15，獎金 100000 元，共 3000 字", HtmlTool.mask("報名日期 2026-12-01 至 2027-01-15，獎金 100000 元，共 3000 字"));   // 日期與金額不能被當成電話
        assertEquals("全國 創意 競賽 & 徵件", HtmlTool.plain("全國 <b>創意</b> 競賽 &amp; 徵件"));
        assertEquals("3 < 5 的比賽", HtmlTool.plain("3 < 5 的比賽"));
    }

    @Test
    void brokenOrHostilePagesDoNotHangAndOnlyShortenTheResult() {
        String body = "<p>正常的內文</p>";
        // 沒有關的標籤、註解、腳本
        assertEquals("正常的內文", HtmlTool.text(body + "<div class=\"x"));
        assertEquals("正常的內文", HtmlTool.text(body + "<!-- 沒有關的註解 <p>不算</p>"));
        assertEquals("正常的內文", HtmlTool.text(body + "<script>var x = '<p>不算</p>'"));
        assertEquals("正常的內文\n選單沒有關，內容照算", HtmlTool.text(body + "<nav><p>選單沒有關，內容照算</p>"));
        assertEquals("沒有結尾的 head 之後\n還是讀得到內文", HtmlTool.text("<head><title>標題</title><body><p>沒有結尾的 head 之後</p><p>還是讀得到內文</p>"));
        assertEquals("前 後", HtmlTool.text("前<iframe src=\"x\"/>後<select><option>選項不算</option></select>"));
        // 一百萬個字的刁難輸入：幾秒內要做完
        long t0 = System.nanoTime();
        HtmlTool.text("<script>".repeat(100_000));
        HtmlTool.text("<nav>".repeat(100_000) + "<a href=x>".repeat(50_000));
        HtmlTool.text("<".repeat(500_000) + "a".repeat(500_000));
        HtmlTool.text("a".repeat(1_000_000) + "@");
        HtmlTool.text(("a@" + "b".repeat(60) + " ").repeat(15_000));
        HtmlTool.title("<h1>".repeat(200_000));
        assertEquals(0, HtmlTool.links("<a href=\"/x\">".repeat(100_000), URI.create("https://unit.example.org/")).size());     // 沒有關的連結不收
        assertEquals(2000, HtmlTool.links(linkList(5000), URI.create("https://unit.example.org/")).size());                  // 一頁最多收 2000 個連結
        assertTrue((System.nanoTime() - t0) / 1_000_000 < 8000, "處理花太久");
    }

    private static String linkList(int n) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < n; i++) sb.append("<a href=\"/p/").append(i).append("\">第 ").append(i).append(" 則</a>");
        return sb.toString();
    }

    // ---------- 位址與網址 ----------
    @Test
    void internalAddressesAreRecognised() throws Exception {
        for (String ip : new String[]{"127.0.0.1", "10.1.2.3", "172.16.0.9", "192.168.1.1", "169.254.169.254", "100.64.0.1", "0.0.0.0", "224.0.0.1", "240.0.0.1", "255.255.255.255", "198.18.0.5",
                "::1", "fe80::1", "fc00::1", "fd12:3456::1", "::ffff:10.0.0.1", "::ffff:127.0.0.1", "64:ff9b::a00:1", "2001:db8::1"})
            assertTrue(SafeFetcher.internal(InetAddress.getByName(ip)), ip);
        for (String ip : new String[]{"8.8.8.8", "140.134.4.1", "1.1.1.1", "2606:4700:4700::1111", "100.63.255.255", "172.32.0.1", "64:ff9b::808:808"})
            assertFalse(SafeFetcher.internal(InetAddress.getByName(ip)), ip);
    }

    @Test
    void urlsMustBeHttpOnStandardPortsWithoutCredentials() {
        SafeFetcher f = fetcher("");
        assertEquals("https://contest.example.org/a?x=1", f.parse("  https://contest.example.org/a?x=1#top ").toString());
        assertEquals("https://unit.example.org/list?category=%E7%AB%B6%E8%B3%BD", f.parse("https://unit.example.org/list?category=競賽").toString());
        for (String bad : new String[]{null, "", "contest.example.org", "ftp://example.org/a", "file:///etc/passwd", "javascript:alert(1)", "https://user:pw@example.org/",
                "http://example.org:8080/", "https://example.org:22/", "http:///nohost", "gopher://example.org/"})
            assertEquals("BAD_URL", assertThrows(SafeFetcher.FetchException.class, () -> f.parse(bad), String.valueOf(bad)).code, String.valueOf(bad));
        assertEquals("http://localhost:8090/list", fetcher("localhost:8090").parse("http://localhost:8090/list").toString());      // 測試用的例外名單
    }

    @Test
    void requestsNeedAContactAndNeverReachInternalHosts() {
        SafeFetcher noContact = new SafeFetcher("", "CampusMatchBot/3.1", "", 1_048_576, 15, 0, 0);
        assertFalse(noContact.hasContact());
        assertEquals("NO_CONTACT", assertThrows(SafeFetcher.FetchException.class, () -> noContact.get("https://contest.example.org/")).code);
        SafeFetcher f = fetcher("");
        assertEquals("CampusMatchBot/3.1 (student project) (+admin@campus.test)", f.userAgentHeader());
        for (String url : new String[]{"http://127.0.0.1/", "http://localhost/admin", "http://169.254.169.254/latest/meta-data/", "http://[::1]/", "http://10.0.0.5/", "http://192.168.0.1/router"})
            assertEquals("INTERNAL_ADDRESS", assertThrows(SafeFetcher.FetchException.class, () -> f.get(url), url).code, url);
    }

    // ---------- 來源啟用的條件 ----------
    @Test
    void sourcesNeedAnAuthorisationBasisAndAggregatorsNeedConfirmedConsent() {
        assertNotNull(CrawlService.enableBlock("GOV", null, null, false));
        assertNotNull(CrawlService.enableBlock("GOV", "OPEN_LICENSE", "  ", false));
        assertNull(CrawlService.enableBlock("GOV", "OPEN_LICENSE", "官網的開放宣告", false));
        assertNull(CrawlService.enableBlock("PRIVATE", "TERMS_OK", "條款與 robots.txt 都沒有禁止", false));
        assertNotNull(CrawlService.enableBlock("SCHOOL", "CONSENT", "12/15 取得學校同意", false));          // 還沒按「確認已取得平台同意」
        assertNull(CrawlService.enableBlock("SCHOOL", "CONSENT", "12/15 取得學校同意", true));
        assertTrue(CrawlService.enableBlock("AGGREGATOR", "TERMS_OK", "條款沒有禁止", false).contains("貼網址"));   // 彙整平台只接受對方同意
        assertNotNull(CrawlService.enableBlock("AGGREGATOR", "CONSENT", "已取得同意", false));
        assertNull(CrawlService.enableBlock("AGGREGATOR", "CONSENT", "已取得同意", true));
        assertEquals("https://a.example.org/x", CrawlService.urlKey(" https://A.example.org/X/#top "));
        // 資料來源標示裡的 {年份}：用那一則公告的年份；不知道公告日就用今年
        assertEquals("教育部 2026 即時新聞", CrawlService.attribution("教育部 {年份} 即時新聞", LocalDate.of(2026, 12, 8), LocalDate.of(2027, 1, 2)));
        assertEquals("教育部 2027 即時新聞", CrawlService.attribution("教育部 {年份} 即時新聞", null, LocalDate.of(2027, 1, 2)));
        assertEquals("沒有年份的標示", CrawlService.attribution("沒有年份的標示", null, LocalDate.of(2027, 1, 2)));
        assertNull(CrawlService.attribution(null, null, LocalDate.of(2027, 1, 2)));
    }
}
