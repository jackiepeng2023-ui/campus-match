package tw.edu.fcu.campus.notify;

import com.fasterxml.jackson.databind.ObjectMapper;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.net.InetAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.function.Supplier;

/**
 * 用 Azure Communication Services Email 的 REST API 寄信（D93 的第二種寄法）。
 * <p>用通訊服務的連線字串（endpoint 與 accesskey）簽 HMAC-SHA256，不需要 Entra 應用程式：學校的租用戶不讓學生註冊應用程式時，SMTP 登入做不到，改走這裡。
 * <ul>
 * <li>簽章依 Microsoft 文件〈Sign an HTTP request〉：要簽的字串是「POST\n路徑與查詢\nx-ms-date;host;x-ms-content-sha256」，金鑰先 Base64 解碼。</li>
 * <li>寄件人只能是通訊服務連結的網域上的地址（例如 DoNotReply@xxxx.azurecomm.net）；顯示名稱要在 Azure 那邊的寄件人設定改，API 不收。</li>
 * <li>回 202 表示對方收下排程；之後退信不會回到這裡。</li>
 * <li>金鑰只在記憶體；錯誤訊息只帶狀態碼與錯誤代碼，不帶金鑰與收件人。</li>
 * </ul>
 */
final class AcsEmail {
    static final String API_VERSION = "2023-03-31";
    private static final DateTimeFormatter HTTP_DATE = DateTimeFormatter.ofPattern("EEE, dd MMM yyyy HH:mm:ss 'GMT'", Locale.US).withZone(ZoneOffset.UTC);
    private static final ObjectMapper JSON = new ObjectMapper();

    private final URI endpoint;          // https://名稱.區域.communication.azure.com（結尾沒有斜線）
    private final byte[] key;
    private final HttpClient http;
    Supplier<Instant> now = Instant::now;

    private AcsEmail(URI endpoint, byte[] key) {
        this.endpoint = endpoint; this.key = key;
        this.http = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).connectTimeout(Duration.ofSeconds(5)).build();
    }

    /** 解析連線字串「endpoint=https://…/;accesskey=…」（不分大小寫、順序不拘）。格式不對時丟出的訊息不含金鑰。 */
    static AcsEmail parse(String connectionString) {
        String ep = null, ak = null;
        for (String part : connectionString.strip().split(";")) {
            int i = part.indexOf('=');
            if (i <= 0) continue;
            String k = part.substring(0, i).strip().toLowerCase(Locale.ROOT), v = part.substring(i + 1).strip();
            if (k.equals("endpoint")) ep = v;
            else if (k.equals("accesskey")) ak = v;
        }
        if (ep == null || ep.isEmpty() || ak == null || ak.isEmpty())
            throw new IllegalStateException("APP_MAIL_ACS_CONNECTION_STRING 要寫成 endpoint=https://…/;accesskey=…（Azure 通訊服務 → 金鑰 → 連接字串）");      // i18n:skip 啟動時的設定錯誤
        URI uri;
        byte[] key;
        try {
            uri = URI.create(ep.replaceAll("/+$", ""));
            key = Base64.getDecoder().decode(ak);
        } catch (IllegalArgumentException e) {
            throw new IllegalStateException("APP_MAIL_ACS_CONNECTION_STRING 的 endpoint 或 accesskey 格式不正確");      // i18n:skip 啟動時的設定錯誤
        }
        if (uri.getHost() == null || !("https".equals(uri.getScheme()) || ("http".equals(uri.getScheme()) && loopback(uri.getHost()))))
            throw new IllegalStateException("APP_MAIL_ACS_CONNECTION_STRING 的 endpoint 要是 https 網址（只有本機測試可以用 http）");      // i18n:skip 啟動時的設定錯誤
        return new AcsEmail(uri, key);
    }

    String host() { return endpoint.getHost(); }
    boolean local() { return loopback(endpoint.getHost()); }

    private static boolean loopback(String host) {
        try { return InetAddress.getByName(host).isLoopbackAddress(); } catch (Exception e) { return false; }
    }

    /** 寄一封純文字信；對方沒回 202 就丟 IOException（訊息只有狀態碼與錯誤代碼） */
    void send(String from, String to, MailChannel.Mail m) throws Exception {
        HttpResponse<String> r = http.send(request(body(from, to, m), now.get()), HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
        if (r.statusCode() != 202) {
            String code = r.headers().firstValue("x-ms-error-code").orElse("");
            if (code.isEmpty()) {
                try { code = JSON.readTree(r.body()).path("error").path("code").asText(""); } catch (Exception ignored) { /* 回應不是 JSON */ }
            }
            throw new java.io.IOException("Azure 寄信服務回應 " + r.statusCode() + (code.isEmpty() ? "" : "（" + code + "）"));      // i18n:skip 只寫進紀錄
        }
    }

    static String body(String from, String to, MailChannel.Mail m) throws Exception {
        Map<String, Object> b = new LinkedHashMap<>();
        b.put("senderAddress", from);
        b.put("content", Map.of("subject", m.subject(), "plainText", m.text()));
        b.put("recipients", Map.of("to", List.of(Map.of("address", to))));
        b.put("userEngagementTrackingDisabled", true);           // 不追蹤開信與點連結
        return JSON.writeValueAsString(b);
    }

    /** 簽好章的請求（host 由 HttpClient 依網址帶上，和簽進去的一樣） */
    HttpRequest request(String body, Instant at) throws Exception {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        String pathAndQuery = "/emails:send?api-version=" + API_VERSION;
        String date = HTTP_DATE.format(at);
        String hash = Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-256").digest(bytes));
        String host = endpoint.getPort() == -1 ? endpoint.getHost() : endpoint.getHost() + ":" + endpoint.getPort();
        return HttpRequest.newBuilder(URI.create(endpoint + pathAndQuery))
                .timeout(Duration.ofSeconds(15))
                .header("Content-Type", "application/json")
                .header("x-ms-date", date)
                .header("x-ms-content-sha256", hash)
                .header("Authorization", "HMAC-SHA256 SignedHeaders=x-ms-date;host;x-ms-content-sha256&Signature=" + sign(key, stringToSign(pathAndQuery, date, host, hash)))
                .POST(HttpRequest.BodyPublishers.ofByteArray(bytes))
                .build();
    }

    static String stringToSign(String pathAndQuery, String date, String host, String contentHash) {
        return "POST\n" + pathAndQuery + "\n" + date + ";" + host + ";" + contentHash;
    }

    static String sign(byte[] key, String stringToSign) throws Exception {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(key, "HmacSHA256"));
        return Base64.getEncoder().encodeToString(mac.doFinal(stringToSign.getBytes(StandardCharsets.UTF_8)));
    }
}
