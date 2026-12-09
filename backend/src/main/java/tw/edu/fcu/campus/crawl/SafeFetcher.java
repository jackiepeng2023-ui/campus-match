package tw.edu.fcu.campus.crawl;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.net.Inet4Address;
import java.net.Inet6Address;
import java.net.InetAddress;
import java.net.URI;
import java.net.UnknownHostException;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Flow;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 比賽抓取對外連線的唯一出口。伺服器替管理員去讀一個網址，所以每一次都照下面的規矩：
 *
 *   1. 只收 http／https、標準的 80／443 埠，網址不能夾帶帳號密碼。
 *   2. 網域解析出來的位址只要有一個是內部位址（本機、私有網段、雲端的中繼資料位址等）就不連，避免被拿來探內網（SSRF）。
 *      轉址不自動跟隨：每一跳都重新檢查，最多 3 跳。
 *   3. 先讀對方的 robots.txt（RFC 9309），被排除的路徑不讀。站方故障或連不上（5xx、逾時）照標準當成全部不准；
 *      401／403、檔案超過 512 KiB、轉址超過五次也當成不准（比標準保守）；404 這類表示沒有這個檔案，沒有限制。
 *   4. User-Agent 寫明系統名稱與聯絡方式；沒有設定聯絡方式（APP_CRAWL_CONTACT）就不對外連線。
 *   5. 同一個網站兩次請求之間至少隔一段時間，政府與學校網站更久；對方的 robots.txt 有寫 Crawl-delay 就照它的
 *      （要等超過 30 秒時不佔著連線等，直接回報「請過幾秒再試」）。
 *   6. 遇到 401／403／429 立刻放棄，不重試、不登入、不處理驗證碼。
 *   7. 只收網頁與 RSS 這類文字，單頁有大小上限與總時間上限；不帶 Cookie。
 *
 * 已知限制：位址檢查和實際連線是兩次解析，對方在這中間改 DNS 的情況擋不住；只有管理員能觸發，讀回來的內容也只給管理員看。
 */
@Component
public class SafeFetcher {
    private static final Logger log = LoggerFactory.getLogger(SafeFetcher.class);

    public static class FetchException extends RuntimeException {
        public final String code;
        public FetchException(String code, String message) { super(message); this.code = code; }
    }

    public record Page(String url, String contentType, String body) {}

    private static final Set<String> TYPES = Set.of("text/html", "application/xhtml+xml", "text/xml", "application/xml", "application/rss+xml", "application/atom+xml", "text/plain");
    private static final int MAX_REDIRECTS = 3, ROBOTS_REDIRECTS = 5, ROBOTS_MAX_BYTES = 512 * 1024, MAX_CACHED_HOSTS = 500;      // RFC 9309：robots.txt 至少跟五次轉址、至少讀 500 KiB
    private static final long ROBOTS_TTL_MS = 3_600_000L, ROBOTS_ERROR_TTL_MS = 300_000L;      // 讀到的規則記 1 小時；連不上的結果只記 5 分鐘
    private static final long MAX_WAIT_MS = 30_000L;                                           // 為了放慢速度，一次請求最多等這麼久

    private final String contact, userAgent, agentToken;
    private final Set<String> allowHosts = new HashSet<>();
    private final int maxBytes, timeoutSeconds;
    private final long gapMs, govGapMs;
    private final HttpClient http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(10)).followRedirects(HttpClient.Redirect.NEVER).build();
    private final Map<String, Long> lastRequest = new ConcurrentHashMap<>(), lastPage = new ConcurrentHashMap<>();   // 每個網站上一次請求、上一次讀頁面的時間
    private record CachedRobots(Robots robots, long expiresAt) {}
    private final Map<String, CachedRobots> robotsCache = new ConcurrentHashMap<>();

    public SafeFetcher(@Value("${app.crawl.contact}") String contact, @Value("${app.crawl.user-agent}") String userAgent, @Value("${app.crawl.allow-hosts}") String allowHosts,
                       @Value("${app.crawl.max-bytes}") int maxBytes, @Value("${app.crawl.timeout-seconds}") int timeoutSeconds,
                       @Value("${app.crawl.gap-ms}") long gapMs, @Value("${app.crawl.gov-gap-ms}") long govGapMs) {
        this.contact = printable(contact);
        String ua = printable(userAgent);
        this.userAgent = ua.isEmpty() ? "CampusMatchBot/3.1" : ua;
        this.agentToken = this.userAgent.split("[/\\s(]", 2)[0];
        for (String h : (allowHosts == null ? "" : allowHosts).split(",")) if (!h.isBlank()) this.allowHosts.add(h.trim().toLowerCase(Locale.ROOT));
        this.maxBytes = Math.max(16 * 1024, maxBytes); this.timeoutSeconds = Math.max(3, timeoutSeconds);
        this.gapMs = Math.max(0, gapMs); this.govGapMs = Math.max(0, govGapMs);
        if (!this.allowHosts.isEmpty()) log.warn("比賽抓取：APP_CRAWL_ALLOW_HOSTS 允許連到內部位址 {}（只應該在測試環境設定）", this.allowHosts);
    }

    public boolean hasContact() { return !contact.isEmpty(); }
    /** 實際送出的 User-Agent：系統名稱加聯絡方式 */
    public String userAgentHeader() { return hasContact() ? userAgent + " (+" + contact + ")" : userAgent; }

    /** 標頭只能放可見的 ASCII 字元 */
    private static String printable(String s) { return s == null ? "" : s.replaceAll("[^\\x20-\\x7E]", "").strip(); }

    // ---------- 網址 ----------
    /** 網址裡的中文與空白轉成 %XX（已經編過的不動） */
    public static String ascii(String url) {
        StringBuilder sb = new StringBuilder();
        for (byte b : url.getBytes(StandardCharsets.UTF_8)) {
            int c = b & 0xFF;
            if (c > 0x20 && c < 0x7F) sb.append((char) c); else sb.append('%').append(String.format("%02X", c));
        }
        return sb.toString();
    }

    public URI parse(String raw) {
        String s = raw == null ? "" : raw.strip();
        if (s.isEmpty()) throw new FetchException("BAD_URL", "請貼完整的網址");
        if (s.length() > 2000) throw new FetchException("BAD_URL", "網址太長");
        URI u;
        try { u = new URI(ascii(s)); } catch (Exception e) { throw new FetchException("BAD_URL", "網址的格式不對"); }
        String scheme = u.getScheme() == null ? "" : u.getScheme().toLowerCase(Locale.ROOT);
        if (!(scheme.equals("http") || scheme.equals("https")) || u.getHost() == null || u.getHost().isBlank())
            throw new FetchException("BAD_URL", "只能讀 http:// 或 https:// 開頭的完整網址");
        if (u.getRawUserInfo() != null) throw new FetchException("BAD_URL", "網址不能夾帶帳號密碼");
        int port = u.getPort();
        if (port != -1 && port != 80 && port != 443 && !allowHosts.contains(hostPort(u))) throw new FetchException("BAD_URL", "只能讀標準的 80 或 443 埠");
        String str = u.toString();
        int hash = str.indexOf('#');
        return hash < 0 ? u : URI.create(str.substring(0, hash));
    }

    private static String hostPort(URI u) {
        int port = u.getPort() != -1 ? u.getPort() : "https".equalsIgnoreCase(u.getScheme()) ? 443 : 80;
        return u.getHost().toLowerCase(Locale.ROOT) + ":" + port;
    }

    private static String origin(URI u) { return u.getScheme().toLowerCase(Locale.ROOT) + "://" + u.getHost().toLowerCase(Locale.ROOT) + (u.getPort() == -1 ? "" : ":" + u.getPort()); }

    // ---------- 內部位址 ----------
    private void guard(URI u) {
        if (allowHosts.contains(hostPort(u))) return;
        InetAddress[] all;
        try { all = InetAddress.getAllByName(u.getHost()); }
        catch (UnknownHostException e) { throw new FetchException("DNS", "找不到這個網域：" + u.getHost()); }
        for (InetAddress a : all) if (internal(a)) throw new FetchException("INTERNAL_ADDRESS", "這個網址指向內部網路的位址，不讀取");
    }

    /** 不對外公開的位址：本機、私有網段、連結本地（含雲端的中繼資料位址）、保留與多播位址 */
    static boolean internal(InetAddress a) {
        if (a.isAnyLocalAddress() || a.isLoopbackAddress() || a.isLinkLocalAddress() || a.isSiteLocalAddress() || a.isMulticastAddress()) return true;
        byte[] b = a.getAddress();
        if (a instanceof Inet4Address) {
            int b0 = b[0] & 0xFF, b1 = b[1] & 0xFF, b2 = b[2] & 0xFF;
            return b0 == 0 || b0 == 127 || b0 >= 240                               // 0.0.0.0/8、127/8、240/4（含廣播）
                    || (b0 == 100 && b1 >= 64 && b1 <= 127)                        // 100.64/10 電信級 NAT
                    || (b0 == 192 && b1 == 0 && (b2 == 0 || b2 == 2))              // 192.0.0/24、192.0.2/24
                    || (b0 == 198 && (b1 == 18 || b1 == 19))                       // 198.18/15 測試用
                    || (b0 == 198 && b1 == 51 && b2 == 100) || (b0 == 203 && b1 == 0 && b2 == 113);
        }
        if (a instanceof Inet6Address) {
            int b0 = b[0] & 0xFF, b1 = b[1] & 0xFF;
            if ((b0 & 0xFE) == 0xFC) return true;                                   // fc00::/7 私有
            if (b0 == 0x20 && b1 == 0x01 && (b[2] & 0xFF) == 0x0D && (b[3] & 0xFF) == 0xB8) return true;      // 2001:db8::/32 文件用
            boolean nat64 = b0 == 0x00 && b1 == 0x64 && (b[2] & 0xFF) == 0xFF && (b[3] & 0xFF) == 0x9B;       // 64:ff9b::/96 內嵌 IPv4
            boolean zeros = true;
            for (int i = 0; i < 10; i++) if (b[i] != 0) { zeros = false; break; }
            boolean embedded = zeros && ((b[10] == 0 && b[11] == 0) || (b[10] == (byte) 0xFF && b[11] == (byte) 0xFF));   // ::a.b.c.d 與 ::ffff:a.b.c.d
            if (nat64 || embedded) {
                try { return internal(InetAddress.getByAddress(new byte[]{b[12], b[13], b[14], b[15]})); } catch (UnknownHostException e) { return true; }
            }
        }
        return false;
    }

    // ---------- 讀一頁 ----------
    public Page get(String rawUrl) { return get(rawUrl, null); }

    /** @param requiredHost 有值時，轉址後也必須還在這個網域（來源清單的列表頁用） */
    public Page get(String rawUrl, String requiredHost) {
        if (!hasContact()) throw new FetchException("NO_CONTACT", "伺服器還沒設定對外抓取的聯絡方式（環境變數 APP_CRAWL_CONTACT），不對外連線");
        URI u = parse(rawUrl);
        for (int hop = 0; hop <= MAX_REDIRECTS; hop++) {
            if (requiredHost != null && !u.getHost().equalsIgnoreCase(requiredHost)) throw new FetchException("OFF_SITE", "這個來源轉到別的網站（" + u.getHost() + "），已停止");
            guard(u);
            Robots robots = robotsFor(u);
            String target = (u.getRawPath() == null || u.getRawPath().isEmpty() ? "/" : u.getRawPath()) + (u.getRawQuery() == null ? "" : "?" + u.getRawQuery());
            if (!robots.allowed(target)) throw new FetchException("ROBOTS", "這一頁被對方的 robots.txt 排除，不讀取");
            Raw r = raw(u, maxBytes, robots.crawlDelaySeconds(), true);
            if (r.status >= 301 && r.status <= 308 && r.status != 304 && r.location != null) {
                try { u = parse(u.resolve(ascii(r.location.strip())).toString()); } catch (IllegalArgumentException e) { throw new FetchException("BAD_URL", "對方轉到一個格式不對的網址"); }
                continue;
            }
            if (r.status == 401 || r.status == 403 || r.status == 429) throw new FetchException("BLOCKED", "對方拒絕讀取（HTTP " + r.status + "），不重試");
            if (r.status != 200) throw new FetchException("HTTP_" + r.status, "對方回應 HTTP " + r.status);
            String type = r.contentType == null ? "" : r.contentType.split(";")[0].trim().toLowerCase(Locale.ROOT);
            if (!TYPES.contains(type)) throw new FetchException("TYPE", "這個網址不是網頁或 RSS（" + (type.isEmpty() ? "沒有標示類型" : type) + "）；PDF、圖片與附件不讀取，請改用人工新增");
            return new Page(u.toString(), type, decode(r.body, r.contentType));
        }
        throw new FetchException("REDIRECTS", "轉址超過 " + MAX_REDIRECTS + " 次，已停止");
    }

    private Robots robotsFor(URI page) {
        String origin = origin(page);
        CachedRobots c = robotsCache.get(origin);
        long now = System.currentTimeMillis();
        if (c != null && c.expiresAt > now) return c.robots;
        Robots robots;
        long ttl = ROBOTS_TTL_MS;
        try {
            URI u = URI.create(origin + "/robots.txt");
            Raw r = null;
            boolean settled = false;
            // robots.txt 可以轉址到別的網站（例如共用一份）：跟著走，每一跳一樣檢查位址；讀到的規則套用在原本這個網站
            for (int hop = 0; hop <= ROBOTS_REDIRECTS && !settled; hop++) {
                guard(u);
                r = raw(u, ROBOTS_MAX_BYTES, null, false);
                if (r.status >= 301 && r.status <= 308 && r.status != 304 && r.location != null) u = parse(u.resolve(ascii(r.location.strip())).toString());
                else settled = true;
            }
            if (!settled) robots = Robots.denyAll();                                                     // 轉了五次還沒拿到：不冒險
            else if (r.status == 200) robots = Robots.parse(decode(r.body, r.contentType), agentToken);
            else if (r.status == 401 || r.status == 403 || r.status >= 500) robots = Robots.denyAll();   // 站方拒絕或故障：不讀
            else robots = Robots.allowAll();                                                             // 404 這類：沒有 robots.txt
        } catch (FetchException | IllegalArgumentException e) {
            robots = Robots.denyAll();                                                                   // 連不上、逾時、太大、轉到不能連的位址：當成不准
            ttl = ROBOTS_ERROR_TTL_MS;
        }
        if (robotsCache.size() >= MAX_CACHED_HOSTS) robotsCache.clear();
        robotsCache.put(origin, new CachedRobots(robots, now + ttl));
        return robots;
    }

    /** 測試與管理用：清掉 robots.txt 的快取（改了來源網址之後重新讀） */
    public void forgetRobots() { robotsCache.clear(); }

    private record Raw(int status, String contentType, String location, byte[] body) {}

    private Raw raw(URI u, int cap, Integer crawlDelaySeconds, boolean page) {
        throttle(u, crawlDelaySeconds, page);
        HttpRequest req = HttpRequest.newBuilder(u).timeout(Duration.ofSeconds(timeoutSeconds)).GET()
                .header("User-Agent", userAgentHeader())
                .header("Accept", "text/html,application/xhtml+xml,application/rss+xml,application/atom+xml,application/xml;q=0.9,text/plain;q=0.5")
                .header("Accept-Language", "zh-TW,zh;q=0.9,en;q=0.5").build();
        CompletableFuture<HttpResponse<byte[]>> f = http.sendAsync(req, info -> new Capped(cap));
        try {
            HttpResponse<byte[]> res = f.get(timeoutSeconds * 2L, TimeUnit.SECONDS);
            log.info("比賽抓取：GET {} → {}", shown(u), res.statusCode());        // 每一次對外讀取都留紀錄，事後查得到伺服器讀過哪些網址
            return new Raw(res.statusCode(), res.headers().firstValue("content-type").orElse(null), res.headers().firstValue("location").orElse(null), res.body());
        } catch (TimeoutException e) {
            f.cancel(true);
            log.info("比賽抓取：GET {} → 逾時", shown(u));
            throw new FetchException("TIMEOUT", "對方太久沒有回應（" + timeoutSeconds * 2 + " 秒），已停止");
        } catch (ExecutionException e) {
            log.info("比賽抓取：GET {} → 沒有讀完（{}）", shown(u), e.getCause() == null ? "未知原因" : e.getCause().getClass().getSimpleName());
            Throwable c = e.getCause();
            while (c != null && !(c instanceof TooLarge) && c.getCause() != null && c.getCause() != c) c = c.getCause();
            if (c instanceof TooLarge) throw new FetchException("TOO_LARGE", "這一頁超過大小上限（" + cap / 1024 + " KB），不讀取");
            if (e.getCause() instanceof java.net.http.HttpTimeoutException) throw new FetchException("TIMEOUT", "對方太久沒有回應，已停止");
            throw new FetchException("NETWORK", "連不上對方的網站（" + (e.getCause() == null ? "未知原因" : e.getCause().getClass().getSimpleName()) + "）");
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new FetchException("NETWORK", "已中斷");
        } finally {
            mark(u, page);                                                    // 間隔從這一次結束算起，不是從開始算起
        }
    }

    private static String shown(URI u) { String s = u.toString(); return s.length() > 300 ? s.substring(0, 300) + "…" : s; }

    private void mark(URI u, boolean page) {
        String host = u.getHost().toLowerCase(Locale.ROOT);
        long t = System.currentTimeMillis();
        lastRequest.put(host, t);
        if (page) lastPage.put(host, t);
    }

    /**
     * 放慢速度：同一個網站的任何兩次請求至少隔 gap；對方有寫 Crawl-delay 時，兩次「讀頁面」之間至少隔那麼久
     * （讀 robots.txt 不算在內，不然第一次永遠讀不到頁面）。要等超過 30 秒就不等了，回報 SLOW_DOWN 請管理員晚點再試。
     */
    private synchronized void throttle(URI u, Integer crawlDelaySeconds, boolean page) {
        String host = u.getHost().toLowerCase(Locale.ROOT);
        long gap = host.endsWith("gov.tw") || host.endsWith("edu.tw") ? govGapMs : gapMs;
        long ready = lastRequest.getOrDefault(host, 0L) + gap;
        if (page && crawlDelaySeconds != null) ready = Math.max(ready, lastPage.getOrDefault(host, 0L) + crawlDelaySeconds * 1000L);
        long wait = ready - System.currentTimeMillis();
        if (wait > MAX_WAIT_MS) throw new FetchException("SLOW_DOWN", "對方的 robots.txt 要求每次讀取間隔 " + crawlDelaySeconds + " 秒，請過 " + (wait + 999) / 1000 + " 秒再試");
        if (wait > 0) {
            try { Thread.sleep(wait); } catch (InterruptedException e) { Thread.currentThread().interrupt(); throw new FetchException("NETWORK", "已中斷"); }
        }
        if (lastRequest.size() >= MAX_CACHED_HOSTS) { lastRequest.clear(); lastPage.clear(); }
        mark(u, page);
    }

    private static final Pattern CHARSET = Pattern.compile("charset\\s*=\\s*[\"']?([A-Za-z0-9._-]+)", Pattern.CASE_INSENSITIVE);
    private static final Pattern XML_ENCODING = Pattern.compile("<\\?xml[^>]*encoding\\s*=\\s*[\"']([A-Za-z0-9._-]+)[\"']", Pattern.CASE_INSENSITIVE);

    /** 依標頭、XML 宣告或 meta 標籤判斷編碼；都沒有就用 UTF-8 */
    static String decode(byte[] body, String contentType) {
        String name = null;
        if (contentType != null) { Matcher m = CHARSET.matcher(contentType); if (m.find()) name = m.group(1); }
        if (name == null) {
            String head = new String(body, 0, Math.min(body.length, 2048), StandardCharsets.ISO_8859_1);
            Matcher x = XML_ENCODING.matcher(head);
            if (x.find()) name = x.group(1);
            else { Matcher m = CHARSET.matcher(head); if (m.find()) name = m.group(1); }
        }
        Charset cs = StandardCharsets.UTF_8;
        try { if (name != null) cs = Charset.forName(name); } catch (Exception ignored) { /* 不認得的編碼名稱：用 UTF-8 */ }
        String s = new String(body, cs);
        return s.startsWith("\uFEFF") ? s.substring(1) : s;
    }

    private static final class TooLarge extends RuntimeException { TooLarge() { super("too large", null, false, false); } }

    /** 邊收邊數：超過上限就中止下載，不把整份內容讀進記憶體 */
    private static final class Capped implements HttpResponse.BodySubscriber<byte[]> {
        private final HttpResponse.BodySubscriber<byte[]> inner = HttpResponse.BodySubscribers.ofByteArray();
        private final CompletableFuture<byte[]> result = new CompletableFuture<>();
        private final int cap;
        private long seen;
        private Flow.Subscription subscription;
        Capped(int cap) { this.cap = cap; }

        @Override public void onSubscribe(Flow.Subscription s) { subscription = s; inner.onSubscribe(s); }
        @Override public void onNext(List<ByteBuffer> items) {
            for (ByteBuffer b : items) seen += b.remaining();
            if (seen > cap) { subscription.cancel(); result.completeExceptionally(new TooLarge()); }
            else inner.onNext(items);
        }
        @Override public void onError(Throwable t) { inner.onError(t); result.completeExceptionally(t); }
        @Override public void onComplete() {
            inner.onComplete();
            inner.getBody().whenComplete((b, e) -> { if (e != null) result.completeExceptionally(e); else result.complete(b); });
        }
        @Override public CompletionStage<byte[]> getBody() { return result; }
    }
}
