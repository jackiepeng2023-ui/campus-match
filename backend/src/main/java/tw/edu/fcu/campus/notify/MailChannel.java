package tw.edu.fcu.campus.notify;

import jakarta.annotation.PreDestroy;
import jakarta.mail.internet.InternetAddress;
import jakarta.mail.internet.MimeMessage;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.mail.javamail.JavaMailSenderImpl;
import org.springframework.mail.javamail.MimeMessageHelper;
import org.springframework.stereotype.Component;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.common.Messages;

import java.net.InetAddress;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.regex.Pattern;

/**
 * Email 通知（D93）：站內通知之外的第二個通道，和 iOS 推播送的是同一批通知。
 * <ul>
 * <li>沒有設定 APP_MAIL_HOST 就不寄，站內通知不受影響。</li>
 * <li>一律在資料庫交易提交之後、由背景的單一執行緒寄出：請求不會等 SMTP；寄信失敗只記錄，不影響原本的操作，也不重寄。</li>
 * <li>新訊息只寄「你有新訊息」，不放訊息內容；同一個人的同一個對話，在間隔內只寄一封。</li>
 * <li>示範帳號的信箱是 example.edu，不是真的信箱：除非寄信主機是本機（測試用的收信替身，或展示用的本機收信工具），否則不寄。</li>
 * </ul>
 * 紀錄裡不寫收件人的信箱，只寫使用者編號。
 */
@Component
public class MailChannel {
    private static final Logger log = LoggerFactory.getLogger(MailChannel.class);
    /** 不是真的信箱：示範帳號用的 example.edu，以及其他範例、測試用的網域（含它們底下的子網域） */
    private static final Pattern PLACEHOLDER = Pattern.compile("(?i)^.*@([^@]+\\.)?(example\\.(com|org|net|edu)|test|example|invalid|localhost)$");
    private static final Pattern ADDRESS = Pattern.compile("[\\w.+-]+@[\\w.-]+");
    static final String FOOTER = """
            ——
            這封信是 Fomo鬆 的系統通知，請不要直接回覆。
            「隊伍動態」與「新訊息」的通知可以在「個人管理中心 › 帳號設定」關掉；申請、邀請與報名截止提醒固定會通知。""";

    public record Mail(String subject, String text) {}

    private final Db db;
    /** 英文字典（D114）。用欄位注入：建構子的參數都是寄信設定，測試裡自己建這個類別時不用多給一個 */
    @Autowired(required = false) private Messages messages;
    private final JavaMailSenderImpl sender;                     // SMTP 寄法；沒有設定寄信主機或改用 Azure 時是 null
    private final AcsEmail acs;                                   // Azure Communication Services 的 REST 寄法（APP_MAIL_ACS_CONNECTION_STRING）；沒設定時是 null
    private final InternetAddress from;
    private final String baseUrl;
    private final boolean loopback;
    private final int gapMinutes;
    private final Map<String, Long> lastMessageMail = new ConcurrentHashMap<>();   // 「使用者:對話」→ 上一封提醒信的時間（真實時間，毫秒）
    private final AtomicInteger sent = new AtomicInteger(), failed = new AtomicInteger(), dropped = new AtomicInteger();
    private final ThreadPoolExecutor pool = new ThreadPoolExecutor(1, 1, 0L, TimeUnit.MILLISECONDS, new ArrayBlockingQueue<>(500),
            r -> { Thread t = new Thread(r, "mail"); t.setDaemon(true); return t; },
            (r, e) -> { dropped.incrementAndGet(); log.warn("寄信佇列已滿，這一封沒有寄出"); });

    /** 只用 SMTP 的寫法（測試用） */
    MailChannel(Db db, String host, int port, String username, String password, String from, boolean starttls, boolean ssl, int gapMinutes, String baseUrl) {
        this(db, host, port, username, password, from, starttls, ssl, gapMinutes, baseUrl, "");
    }

    @Autowired
    public MailChannel(Db db, @Value("${app.mail.host:}") String host, @Value("${app.mail.port:587}") int port,
                       @Value("${app.mail.username:}") String username, @Value("${app.mail.password:}") String password,
                       @Value("${app.mail.from:}") String from, @Value("${app.mail.starttls:true}") boolean starttls, @Value("${app.mail.ssl:false}") boolean ssl,
                       @Value("${app.mail.message-gap-minutes:30}") int gapMinutes, @Value("${app.base-url:}") String baseUrl,
                       @Value("${app.mail.acs-connection-string:}") String acsConnectionString) {
        this.db = db;
        this.baseUrl = baseUrl == null ? "" : baseUrl.strip().replaceAll("/+$", "");
        this.gapMinutes = Math.max(0, gapMinutes);
        if (acsConnectionString != null && !acsConnectionString.isBlank()) {
            this.sender = null;
            this.acs = AcsEmail.parse(acsConnectionString);
            if (from == null || from.isBlank())
                throw new IllegalStateException("用 Azure 寄信時要設定 APP_MAIL_FROM（通訊服務連結的網域上的地址，例如 DoNotReply@xxxx.azurecomm.net）");      // i18n:skip 啟動時的設定錯誤
            this.from = sender(from, null, acs.host());
            this.loopback = acs.local();
            log.info("Email 通知：由 Azure Communication Services（{}）寄出{}", acs.host(),
                    this.baseUrl.isEmpty() ? "；沒有設定 APP_BASE_URL，信裡不放連結" : "");
            if (host != null && !host.isBlank()) log.warn("Email 通知：同時設定了 APP_MAIL_HOST 與 APP_MAIL_ACS_CONNECTION_STRING，用後者，不走 SMTP");
            return;
        }
        this.acs = null;
        if (host == null || host.isBlank()) {
            this.sender = null; this.from = null; this.loopback = false;
            log.info("Email 通知：沒有設定 APP_MAIL_HOST，不寄信；通知只出現在站內（與已登記裝置的推播）");
            return;
        }
        JavaMailSenderImpl s = new JavaMailSenderImpl();
        s.setHost(host.strip()); s.setPort(port); s.setDefaultEncoding("UTF-8");
        boolean auth = username != null && !username.isBlank();
        if (auth) { s.setUsername(username); s.setPassword(password); }
        var p = s.getJavaMailProperties();
        p.put("mail.smtp.auth", String.valueOf(auth));
        p.put("mail.smtp.starttls.enable", String.valueOf(starttls && !ssl));
        p.put("mail.smtp.starttls.required", String.valueOf(starttls && !ssl));      // 要求加密時，對方不支援就不寄，不會退回明文
        p.put("mail.smtp.ssl.enable", String.valueOf(ssl));
        p.put("mail.smtp.connectiontimeout", "5000"); p.put("mail.smtp.timeout", "10000"); p.put("mail.smtp.writetimeout", "10000");
        this.sender = s;
        this.from = sender(from, auth ? username : null, host.strip());
        this.loopback = isLoopback(host.strip());
        log.info("Email 通知：由 {}:{} 寄出（{}）{}", host.strip(), port, ssl ? "SSL" : starttls ? "STARTTLS" : "不加密",
                this.baseUrl.isEmpty() ? "；沒有設定 APP_BASE_URL，信裡不放連結" : "");
        if (!ssl && !starttls && !loopback)
            log.warn("Email 通知：寄信主機不是本機，卻關掉了加密（APP_MAIL_STARTTLS=false 且 APP_MAIL_SSL=false）；信的內容{}會以明文傳送", auth ? "與寄信帳號的密碼" : "");
    }

    /** 寄件人：APP_MAIL_FROM（可以寫成「名稱 &lt;信箱&gt;」）；沒填就用登入帳號，再沒有就用 no-reply@寄信主機 */
    static InternetAddress sender(String from, String username, String host) {
        try {
            if (from != null && !from.isBlank()) {
                InternetAddress a = InternetAddress.parse(from.strip(), false)[0];
                if (a.getAddress() == null || !a.getAddress().matches("[^@\\s]+@[^@\\s]+")) throw new IllegalArgumentException("沒有 @ 與網域");      // i18n:skip 啟動時的設定錯誤
                a.validate();
                return a.getPersonal() == null ? new InternetAddress(a.getAddress(), "Fomo鬆", "UTF-8") : new InternetAddress(a.getAddress(), a.getPersonal(), "UTF-8");
            }
            return new InternetAddress(username != null && username.contains("@") ? username : "no-reply@" + host, "Fomo鬆", "UTF-8");
        } catch (Exception e) { throw new IllegalStateException("APP_MAIL_FROM 的格式不正確：請寫成 信箱 或 名稱 <信箱>", e); }      // i18n:skip 啟動時的設定錯誤
    }

    private static boolean isLoopback(String host) {
        try { return InetAddress.getByName(host).isLoopbackAddress(); } catch (Exception e) { return false; }
    }

    public boolean enabled() { return sender != null || acs != null; }
    public int messageGapMinutes() { return gapMinutes; }

    /** 給管理員看的狀態：這次啟動以來寄出、失敗、因佇列已滿而放棄的封數，以及還沒寄完的封數（排隊中加上正在寄的那一封）。不含收件人。 */
    public Map<String, Object> status() {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("enabled", enabled()); m.put("transport", acs != null ? "azure" : sender != null ? "smtp" : null); m.put("sent", sent.get()); m.put("failed", failed.get()); m.put("dropped", dropped.get());
        m.put("queued", pool.getQueue().size() + pool.getActiveCount());
        m.put("linksInMail", !baseUrl.isEmpty()); m.put("messageGapMinutes", gapMinutes);
        m.put("demoAddresses", loopback);                    // 寄信主機是本機（收信替身、本機的收信工具）時，示範帳號的信也會寄
        return m;
    }

    /** 這個帳號現在會不會收到通知信：有設定寄信主機、帳號還在、信箱不是示範或測試用的（寄信主機是本機時，示範帳號也算會收到） */
    public boolean reaches(int userId) {
        if (!enabled()) return false;
        try { return recipient(userId) != null; } catch (RuntimeException e) { return false; }
    }

    /** 示範資料重置之後：使用者與對話的編號會重新發，新訊息提醒信的間隔紀錄跟著清掉 */
    public void reset() { lastMessageMail.clear(); }

    /** 一則站內通知的信。在交易提交之後呼叫；這裡出任何錯都只記錄，不往外丟。 */
    public void notification(int userId, String title, String body, String link) {
        if (!enabled()) return;
        try {
            var to = recipient(userId);
            if (to != null) enqueue(userId, to.email(), compose(to.name(), title, body, link, baseUrl, english(to)));
        } catch (RuntimeException e) { failed(userId, e); }
    }

    /** 新訊息的提醒信：不放訊息內容；同一個對話在間隔內只寄一封。這裡出任何錯都只記錄，不往外丟。 */
    public void newMessage(int userId, int conversationId) {
        if (!enabled()) return;
        try {
            var to = recipient(userId);
            if (to != null && allow(userId, conversationId, System.currentTimeMillis())) enqueue(userId, to.email(), composeMessage(to.name(), conversationId, baseUrl, gapMinutes, english(to)));
        } catch (RuntimeException e) { failed(userId, e); }
    }

    /** 信箱驗證（FR-01）要不要開：有寄信主機，也設定了網址（信裡要放驗證連結）。兩個都有才要求新帳號驗證信箱 */
    public boolean canVerify() { return enabled() && !baseUrl.isEmpty(); }

    /**
     * 信箱驗證信：不受通知開關影響。回傳有沒有排進寄信佇列（已去識別化、信箱是示範或測試用的而寄信主機不是本機時不寄）。
     * 可以在交易裡呼叫：真正寄出是在背景執行緒，但呼叫端要確定驗證代碼已經寫進資料庫（見 EmailVerification）。
     */
    public boolean verification(int userId, String token, int hours) {
        if (!canVerify()) return false;
        try {
            var to = recipient(userId);
            if (to == null) return false;
            enqueue(userId, to.email(), composeVerification(to.name(), url(baseUrl, "/verify?token=" + token), hours, english(to)));
            return true;
        } catch (RuntimeException e) { failed(userId, e); return false; }
    }

    static Mail composeVerification(String name, String url, int hours, Messages en) {
        if (en != null) return new Mail("[Fomo鬆] " + en.fmt("請驗證你的信箱"), en.fmt("{0} 你好：", name) + "\n\n"
                + en.fmt("請點下面的連結完成信箱驗證（{0} 小時內有效）：", hours) + "\n" + url + "\n\n"
                + en.fmt("驗證之後才能申請加入隊伍、邀請同學與傳訊息。如果你沒有註冊 Fomo鬆，請忽略這封信。") + "\n\n——\n"
                + en.fmt("這封信是 Fomo鬆 的系統通知，請不要直接回覆。") + "\n");
        // i18n:off 中文版的信
        return new Mail("[Fomo鬆] 請驗證你的信箱", name + " 你好：\n\n請點下面的連結完成信箱驗證（" + hours + " 小時內有效）：\n" + url + "\n\n"
                + "驗證之後才能申請加入隊伍、邀請同學與傳訊息。如果你沒有註冊 Fomo鬆，請忽略這封信。\n\n——\n這封信是 Fomo鬆 的系統通知，請不要直接回覆。\n");
    }

    // i18n:on

    private void failed(int userId, Exception e) {
        failed.incrementAndGet();
        log.warn("通知信寄送失敗（使用者 {}）：{}", userId, ADDRESS.matcher(String.valueOf(e.getMessage())).replaceAll("…").lines().findFirst().orElse(""));
    }

    /** 收件人的語言是英文時回傳英文字典，否則 null（寫中文） */
    private Messages english(Recipient to) { return Messages.english(to.locale()) ? messages : null; }      // messages 是 null（測試）時一樣寫中文

    private record Recipient(String name, String email, String locale) {}

    /** 已去識別化、沒有信箱，或信箱不是真的信箱（示範帳號）而寄信主機不是本機時回傳 null */
    private Recipient recipient(int userId) {
        var u = db.one("SELECT name, email, locale FROM users WHERE id = :u AND deidentified_at IS NULL", "u", userId);
        if (u == null || u.get("email") == null) return null;
        String email = ((String) u.get("email")).strip();
        if (email.isEmpty() || (!loopback && placeholder(email))) return null;
        return new Recipient((String) u.get("name"), email, (String) u.get("locale"));
    }

    static boolean placeholder(String email) { return PLACEHOLDER.matcher(email).matches(); }

    /** 同一個人的同一個對話，距離上一封提醒信不到間隔就不寄（用真實時間，不跟示範時鐘走） */
    boolean allow(int userId, int conversationId, long now) {
        long gap = Duration.ofMinutes(gapMinutes).toMillis();
        if (gap == 0) return true;
        boolean[] ok = {false};
        lastMessageMail.compute(userId + ":" + conversationId, (k, last) -> {
            if (last == null || now - last >= gap) { ok[0] = true; return now; }
            return last;
        });
        if (lastMessageMail.size() > 5000) lastMessageMail.values().removeIf(t -> now - t >= gap);
        return ok[0];
    }

    static String url(String baseUrl, String link) { return baseUrl == null || baseUrl.isBlank() || link == null ? null : baseUrl.replaceAll("/+$", "") + "/#" + link; }

    static Mail compose(String name, String title, String body, String link, String baseUrl) { return compose(name, title, body, link, baseUrl, null); }

    /** en 不是 null 時寫英文：通知的標題與內文在資料庫裡是中文，用字典換成英文；字典裡沒有的句子原樣留著 */
    static Mail compose(String name, String title, String body, String link, String baseUrl, Messages en) {
        String url = url(baseUrl, link);
        if (en != null) {
            String t = en.show(title);
            return new Mail("[Fomo鬆] " + t.replaceAll("[\\r\\n]+", " "), en.fmt("{0} 你好：", name) + "\n\n" + t + (body == null || body.isBlank() ? "" : "\n" + en.show(body)) + "\n\n"
                    + (url == null ? en.fmt("請登入 Fomo鬆，到右上角的通知中心查看。") : en.fmt("到 Fomo鬆 查看：{0}", url)) + "\n\n" + en.fmt(FOOTER) + "\n");
        }
        // i18n:off 中文版的信（英文版在上面，用整句的句型）
        return new Mail("[Fomo鬆] " + title.replaceAll("[\\r\\n]+", " "), name + " 你好：\n\n" + title + (body == null || body.isBlank() ? "" : "\n" + body) + "\n\n"
                + (url == null ? "請登入 Fomo鬆，到右上角的通知中心查看。" : "到 Fomo鬆 查看：" + url) + "\n\n" + FOOTER + "\n");
    }

    // i18n:on

    static Mail composeMessage(String name, int conversationId, String baseUrl, int gapMinutes) { return composeMessage(name, conversationId, baseUrl, gapMinutes, null); }

    static Mail composeMessage(String name, int conversationId, String baseUrl, int gapMinutes, Messages en) {
        String url = url(baseUrl, "/messages/" + conversationId);
        if (en != null) return new Mail("[Fomo鬆] " + en.fmt("你有新訊息"), en.fmt("{0} 你好：", name) + "\n\n" + en.fmt("你在 Fomo鬆 有新訊息。信裡不放訊息內容。") + "\n\n"
                + (url == null ? en.fmt("請登入 Fomo鬆，到「訊息」查看。") : en.fmt("到 Fomo鬆 查看：{0}", url)) + "\n\n"
                + (gapMinutes > 0 ? en.fmt("同一個對話 {0} 分鐘內只會寄一封提醒。", gapMinutes) + "\n\n" : "") + en.fmt(FOOTER) + "\n");
        // i18n:off 中文版的信
        return new Mail("[Fomo鬆] 你有新訊息", name + " 你好：\n\n你在 Fomo鬆 有新訊息。信裡不放訊息內容。\n\n"
                + (url == null ? "請登入 Fomo鬆，到「訊息」查看。" : "到 Fomo鬆 查看：" + url) + "\n\n"
                + (gapMinutes > 0 ? "同一個對話 " + gapMinutes + " 分鐘內只會寄一封提醒。\n\n" : "") + FOOTER + "\n");
    }

    // i18n:on

    private void enqueue(int userId, String to, Mail m) {
        pool.execute(() -> {
            try {
                if (acs != null) { acs.send(from.getAddress(), to, m); sent.incrementAndGet(); return; }
                MimeMessage msg = sender.createMimeMessage();
                MimeMessageHelper h = new MimeMessageHelper(msg, false, "UTF-8");
                h.setFrom(from); h.setTo(to); h.setSubject(m.subject()); h.setText(m.text(), false);
                msg.setHeader("Auto-Submitted", "auto-generated");          // RFC 3834：系統自動產生的信，對方的自動回覆不要回
                msg.setHeader("X-Auto-Response-Suppress", "All");
                sender.send(msg);
                sent.incrementAndGet();
            } catch (Exception e) { failed(userId, e); }
        });
    }

    @PreDestroy
    void stop() {
        pool.shutdown();
        try { if (!pool.awaitTermination(5, TimeUnit.SECONDS)) pool.shutdownNow(); } catch (InterruptedException e) { pool.shutdownNow(); Thread.currentThread().interrupt(); }
    }
}
