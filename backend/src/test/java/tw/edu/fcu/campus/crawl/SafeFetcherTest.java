package tw.edu.fcu.campus.crawl;

import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;

import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.Executors;

import static org.junit.jupiter.api.Assertions.*;

/** 對外連線的唯一出口（D108）：內部位址的每一段界線、網址的規則，以及接一個本機的假網站看轉址、拒絕、robots.txt、大小與時間上限 */
class SafeFetcherTest {
    // ---------- 內部位址：每一段取界線內外的值 ----------
    private static boolean internal(String ip) throws Exception { return SafeFetcher.internal(InetAddress.getByName(ip)); }

    @ParameterizedTest
    @ValueSource(strings = {"0.0.0.0", "0.255.255.255", "10.0.0.1", "10.255.255.255", "100.64.0.0", "100.127.255.255", "127.0.0.1", "127.255.255.254", "169.254.169.254", "172.16.0.1", "172.31.255.255",
            "192.0.0.1", "192.0.2.9", "192.168.0.1", "198.18.0.1", "198.19.255.255", "198.51.100.7", "203.0.113.7", "224.0.0.1", "239.255.255.255", "240.0.0.1", "255.255.255.255",
            "::", "::1", "fe80::1", "fec0::1", "ff02::1", "fc00::1", "fdff::1", "2001:db8::1", "2001:db8:ffff::1", "64:ff9b::7f00:1", "64:ff9b::a9fe:a9fe", "::7f00:1", "::a00:1"})
    void internalAddresses(String ip) throws Exception { assertTrue(internal(ip), ip); }

    @ParameterizedTest
    @ValueSource(strings = {"1.0.0.0", "9.255.255.255", "11.0.0.0", "100.63.255.255", "100.128.0.0", "126.255.255.255", "128.0.0.0", "169.253.255.255", "169.255.0.0", "172.15.255.255", "172.32.0.0",
            "192.0.1.1", "192.0.3.1", "192.1.0.1", "192.1.2.1", "192.167.255.255", "192.169.0.0", "198.17.255.255", "198.20.0.0", "198.51.99.1", "198.51.101.1", "198.52.100.1", "203.0.112.1", "203.0.114.1",
            "203.1.113.1", "223.255.255.255", "2001:db7::1", "2001:db9::1", "2001:cb8::1", "2002:db8::1", "2100:db8::1", "64:ff9b::808:808", "64:ff9a::7f00:1", "64:fe9b::7f00:1", "65:ff9b::7f00:1", "164:ff9b::7f00:1",
            "::808:808", "::1:7f00:1", "::ff00:7f00:1", "::ff:7f00:1", "2606:4700::1111"})
    void publicAddresses(String ip) throws Exception { assertFalse(internal(ip), ip); }

    @Test
    void anIpv4AddressWrittenAsIpv6IsStillChecked() throws Exception {
        byte[] b = new byte[16]; b[10] = b[11] = (byte) 0xFF; b[12] = 10; b[15] = 1;      // ::ffff:10.0.0.1：getByName 會先還原成 IPv4，這裡直接給位元組
        assertTrue(SafeFetcher.internal(java.net.Inet6Address.getByAddress(null, b, -1)));
        b[12] = 8; b[13] = 8;
        assertFalse(SafeFetcher.internal(java.net.Inet6Address.getByAddress(null, b, -1)));
    }

    // ---------- 網址 ----------
    private static SafeFetcher fetcher(String allow) { return new SafeFetcher("admin@campus.test", "CampusMatchBot/3.1 (student project)", allow, 0, 0, 0, 0); }
    private static String code(org.junit.jupiter.api.function.Executable e) { return assertThrows(SafeFetcher.FetchException.class, e).code; }

    @ParameterizedTest
    @ValueSource(strings = {"", "   ", "ftp://a.example/x", "//a.example/x", "a.example", "http:///x", "http://user:pw@a.example/", "http://a.example:8080/", "http://[bad/", "https://a.example:81/x", "javascript:alert(1)"})
    void badAddresses(String url) { assertEquals("BAD_URL", code(() -> fetcher("").parse(url))); }

    @Test
    void addressesOnTheLengthLimit() {
        String base = "https://a.example/";
        assertEquals(2000, fetcher("").parse(base + "a".repeat(2000 - base.length())).toString().length());
        assertEquals("BAD_URL", code(() -> fetcher("").parse(base + "a".repeat(2001 - base.length()))));
        assertEquals("BAD_URL", code(() -> fetcher("").parse(null)));
    }

    @Test
    void addressesAreNormalised() {
        SafeFetcher f = fetcher(" LOCALHOST:8090 ,, ");
        assertEquals("https://a.example/%E7%AB%B6%E8%B3%BD%20x?q=1", f.parse(" https://a.example/競賽 x?q=1#top ").toString());
        assertEquals("http://a.example:80/", f.parse("http://a.example:80/").toString());
        assertEquals("https://a.example:443/", f.parse("HTTPS://a.example:443/").toString().replace("HTTPS", "https"));
        assertEquals(8090, f.parse("http://localhost:8090/x").getPort());                     // 測試環境允許的主機
        assertEquals("BAD_URL", code(() -> f.parse("http://localhost:8091/x")));
        assertEquals("%7F%20a", SafeFetcher.ascii("\u007f a"));
    }

    @Test
    void contactAndNameGoIntoTheUserAgent() {
        assertEquals("CampusMatchBot/3.1 (student project) (+admin@campus.test)", fetcher("").userAgentHeader());
        SafeFetcher none = new SafeFetcher(null, "　", null, 0, 0, 0, 0);
        assertFalse(none.hasContact()); assertEquals("CampusMatchBot/3.1", none.userAgentHeader());
        assertEquals("NO_CONTACT", code(() -> none.get("https://a.example/")));
    }

    @Test
    void namesThatPointInsideAreRefusedBeforeConnecting() {
        assertEquals("INTERNAL_ADDRESS", code(() -> fetcher("").get("http://127.0.0.1/")));
        assertEquals("INTERNAL_ADDRESS", code(() -> fetcher("").get("http://169.254.169.254/latest/meta-data/")));
        assertEquals("INTERNAL_ADDRESS", code(() -> fetcher("").get("https://[::1]/")));
        assertEquals("DNS", code(() -> fetcher("").get("https://no-such-host.invalid/")));
    }

    // ---------- 本機的假網站 ----------
    private record Page(int status, String type, String location, byte[] body, long delayMs) {}
    private static final Map<String, Page> SITE = new ConcurrentHashMap<>();
    private static final List<String> SEEN = new CopyOnWriteArrayList<>();
    private static HttpServer server, other;
    private static String base, elsewhere;

    private static HttpServer serve() throws Exception {
        HttpServer s = HttpServer.create(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0), 0);
        s.setExecutor(Executors.newCachedThreadPool(r -> { Thread t = new Thread(r); t.setDaemon(true); return t; }));
        s.createContext("/", x -> {
            String key = x.getRequestURI().toString(); SEEN.add(x.getLocalAddress().getPort() + key);
            Page p = SITE.getOrDefault(key, new Page(404, "text/plain", null, new byte[0], 0));
            try { Thread.sleep(p.delayMs); } catch (InterruptedException e) { Thread.currentThread().interrupt(); }
            if (p.type != null) x.getResponseHeaders().set("Content-Type", p.type);
            if (p.location != null) x.getResponseHeaders().set("Location", p.location);
            x.sendResponseHeaders(p.status, p.body.length == 0 ? -1 : p.body.length);
            if (p.body.length > 0) try (var o = x.getResponseBody()) { o.write(p.body); } catch (java.io.IOException ignored) { /* 對方提早斷線：測大小上限時會發生 */ }
            x.close();
        });
        s.start(); return s;
    }
    @BeforeAll static void up() throws Exception { server = serve(); other = serve(); base = "http://localhost:" + server.getAddress().getPort(); elsewhere = "http://127.0.0.1:" + other.getAddress().getPort(); }
    @AfterAll static void down() { server.stop(0); other.stop(0); }
    @BeforeEach void clear() { SITE.clear(); SEEN.clear(); }

    private static void page(String path, int status, String type, String location, String body) { SITE.put(path, new Page(status, type, location, body.getBytes(StandardCharsets.UTF_8), 0)); }
    private static void html(String path, String body) { page(path, 200, "text/html; charset=utf-8", null, body); }
    private static void redirect(String path, int status, String to) { page(path, status, null, to, ""); }
    private static SafeFetcher local() { return new SafeFetcher("admin@campus.test", "CampusMatchBot/3.1", "localhost:" + server.getAddress().getPort() + ",127.0.0.1:" + other.getAddress().getPort(), 16 * 1024, 3, 0, 0); }

    @Test
    void readsAPageAndAsksForRobotsOnlyOnce() {
        html("/", "首頁"); html("/a?x=1", "A 頁"); SafeFetcher f = local();
        assertEquals("首頁", f.get(base).body());
        SafeFetcher.Page p = f.get(base + "/a?x=1#part");
        assertEquals("A 頁", p.body()); assertEquals("text/html", p.contentType()); assertEquals(base + "/a?x=1", p.url());
        assertEquals(1, SEEN.stream().filter(x -> x.endsWith("/robots.txt")).count());
        f.forgetRobots(); f.get(base);
        assertEquals(2, SEEN.stream().filter(x -> x.endsWith("/robots.txt")).count());
    }

    @Test
    void robotsRulesApplyToTheQueryToo() {
        page("/robots.txt", 200, "text/plain", null, "User-agent: CampusMatchBot\nDisallow: /private\nDisallow: /*?print="); html("/ok", "可以"); html("/ok?print=1", "不行"); html("/private/1", "不行");
        SafeFetcher f = local();
        assertEquals("可以", f.get(base + "/ok").body());
        assertEquals("ROBOTS", code(() -> f.get(base + "/private/1"))); assertEquals("ROBOTS", code(() -> f.get(base + "/ok?print=1")));
        assertTrue(SEEN.stream().noneMatch(x -> x.contains("private") || x.contains("print")), "被排除的頁面一次都不能讀");
    }

    @ParameterizedTest(name = "robots.txt 回 {0} → 可以讀：{1}")
    @CsvSource({"200,true", "404,true", "410,true", "304,true", "300,true", "401,false", "403,false", "500,false", "503,false"})
    void robotsStatusDecides(int status, boolean readable) {
        page("/robots.txt", status, "text/plain", null, ""); html("/", "首頁");
        if (readable) assertEquals("首頁", local().get(base).body()); else assertEquals("ROBOTS", code(() -> local().get(base)));
    }

    @Test
    void robotsMayRedirectUpToFiveTimes() {
        html("/", "首頁");
        redirect("/robots.txt", 301, "/r1"); for (int i = 1; i <= 4; i++) redirect("/r" + i, 302, "/r" + (i + 1));
        page("/r5", 200, "text/plain", null, "User-agent: *\nDisallow: /no");
        assertEquals("首頁", local().get(base).body()); assertEquals("ROBOTS", code(() -> local().get(base + "/no")));      // 第五跳拿到規則
        redirect("/r5", 302, "/r6"); page("/r6", 200, "text/plain", null, "");
        assertEquals("ROBOTS", code(() -> local().get(base)));                                    // 第六跳：不再跟，當成不准
        redirect("/robots.txt", 302, "http://10.0.0.1/robots.txt");
        assertEquals("ROBOTS", code(() -> local().get(base)));                                    // 轉到內部位址：當成不准
        page("/robots.txt", 302, "text/plain", null, "");
        assertEquals("首頁", local().get(base).body());                                           // 3xx 卻沒說要去哪裡：等於沒有這個檔案
    }

    @Test
    void redirectsAreCheckedHopByHop() {
        html("/end", "到了"); redirect("/1", 301, "/2"); redirect("/2", 307, "/3"); redirect("/3", 308, "end"); redirect("/0", 302, "/1");
        assertEquals("到了", local().get(base + "/1").body());                                    // 三跳
        assertEquals("REDIRECTS", code(() -> local().get(base + "/0")));                          // 四跳
        redirect("/in", 302, "http://192.168.0.1/admin"); assertEquals("INTERNAL_ADDRESS", code(() -> local().get(base + "/in")));
        redirect("/bad", 302, "http://[x"); assertEquals("BAD_URL", code(() -> local().get(base + "/bad")));
        redirect("/ftp", 302, "ftp://a.example/"); assertEquals("BAD_URL", code(() -> local().get(base + "/ftp")));
        page("/nowhere", 302, null, null, ""); assertEquals("HTTP_302", code(() -> local().get(base + "/nowhere")));
        page("/304", 304, null, "/end", ""); assertEquals("HTTP_304", code(() -> local().get(base + "/304")));
    }

    @Test
    void aSourceMayNotLeaveItsOwnSite() {
        redirect("/out", 302, elsewhere + "/x"); html("/x", "別的網站"); html("/", "首頁");
        assertEquals("首頁", local().get(base, "LOCALHOST").body());
        assertEquals("OFF_SITE", code(() -> local().get(base + "/out", "localhost")));
        assertEquals("別的網站", local().get(base + "/out").body());                              // 管理員自己貼的網址沒有這個限制
    }

    @ParameterizedTest(name = "HTTP {0} → {1}")
    @CsvSource({"401,BLOCKED", "403,BLOCKED", "429,BLOCKED", "404,HTTP_404", "500,HTTP_500", "204,HTTP_204"})
    void refusalsAreNotRetried(int status, String expected) {
        page("/p", status, "text/html", null, "");
        assertEquals(expected, code(() -> local().get(base + "/p")));
        assertEquals(1, SEEN.stream().filter(x -> x.endsWith("/p")).count());
    }

    @Test
    void onlyPagesAndFeedsAreRead() {
        page("/f.pdf", 200, "application/pdf", null, "%PDF"); page("/none", 200, null, null, "?"); page("/rss", 200, "Application/RSS+XML ; charset=utf-8", null, "<rss/>");
        assertTrue(assertThrows(SafeFetcher.FetchException.class, () -> local().get(base + "/f.pdf")).getMessage().contains("application/pdf"));
        assertTrue(assertThrows(SafeFetcher.FetchException.class, () -> local().get(base + "/none")).getMessage().contains("沒有標示類型"));
        assertEquals("application/rss+xml", local().get(base + "/rss").contentType());
    }

    @Test
    void sizeAndTimeLimits() {
        html("/fit", "a".repeat(16 * 1024)); html("/big", "a".repeat(16 * 1024 + 1));
        assertEquals(16 * 1024, local().get(base + "/fit").body().length());                      // 剛好在上限
        assertEquals("TOO_LARGE", code(() -> local().get(base + "/big")));
        SITE.put("/slow", new Page(200, "text/html", null, new byte[]{'x'}, 3500));
        assertEquals("TIMEOUT", code(() -> local().get(base + "/slow")));
    }

    @Test
    void aSiteThatIsDownCountsAsNotAllowed() throws Exception {
        int port; try (var s = new java.net.ServerSocket(0)) { port = s.getLocalPort(); }
        SafeFetcher f = new SafeFetcher("admin@campus.test", "", "localhost:" + port, 0, 0, 0, 0);
        assertEquals("ROBOTS", code(() -> f.get("http://localhost:" + port + "/")));               // 連 robots.txt 都讀不到：不冒險
    }

    @Test
    void crawlDelayIsHonouredAndLongOnesAreReported() {
        page("/robots.txt", 200, "text/plain", null, "User-agent: *\nCrawl-delay: 1"); html("/", "首頁");
        SafeFetcher f = local(); long t0 = System.nanoTime();
        f.get(base); f.get(base);
        assertTrue((System.nanoTime() - t0) / 1_000_000 >= 990, "兩次讀頁面要隔 1 秒");
        page("/robots.txt", 200, "text/plain", null, "User-agent: *\nCrawl-delay: 60");
        SafeFetcher g = local(); g.get(base);
        assertTrue(assertThrows(SafeFetcher.FetchException.class, () -> g.get(base)).getMessage().contains("60 秒"));
    }

    // ---------- 編碼 ----------
    @Test
    void encodingComesFromTheHeaderThenTheDocumentThenUtf8() {
        byte[] big5 = "競賽".getBytes(Charset.forName("Big5")), utf8 = "\uFEFF競賽".getBytes(StandardCharsets.UTF_8);
        assertEquals("競賽", SafeFetcher.decode(big5, "text/html; charset=\"big5\""));
        assertTrue(SafeFetcher.decode(("<?xml version='1.0' encoding='Big5'?><a>").getBytes(StandardCharsets.US_ASCII), "text/xml").startsWith("<?xml"));
        byte[] meta = concat("<meta charset=big5>".getBytes(StandardCharsets.US_ASCII), big5), xml = concat("<?xml version=\"1.0\" encoding=\"Big5\"?>".getBytes(StandardCharsets.US_ASCII), big5);
        assertTrue(SafeFetcher.decode(meta, null).endsWith("競賽")); assertTrue(SafeFetcher.decode(xml, "text/xml").endsWith("競賽"));
        assertEquals("競賽", SafeFetcher.decode(utf8, null)); assertEquals("競賽", SafeFetcher.decode(utf8, "text/html; charset=no-such-charset"));
    }
    private static byte[] concat(byte[] a, byte[] b) { byte[] c = java.util.Arrays.copyOf(a, a.length + b.length); System.arraycopy(b, 0, c, a.length, b.length); return c; }
}
