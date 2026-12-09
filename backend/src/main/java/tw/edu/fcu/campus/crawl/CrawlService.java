package tw.edu.fcu.campus.crawl;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import tw.edu.fcu.campus.agent.CatalogService;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.config.DemoClock;
import tw.edu.fcu.campus.crawl.SafeFetcher.FetchException;
import tw.edu.fcu.campus.llm.ClaudeClient;
import tw.edu.fcu.campus.llm.ExtractService;
import tw.edu.fcu.campus.notify.NotificationService;

import java.net.URI;
import java.time.Instant;
import java.time.LocalDate;
import java.util.*;

/**
 * 比賽抓取（3.1 第 4 批，待改進事項 題 7、7-e；D108 至 D111）。只有管理員能用。
 *
 * 三層按鈕：總開關（預設關）→ 各來源的開關（預設關）→「立即抓取」。另有「貼網址」只讀一頁。
 * 流程：來源 → 立即抓取 → 候選清單（只存標題、連結、日期）→ 轉成草稿（這時才讀那一頁）→ 草稿 → 管理員核准 → 出現在找比賽。
 *
 * 授權規則：
 *   - 來源要先填授權依據才能啟用：官方開放宣告、已取得對方同意、或條款與 robots.txt 檢查通過。
 *   - 依據是「已取得對方同意」的來源，要先按「確認已取得平台同意」（記下誰、什麼時候）才能啟用；彙整平台只能用這一種依據，
 *     所以沒取得同意前只能用「貼網址」。
 *   - 「開啟自動抓取」要來源已經啟用才能按（依據是同意的來源，等於第一顆按過才能按第二顆）。
 *   - 改了列表網址或授權依據，先前的確認作廢，來源與自動抓取一起關掉，要重新確認。
 *
 * 只存事實與官方連結：候選清單不存內文；轉成草稿時讀到的文字只在記憶體裡交給 AI 擷取成固定欄位，Email 與電話先遮掉，不存全文。
 */
@Service
public class CrawlService {
    private static final Logger log = LoggerFactory.getLogger(CrawlService.class);
    private final Db db;
    private final SafeFetcher fetcher;
    private final ExtractService extract;
    private final ClaudeClient claude;
    private final CatalogService catalog;
    private final NotificationService notify;
    private final DemoClock clock;
    /** 同一時間只跑一個對外的動作 */
    private final Object lock = new Object();

    public CrawlService(Db db, SafeFetcher fetcher, ExtractService extract, ClaudeClient claude, CatalogService catalog, NotificationService notify, DemoClock clock) {
        this.db = db; this.fetcher = fetcher; this.extract = extract; this.claude = claude; this.catalog = catalog; this.notify = notify; this.clock = clock;
    }

    static final Set<String> CATEGORIES = Set.of("GOV", "SCHOOL", "PRIVATE", "AGGREGATOR"), KINDS = Set.of("RSS", "HTML_LIST"), BASES = Set.of("OPEN_LICENSE", "CONSENT", "TERMS_OK");
    static final int EXCERPT = 1500, AI_TEXT = 8000;
    /** 關掉自動抓取：連同「誰、什麼時候開的」一起清掉 */
    private static final String AUTO_OFF = "auto_fetch = FALSE, auto_fetch_at = NULL, auto_fetch_by = NULL";
    /** 資料來源標示裡的 {年份}：換成那一則公告的年份（開放授權條款的顯名聲明要寫年份）；不知道公告日就用今年 */
    static String attribution(String template, LocalDate published, LocalDate today) {
        return template == null ? null : template.replace("{年份}", String.valueOf((published == null ? today : published).getYear()));
    }

    // ======================= 狀態與總開關 =======================
    private int param(String key, int dflt) {
        Integer v = db.scalar(Integer.class, "SELECT value FROM system_params WHERE key = :k", "k", key);
        return v == null ? dflt : v;
    }

    public boolean switchedOn() { return param("crawl_enabled", 0) != 0; }

    public Map<String, Object> overview() {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("enabled", switchedOn());
        m.put("hasContact", fetcher.hasContact()); m.put("userAgent", fetcher.userAgentHeader());
        m.put("aiEnabled", claude.enabled());
        m.put("failLimit", param("crawl_fail_limit", 3)); m.put("autoHours", param("crawl_auto_hours", 24)); m.put("maxCandidates", param("crawl_max_candidates", 50));
        m.put("sources", db.list(SOURCE_SQL + " ORDER BY CASE s.category WHEN 'GOV' THEN 1 WHEN 'SCHOOL' THEN 2 WHEN 'PRIVATE' THEN 3 ELSE 4 END, s.id").stream().map(this::source).toList());
        m.put("newCandidates", db.count("SELECT count(*) FROM competition_candidates WHERE status = 'NEW'"));
        return m;
    }

    public Map<String, Object> setSwitch(Boolean on, int adminId) {
        if (on == null) throw ApiException.badRequest("請給 on：true 是開，false 是關");
        db.exec("INSERT INTO system_params (key, value, label) VALUES ('crawl_enabled', :v, '比賽抓取總開關（1 開、0 關）') ON CONFLICT (key) DO UPDATE SET value = :v", "v", on ? 1 : 0);
        notify.log(adminId, "crawl", null, on ? "CRAWL_SWITCH_ON" : "CRAWL_SWITCH_OFF", null);
        return overview();
    }

    private void requireOn() {
        if (!switchedOn()) throw ApiException.conflict("CRAWL_DISABLED", "比賽抓取的總開關是關的，系統不會對外讀取任何網站");
    }

    // ======================= 來源 =======================
    private static final String SOURCE_SQL = """
            SELECT s.id, s.name, s.category, s.kind, s.list_url, s.keywords, s.link_filter, s.builtin, s.enabled, s.auto_fetch, s.auth_basis, s.auth_note, s.attribution,
                   s.consent_confirmed_at, u.name consent_by, s.auto_fetch_at, a.name auto_fetch_by, s.last_fetch_at, s.last_ok_at, s.last_status, s.last_message, s.fail_count,
                   (SELECT count(*) FROM competition_candidates c WHERE c.source_id = s.id AND c.status = 'NEW') new_candidates
            FROM crawl_sources s LEFT JOIN users u ON u.id = s.consent_confirmed_by LEFT JOIN users a ON a.id = s.auto_fetch_by""";

    private Map<String, Object> source(Map<String, Object> r) {
        Map<String, Object> m = new LinkedHashMap<>();
        String basis = (String) r.get("auth_basis"), category = (String) r.get("category");
        boolean confirmed = r.get("consent_confirmed_at") != null, on = Boolean.TRUE.equals(r.get("enabled"));
        m.put("id", Db.i(r.get("id"))); m.put("name", r.get("name")); m.put("category", category); m.put("kind", r.get("kind"));
        m.put("listUrl", r.get("list_url")); m.put("keywords", r.get("keywords")); m.put("linkFilter", r.get("link_filter")); m.put("builtin", r.get("builtin"));
        m.put("enabled", on); m.put("autoFetch", r.get("auto_fetch"));
        m.put("authBasis", basis); m.put("authNote", r.get("auth_note")); m.put("attribution", r.get("attribution"));
        m.put("consentConfirmedAt", r.get("consent_confirmed_at")); m.put("consentBy", r.get("consent_by"));
        m.put("autoFetchAt", r.get("auto_fetch_at")); m.put("autoFetchBy", r.get("auto_fetch_by"));
        m.put("lastFetchAt", r.get("last_fetch_at")); m.put("lastOkAt", r.get("last_ok_at")); m.put("lastStatus", r.get("last_status")); m.put("lastMessage", r.get("last_message"));
        m.put("failCount", Db.i(r.get("fail_count"))); m.put("newCandidates", Db.i(r.get("new_candidates")));
        // 每顆按鈕現在能不能按；不能按的原因寫給畫面顯示
        String blockEnable = enableBlock(category, basis, (String) r.get("auth_note"), confirmed);
        m.put("needsConsent", "CONSENT".equals(basis));
        m.put("canConfirmConsent", "CONSENT".equals(basis) && !confirmed && notBlank((String) r.get("auth_note")));
        m.put("canEnable", blockEnable == null); m.put("enableBlockedBy", blockEnable);
        m.put("canAuto", on); m.put("autoBlockedBy", on ? null : "CONSENT".equals(basis) && !confirmed ? "要先按「確認已取得平台同意」並啟用這個來源" : "要先啟用這個來源");
        return m;
    }

    /** 這個來源現在為什麼不能啟用；可以啟用回傳 null */
    static String enableBlock(String category, String basis, String note, boolean consentConfirmed) {
        if ("AGGREGATOR".equals(category) && !"CONSENT".equals(basis)) return "彙整平台要先取得對方同意：授權依據請選「已取得對方同意」；沒取得之前只能用「貼網址」";
        if (basis == null || !notBlank(note)) return "要先填授權依據（類型與說明）";
        if ("CONSENT".equals(basis) && !consentConfirmed) return "要先按「確認已取得平台同意」";
        return null;
    }

    private static boolean notBlank(String s) { return s != null && !s.isBlank(); }

    private Map<String, Object> one(int id) { return source(db.required(SOURCE_SQL + " WHERE s.id = :id", "找不到這個來源", "id", id)); }

    public record SourceIn(String name, String category, String kind, String listUrl, String keywords, String linkFilter, String authBasis, String authNote, String attribution) {}

    private record Clean(String name, String category, String kind, String listUrl, String keywords, String linkFilter, String basis, String note, String attribution) {}

    private Clean clean(SourceIn in) {
        String name = in.name() == null ? "" : in.name().trim();
        if (name.length() < 2 || name.length() > 80) throw ApiException.badRequest("來源名稱要 2 到 80 個字");
        if (in.category() == null || !CATEGORIES.contains(in.category())) throw ApiException.badRequest("類別要選：政府機關、大專校院、民間單位或彙整平台");
        if (in.kind() == null || !KINDS.contains(in.kind())) throw ApiException.badRequest("抓法要選：RSS 或列表頁");
        String url;
        try { url = fetcher.parse(in.listUrl()).toString(); } catch (FetchException e) { throw ApiException.badRequest("列表網址：" + e.getMessage()); }
        String keywords = Arrays.stream((in.keywords() == null ? "" : in.keywords()).split("[,，、\\s]+")).map(String::trim).filter(s -> !s.isEmpty()).distinct().limit(12)
                .reduce((a, b) -> a + "," + b).orElse("");
        if (keywords.length() > 200) throw ApiException.badRequest("關鍵字太長");
        String filter = in.linkFilter() == null || in.linkFilter().isBlank() ? null : in.linkFilter().trim();
        if (filter != null && filter.length() > 120) throw ApiException.badRequest("連結條件最多 120 個字");
        String basis = in.authBasis() == null || in.authBasis().isBlank() ? null : in.authBasis();
        if (basis != null && !BASES.contains(basis)) throw ApiException.badRequest("授權依據要選：官方開放宣告、已取得對方同意，或條款與 robots.txt 檢查通過");
        if ("AGGREGATOR".equals(in.category()) && basis != null && !"CONSENT".equals(basis)) throw ApiException.badRequest("彙整平台的授權依據只能是「已取得對方同意」");
        String note = in.authNote() == null ? null : in.authNote().trim();
        if (note != null && note.length() > 300) throw ApiException.badRequest("授權依據的說明最多 300 個字");
        String attribution = in.attribution() == null || in.attribution().isBlank() ? null : in.attribution().trim();
        if (attribution != null && attribution.length() > 200) throw ApiException.badRequest("資料來源標示最多 200 個字");
        return new Clean(name, in.category(), in.kind(), url, keywords, filter, basis, note == null || note.isEmpty() ? null : note, attribution);
    }

    public Map<String, Object> createSource(SourceIn in, int adminId) {
        Clean c = clean(in);
        if (db.count("SELECT count(*) FROM crawl_sources WHERE name = :n", "n", c.name()) > 0) throw ApiException.conflict("DUPLICATE", "已經有同名的來源");
        var t = Db.ts(clock.instant());
        int id = db.insertReturningId("""
                INSERT INTO crawl_sources (name, category, kind, list_url, keywords, link_filter, auth_basis, auth_note, attribution, created_by, created_at, updated_at)
                VALUES (:n, :c, :k, :u, :kw, :lf, :ab, :an, :att, :by, :t, :t) RETURNING id""",
                "n", c.name(), "c", c.category(), "k", c.kind(), "u", c.listUrl(), "kw", c.keywords(), "lf", c.linkFilter(), "ab", c.basis(), "an", c.note(), "att", c.attribution(), "by", adminId, "t", t);
        notify.log(adminId, "crawl_source", id, "SOURCE_CREATED", null);
        return one(id);
    }

    public Map<String, Object> updateSource(int id, SourceIn in, int adminId) {
        var old = db.required("SELECT name, category, list_url, auth_basis, auth_note FROM crawl_sources WHERE id = :id", "找不到這個來源", "id", id);
        Clean c = clean(in);
        if (db.count("SELECT count(*) FROM crawl_sources WHERE name = :n AND id <> :id", "n", c.name(), "id", id) > 0) throw ApiException.conflict("DUPLICATE", "已經有同名的來源");
        // 網址、類別或授權依據變了：先前的同意確認不再適用，來源與自動抓取一起關掉
        boolean reset = !Objects.equals(old.get("list_url"), c.listUrl()) || !Objects.equals(old.get("category"), c.category())
                || !Objects.equals(old.get("auth_basis"), c.basis()) || !Objects.equals(old.get("auth_note"), c.note());
        db.exec("""
                UPDATE crawl_sources SET name = :n, category = :c, kind = :k, list_url = :u, keywords = :kw, link_filter = :lf, auth_basis = :ab, auth_note = :an, attribution = :att, updated_at = :t
                WHERE id = :id""", "n", c.name(), "c", c.category(), "k", c.kind(), "u", c.listUrl(), "kw", c.keywords(), "lf", c.linkFilter(), "ab", c.basis(), "an", c.note(),
                "att", c.attribution(), "t", Db.ts(clock.instant()), "id", id);
        if (reset) {
            db.exec("UPDATE crawl_sources SET enabled = FALSE, " + AUTO_OFF + ", consent_confirmed_at = NULL, consent_confirmed_by = NULL, fail_count = 0 WHERE id = :id", "id", id);
            fetcher.forgetRobots();
        }
        notify.log(adminId, "crawl_source", id, reset ? "SOURCE_UPDATED_RESET" : "SOURCE_UPDATED", null);
        return one(id);
    }

    public void deleteSource(int id, int adminId) {
        var s = db.required("SELECT builtin FROM crawl_sources WHERE id = :id", "找不到這個來源", "id", id);
        if (Boolean.TRUE.equals(s.get("builtin"))) throw ApiException.conflict("BUILTIN", "內建的來源不能刪除，不用的話關掉就好");
        db.exec("DELETE FROM crawl_sources WHERE id = :id", "id", id);
        notify.log(adminId, "crawl_source", id, "SOURCE_DELETED", null);
    }

    /** 第一顆按鈕：「確認已取得平台同意」。記下誰、什麼時候；依據要先選「已取得對方同意」並寫說明 */
    public Map<String, Object> confirmConsent(int id, int adminId) {
        var s = db.required("SELECT auth_basis, auth_note, consent_confirmed_at FROM crawl_sources WHERE id = :id", "找不到這個來源", "id", id);
        if (!"CONSENT".equals(s.get("auth_basis"))) throw ApiException.conflict("NOT_CONSENT_BASED", "這個來源的授權依據不是「已取得對方同意」，不用按這一顆");
        if (!notBlank((String) s.get("auth_note"))) throw ApiException.conflict("AUTH_REQUIRED", "請先在授權依據的說明寫上：哪一天、用什麼方式、取得哪個單位的同意");
        if (s.get("consent_confirmed_at") == null) {
            db.exec("UPDATE crawl_sources SET consent_confirmed_at = :t, consent_confirmed_by = :by, updated_at = :t WHERE id = :id", "t", Db.ts(clock.instant()), "by", adminId, "id", id);
            notify.log(adminId, "crawl_source", id, "CONSENT_CONFIRMED", null);
        }
        return one(id);
    }

    /** 第二層：各來源的開關 */
    public Map<String, Object> setEnabled(int id, Boolean on, int adminId) {
        if (on == null) throw ApiException.badRequest("請給 on：true 是開，false 是關");
        var s = db.required("SELECT category, auth_basis, auth_note, consent_confirmed_at FROM crawl_sources WHERE id = :id", "找不到這個來源", "id", id);
        if (on) {
            String block = enableBlock((String) s.get("category"), (String) s.get("auth_basis"), (String) s.get("auth_note"), s.get("consent_confirmed_at") != null);
            if (block != null) throw ApiException.conflict("AUTH_REQUIRED", block);
            db.exec("UPDATE crawl_sources SET enabled = TRUE, fail_count = 0, updated_at = :t WHERE id = :id", "t", Db.ts(clock.instant()), "id", id);
        } else {
            db.exec("UPDATE crawl_sources SET enabled = FALSE, " + AUTO_OFF + ", updated_at = :t WHERE id = :id", "t", Db.ts(clock.instant()), "id", id);
        }
        notify.log(adminId, "crawl_source", id, on ? "SOURCE_ENABLED" : "SOURCE_DISABLED", null);
        return one(id);
    }

    /** 第二顆按鈕：「開啟自動抓取」。來源要先啟用（依據是同意的來源，啟用前已經按過第一顆） */
    public Map<String, Object> setAuto(int id, Boolean on, int adminId) {
        if (on == null) throw ApiException.badRequest("請給 on：true 是開，false 是關");
        var s = db.required("SELECT enabled, auth_basis, consent_confirmed_at FROM crawl_sources WHERE id = :id", "找不到這個來源", "id", id);
        if (on && !Boolean.TRUE.equals(s.get("enabled")))
            throw ApiException.conflict("AUTH_REQUIRED", "CONSENT".equals(s.get("auth_basis")) && s.get("consent_confirmed_at") == null
                    ? "要先按「確認已取得平台同意」並啟用這個來源，才能開啟自動抓取" : "要先啟用這個來源，才能開啟自動抓取");
        // 記下誰、什麼時候開啟的；關掉時清空
        if (on) db.exec("UPDATE crawl_sources SET auto_fetch = TRUE, auto_fetch_at = :t, auto_fetch_by = :by, updated_at = :t WHERE id = :id AND NOT auto_fetch", "t", Db.ts(clock.instant()), "by", adminId, "id", id);
        else db.exec("UPDATE crawl_sources SET " + AUTO_OFF + ", updated_at = :t WHERE id = :id", "t", Db.ts(clock.instant()), "id", id);
        notify.log(adminId, "crawl_source", id, on ? "AUTO_FETCH_ON" : "AUTO_FETCH_OFF", null);
        return one(id);
    }

    // ======================= 抓取：列表 → 候選清單 =======================
    /** 第三層：「立即抓取」 */
    public Map<String, Object> fetchNow(int id, int adminId) {
        requireOn();
        var s = db.required("SELECT enabled FROM crawl_sources WHERE id = :id", "找不到這個來源", "id", id);
        if (!Boolean.TRUE.equals(s.get("enabled"))) throw ApiException.conflict("SOURCE_DISABLED", "這個來源的開關是關的，要先啟用");
        FetchResult r = fetchSource(id);
        notify.log(adminId, "crawl_source", id, r.ok() ? "FETCH_OK" : "FETCH_FAILED", "{\"added\":" + r.added() + "}");
        if (!r.ok()) throw new ApiException(502, "FETCH_FAILED", r.message());
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("source", one(id)); out.put("seen", r.seen()); out.put("matched", r.matched()); out.put("added", r.added()); out.put("message", r.message());
        return out;
    }

    private record FetchResult(boolean ok, int seen, int matched, int added, String message) {}

    private FetchResult fetchSource(int id) {
        synchronized (lock) {
            var s = db.required("SELECT name, kind, list_url, keywords, link_filter, fail_count FROM crawl_sources WHERE id = :id", "找不到這個來源", "id", id);
            var now = Db.ts(clock.instant());
            try {
                URI list = fetcher.parse((String) s.get("list_url"));
                SafeFetcher.Page page = fetcher.get(list.toString(), list.getHost());
                List<String[]> found = new ArrayList<>();                         // 標題、網址、日期
                URI base = URI.create(page.url());
                boolean rss = "RSS".equals(s.get("kind"));
                if (rss) {
                    for (FeedParser.Item it : FeedParser.parse(page.body())) {
                        String link;
                        try { link = base.resolve(SafeFetcher.ascii(it.link())).toString(); } catch (IllegalArgumentException e) { continue; }     // 相對網址以 feed 的位置為準
                        found.add(new String[]{it.title(), link, it.date() == null ? null : it.date().toString()});
                    }
                } else {
                    String filter = (String) s.get("link_filter");
                    for (HtmlTool.Link l : HtmlTool.links(page.body(), base)) {
                        URI u = URI.create(l.url());
                        if (!u.getHost().equalsIgnoreCase(base.getHost())) continue;              // 列表頁只收同一個網站的連結
                        if (filter != null && !l.url().contains(filter)) continue;
                        found.add(new String[]{l.text(), l.url(), null});
                    }
                }
                List<String> keywords = Arrays.stream(String.valueOf(s.get("keywords")).split(",")).map(String::trim).filter(k -> !k.isEmpty()).map(String::toLowerCase).toList();
                int max = Math.max(1, param("crawl_max_candidates", 50)), matched = 0, added = 0;
                for (String[] f : found) {
                    String title = HtmlTool.cut(HtmlTool.mask(f[0]), 300);            // 先遮再截：遮過的字可能比原來長一點
                    if (!keywords.isEmpty() && keywords.stream().noneMatch(title.toLowerCase()::contains)) continue;
                    String url;
                    try { url = fetcher.parse(f[1]).toString(); } catch (FetchException e) { continue; }          // 不是 http／https 的連結不收
                    matched++;
                    if (added >= max) continue;
                    String key = urlKey(url);
                    if (key.length() > 500 || knownCompetition(key)) continue;
                    added += db.exec("""
                            INSERT INTO competition_candidates (source_id, title, url, url_key, published_on, fetched_at)
                            VALUES (:s, :t, :u, :k, :d, :now) ON CONFLICT (url_key) DO NOTHING""",
                            "s", id, "t", title, "u", url, "k", key, "d", f[2] == null ? null : LocalDate.parse(f[2]), "now", now);
                }
                String msg = found.isEmpty() ? (rss ? "這個 RSS 目前沒有任何項目" : "列表頁上沒有讀到符合條件的連結（這一頁可能是用程式動態載入，這種頁面讀不到；或連結條件要調整）")
                        : "讀到 " + found.size() + " 筆，標題符合關鍵字 " + matched + " 筆，新增候選 " + added + " 筆";
                db.exec("UPDATE crawl_sources SET last_fetch_at = :t, last_ok_at = :t, last_status = 'OK', last_message = :m, fail_count = 0 WHERE id = :id", "t", now, "m", msg, "id", id);
                return new FetchResult(true, found.size(), matched, added, msg);
            } catch (FetchException e) {
                if (e.code.equals("SLOW_DOWN")) {                                // 對方要求放慢：不算失敗，也不算抓過，下一輪再試
                    db.exec("UPDATE crawl_sources SET last_status = 'SLOW_DOWN', last_message = :m WHERE id = :id", "m", HtmlTool.cut(e.getMessage(), 300), "id", id);
                    return new FetchResult(false, 0, 0, 0, e.getMessage());
                }
                return failed(id, (String) s.get("name"), Db.i(s.get("fail_count")), e.code, e.getMessage());
            } catch (RuntimeException e) {
                log.warn("比賽抓取：來源 {} 處理失敗：{}", id, e.toString());
                return failed(id, (String) s.get("name"), Db.i(s.get("fail_count")), "ERROR", "處理這個來源的內容時出錯");
            }
        }
    }

    /**
     * 記下失敗。兩種情況自動停用並通知管理員：對方明確拒絕（401／403／429，或 robots.txt 排除）→ 當場停用，不再去敲門；
     * 其他失敗（連不上、格式變了）→ 連續到上限才停用。
     */
    private FetchResult failed(int id, String name, int failsBefore, String code, String message) {
        int fails = failsBefore + 1, limit = Math.max(1, param("crawl_fail_limit", 3));
        boolean refused = code.equals("BLOCKED") || code.equals("ROBOTS"), stop = refused || fails >= limit;
        String msg = HtmlTool.cut(message + (refused ? "；對方不允許讀取，已自動停用這個來源" : stop ? "；連續失敗 " + fails + " 次，已自動停用" : ""), 300);
        db.exec("UPDATE crawl_sources SET last_fetch_at = :t, last_status = :s, last_message = :m, fail_count = :f" + (stop ? ", enabled = FALSE, " + AUTO_OFF : "") + " WHERE id = :id",
                "t", Db.ts(clock.instant()), "s", HtmlTool.cut(code, 20), "m", msg, "f", fails, "id", id);
        if (stop) {
            for (var a : db.list("SELECT id FROM users WHERE role = 'ADMIN' ORDER BY id"))
                notify.notify(Db.i(a.get("id")), "CRAWL_SOURCE", "比賽來源已自動停用", HtmlTool.cut("「" + name + "」" + (refused ? "被對方拒絕讀取" : "連續 " + fails + " 次抓取失敗") + "（" + message + "）。請到管理頁查看後再決定要不要重新啟用", 300), "/admin");
            notify.log(null, "crawl_source", id, "SOURCE_AUTO_DISABLED", null);
        }
        return new FetchResult(false, 0, 0, 0, msg);
    }

    /** 排程：開了自動抓取的來源，超過間隔就抓一次。總開關關著時什麼都不做 */
    public int autoFetchDue() {
        if (!switchedOn() || !fetcher.hasContact()) return 0;
        Instant due = clock.instant().minusSeconds(3600L * Math.max(1, param("crawl_auto_hours", 24)));
        int n = 0;
        for (var s : db.list("SELECT id, name FROM crawl_sources WHERE enabled AND auto_fetch AND (last_fetch_at IS NULL OR last_fetch_at <= :d) ORDER BY id", "d", Db.ts(due))) {
            FetchResult r = fetchSource(Db.i(s.get("id")));
            n++;
            if (r.ok() && r.added() > 0)
                for (var a : db.list("SELECT id FROM users WHERE role = 'ADMIN' ORDER BY id"))
                    notify.notify(Db.i(a.get("id")), "CRAWL_SOURCE", "有新的比賽候選", HtmlTool.cut("「" + s.get("name") + "」自動抓取新增 " + r.added() + " 筆候選，請到管理頁決定要不要轉成草稿", 300), "/admin");
        }
        return n;
    }

    static String urlKey(String url) {
        String s = url.trim();
        int hash = s.indexOf('#');
        if (hash >= 0) s = s.substring(0, hash);
        return s.replaceAll("/+$", "").toLowerCase(Locale.ROOT);
    }

    /** 這個網址是不是已經在競賽資料庫裡（官方網址或資料來源網址） */
    private boolean knownCompetition(String key) {
        return db.count("""
                SELECT count(*) FROM competitions
                WHERE lower(regexp_replace(split_part(coalesce(url, ''), '#', 1), '/+$', '')) = :k OR lower(regexp_replace(split_part(coalesce(source_url, ''), '#', 1), '/+$', '')) = :k""", "k", key) > 0;
    }

    // ======================= 候選清單 =======================
    public List<Map<String, Object>> candidates(String status) {
        String st = status == null || status.isBlank() ? "NEW" : status.toUpperCase(Locale.ROOT);
        if (!Set.of("NEW", "DRAFTED", "SKIPPED", "ALL").contains(st)) throw ApiException.badRequest("status 只能是 NEW、DRAFTED、SKIPPED 或 ALL");
        return db.list("""
                SELECT c.id, c.title, c.url, c.published_on "publishedOn", c.status, c.competition_id "competitionId", c.fetched_at "fetchedAt", s.id "sourceId", s.name "sourceName", s.category
                FROM competition_candidates c JOIN crawl_sources s ON s.id = c.source_id
                WHERE (:st = 'ALL' OR c.status = :st) ORDER BY c.fetched_at DESC, c.id LIMIT 200""", "st", st);       // 同一次抓到的照來源上的順序
    }

    public record CandidateIn(String status, Integer competitionId) {}

    /** 略過、放回，或在人工表單存檔後記下它變成哪一筆比賽 */
    public Map<String, Object> updateCandidate(int id, CandidateIn in, int adminId) {
        db.required("SELECT id FROM competition_candidates WHERE id = :id", "找不到這筆候選", "id", id);
        String st = in == null || in.status() == null ? "" : in.status();
        if (!Set.of("NEW", "DRAFTED", "SKIPPED").contains(st)) throw ApiException.badRequest("status 只能是 NEW、DRAFTED 或 SKIPPED");
        Integer comp = "DRAFTED".equals(st) ? in.competitionId() : null;
        if ("DRAFTED".equals(st) && (comp == null || db.count("SELECT count(*) FROM competitions WHERE id = :c", "c", comp) == 0)) throw ApiException.badRequest("要指出它變成哪一筆比賽");
        db.exec("UPDATE competition_candidates SET status = :s, competition_id = :c, decided_at = :t, decided_by = :by WHERE id = :id",
                "s", st, "c", comp, "t", Db.ts(clock.instant()), "by", adminId, "id", id);
        notify.log(adminId, "crawl_candidate", id, "CANDIDATE_" + st, null);
        return db.required("SELECT id, status, competition_id \"competitionId\" FROM competition_candidates WHERE id = :id", "找不到這筆候選", "id", id);
    }

    /** 「轉成草稿」：這時才去讀那一頁。AI 開著就擷取成未上架的草稿；AI 關著就把標題與連結帶進人工表單 */
    public Map<String, Object> draftCandidate(int id, int adminId) {
        requireOn();
        var c = db.required("""
                SELECT c.title, c.url, c.status, c.published_on, s.attribution FROM competition_candidates c JOIN crawl_sources s ON s.id = c.source_id WHERE c.id = :id""", "找不到這筆候選", "id", id);
        if (!"NEW".equals(c.get("status"))) throw ApiException.conflict("INVALID_STATE", "這筆候選已經處理過了");
        LocalDate published = c.get("published_on") == null ? null : LocalDate.parse(String.valueOf(c.get("published_on")).substring(0, 10));
        Map<String, Object> out = readAndDraft((String) c.get("url"), (String) c.get("title"), attribution((String) c.get("attribution"), published, LocalDate.now(clock)), adminId);
        out.put("publishedOn", published == null ? null : published.toString());           // 公告日：比賽表單沒有這一欄，放在提示裡給管理員對照
        if ("DRAFT".equals(out.get("mode"))) {
            @SuppressWarnings("unchecked") int comp = (int) ((Map<String, Object>) out.get("competition")).get("id");
            db.exec("UPDATE competition_candidates SET status = 'DRAFTED', competition_id = :c, decided_at = :t, decided_by = :by WHERE id = :id",
                    "c", comp, "t", Db.ts(clock.instant()), "by", adminId, "id", id);
            notify.log(adminId, "crawl_candidate", id, "CANDIDATE_DRAFTED", null);
        }
        out.put("candidateId", id);
        return out;
    }

    // ======================= 貼網址：只讀這一頁 =======================
    public record PasteIn(String url) {}

    public Map<String, Object> paste(PasteIn in, int adminId) {
        requireOn();
        String url;
        try { url = fetcher.parse(in == null ? null : in.url()).toString(); } catch (FetchException e) { throw ApiException.badRequest(e.getMessage()); }
        if (knownCompetition(urlKey(url))) throw ApiException.conflict("DUPLICATE", "競賽資料庫裡已經有這個網址的比賽");
        Map<String, Object> out = readAndDraft(url, null, null, adminId);
        // 這個網址剛好也在候選清單裡：草稿建好就一起標成已轉草稿；還要人工填表的，把候選編號帶回去，存檔後再標
        var cand = db.one("SELECT id FROM competition_candidates WHERE url_key IN (:a, :b) AND status = 'NEW' ORDER BY id LIMIT 1", "a", urlKey(url), "b", urlKey((String) out.get("url")));
        if (cand != null) {
            int cid = Db.i(cand.get("id"));
            if ("DRAFT".equals(out.get("mode"))) {
                @SuppressWarnings("unchecked") int comp = (int) ((Map<String, Object>) out.get("competition")).get("id");
                db.exec("UPDATE competition_candidates SET status = 'DRAFTED', competition_id = :c, decided_at = :t, decided_by = :by WHERE id = :id",
                        "c", comp, "t", Db.ts(clock.instant()), "by", adminId, "id", cid);
            }
            out.put("candidateId", cid);
        }
        notify.log(adminId, "crawl", null, "PASTE_URL", "{\"host\":\"" + URI.create(url).getHost().replace("\"", "") + "\",\"mode\":\"" + out.get("mode") + "\"}");
        return out;
    }

    private Map<String, Object> readAndDraft(String url, String knownTitle, String attribution, int adminId) {
        SafeFetcher.Page page;
        synchronized (lock) {
            try { page = fetcher.get(url); }
            catch (FetchException e) { throw new ApiException(e.code.equals("NO_CONTACT") ? 409 : 502, e.code, e.getMessage()); }
        }
        String title = HtmlTool.title(page.body()), text = HtmlTool.text(page.body());
        if (title.isBlank()) title = knownTitle == null ? "" : knownTitle;
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("url", page.url());
        out.put("excerpt", HtmlTool.cut(text, EXCERPT));                       // 只回給管理員對照用，不存
        boolean enough = text.length() >= 80;
        String aiProblem = null;
        if (claude.enabled() && enough) {
            try {
                Map<String, Object> saved = extract.draftCompetition((title.isBlank() || text.startsWith(title) ? "" : title + "\n") + HtmlTool.cut(text, AI_TEXT), page.url(), adminId);
                int comp = (int) saved.get("id");
                if (attribution != null) db.exec("UPDATE competitions SET attribution = :a WHERE id = :c", "a", attribution, "c", comp);
                out.put("mode", "DRAFT"); out.put("competition", catalog.view(catalog.competition(comp)));
                return out;
            } catch (ApiException e) {
                // AI 這一次沒有整理出來：改成帶進人工表單。其他錯誤（例如已有同名的比賽）照實回報
                if (e.code.equals("NO_SKILLS")) aiProblem = "AI 沒有從這一頁對到任何技能";
                else if (e.code.equals("LLM_ERROR")) aiProblem = "AI 這一次沒有回應成功";
                else if (e.code.equals("LLM_DISABLED")) aiProblem = "AI 功能沒有開";
                else if (e.status == 400) aiProblem = "AI 整理出來的內容不完整（" + e.getMessage() + "）";
                else throw e;
            }
        }
        Map<String, Object> prefill = new LinkedHashMap<>();
        prefill.put("name", HtmlTool.cut(knownTitle != null && !knownTitle.isBlank() ? knownTitle : title, 160));
        prefill.put("url", page.url()); prefill.put("sourceUrl", page.url()); prefill.put("attribution", attribution);
        out.put("mode", "PREFILL"); out.put("prefill", prefill);
        out.put("reason", !enough ? "這一頁讀不到足夠的文字（可能是用程式動態載入，或內容放在附件裡）"
                : aiProblem != null ? aiProblem : claude.hasKey() ? "AI 功能沒有開" : "伺服器沒有設定 AI 的金鑰");
        return out;
    }
}
