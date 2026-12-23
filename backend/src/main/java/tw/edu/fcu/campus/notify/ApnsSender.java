package tw.edu.fcu.campus.notify;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.math.BigInteger;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.PrivateKey;
import java.security.Signature;
import java.security.spec.PKCS8EncodedKeySpec;
import java.time.Duration;
import java.util.Arrays;
import java.util.Base64;

/**
 * APNs 推播（D44）：以 .p8 金鑰產生 ES256 JWT，走 HTTP/2 直接呼叫 Apple，不需第三方套件。
 * 未設定金鑰時只記錄 log，站內通知不受影響。
 * 金鑰兩種給法：APNS_KEY_PATH（.p8 檔案路徑，Docker／本機用）或 APNS_KEY（.p8 的內容，Azure App Service 這種只能設設定值的主機用）；兩個都有時用 APNS_KEY。
 */
@Component
public class ApnsSender {
    private static final Logger log = LoggerFactory.getLogger(ApnsSender.class);
    private final String keyPath, keyContent, keyId, teamId, bundleId;
    private final boolean sandbox;
    private static final ObjectMapper JSON = new ObjectMapper();
    private PrivateKey key;
    private String cachedJwt;
    private long jwtIssuedAt;
    private final HttpClient http = HttpClient.newBuilder().version(HttpClient.Version.HTTP_2).connectTimeout(Duration.ofSeconds(10)).build();

    @Autowired
    public ApnsSender(@Value("${apns.key-path}") String keyPath, @Value("${apns.key:}") String keyContent,
                      @Value("${apns.key-id}") String keyId, @Value("${apns.team-id}") String teamId,
                      @Value("${apns.bundle-id}") String bundleId, @Value("${apns.sandbox}") boolean sandbox) {
        this.keyPath = keyPath == null ? "" : keyPath; this.keyContent = keyContent == null ? "" : keyContent;
        this.keyId = keyId; this.teamId = teamId; this.bundleId = bundleId; this.sandbox = sandbox;
    }

    /** 只給金鑰檔案路徑（測試與舊的設定方式） */
    public ApnsSender(String keyPath, String keyId, String teamId, String bundleId, boolean sandbox) {
        this(keyPath, "", keyId, teamId, bundleId, sandbox);
    }

    public boolean configured() {
        return (!keyPath.isBlank() || !keyContent.isBlank()) && keyId != null && !keyId.isBlank() && teamId != null && !teamId.isBlank();
    }

    public void send(String deviceToken, String title, String body, String link) {
        if (!configured()) { log.debug("APNs 未設定，略過推播：{} / {}", title, body); return; }
        try { post(request(deviceToken, title, body, link)); } catch (Exception e) { log.warn("APNs 發送失敗：{}", e.toString()); }
    }

    /** 組出送給 Apple 的請求。內容用 JSON 函式庫組，通知文字裡有引號、換行或其他控制字元都不會變成壞掉的 JSON */
    HttpRequest request(String deviceToken, String title, String body, String link) throws Exception {
        ObjectNode payload = JSON.createObjectNode();
        ObjectNode aps = payload.putObject("aps");
        aps.putObject("alert").put("title", title).put("body", body);
        aps.put("sound", "default");
        payload.put("link", link == null ? "" : link);
        return HttpRequest.newBuilder(URI.create((sandbox ? "https://api.sandbox.push.apple.com" : "https://api.push.apple.com") + "/3/device/" + deviceToken))
                .timeout(Duration.ofSeconds(20)).header("authorization", "bearer " + jwt())
                .header("apns-topic", bundleId).header("apns-push-type", "alert").header("apns-priority", "10")
                .POST(HttpRequest.BodyPublishers.ofString(JSON.writeValueAsString(payload), StandardCharsets.UTF_8)).build();
    }

    /** 真正送出；測試換成替身，不會連到 Apple */
    void post(HttpRequest req) throws Exception {
        HttpResponse<String> res = http.send(req, HttpResponse.BodyHandlers.ofString());
        if (res.statusCode() != 200) log.warn("APNs 回應 {}：{}", res.statusCode(), res.body());
    }

    private synchronized String jwt() throws Exception {
        long now = System.currentTimeMillis() / 1000;
        if (cachedJwt != null && now - jwtIssuedAt < 50 * 60) return cachedJwt;
        if (key == null) key = parseKey(keyContent.isBlank() ? Files.readString(Path.of(keyPath)) : keyContent);
        String header = b64("{\"alg\":\"ES256\",\"kid\":\"" + keyId + "\"}");
        String claims = b64("{\"iss\":\"" + teamId + "\",\"iat\":" + now + "}");
        String signingInput = header + "." + claims;
        Signature sig = Signature.getInstance("SHA256withECDSA");
        sig.initSign(key);
        sig.update(signingInput.getBytes(StandardCharsets.US_ASCII));
        byte[] jose = derToJose(sig.sign());
        cachedJwt = signingInput + "." + Base64.getUrlEncoder().withoutPadding().encodeToString(jose);
        jwtIssuedAt = now;
        return cachedJwt;
    }

    /**
     * 讀 .p8 的內容。設定值裡的換行常常被換成空白或「\n」兩個字，這裡都容許：
     * 去掉 BEGIN／END 那兩行、空白與「\n」，剩下的 base64 就是 PKCS#8 金鑰。
     */
    static PrivateKey parseKey(String pem) throws Exception {
        String body = pem.replace("\\n", "").replaceAll("-----[A-Z ]+-----", "").replaceAll("\\s", "");
        return KeyFactory.getInstance("EC").generatePrivate(new PKCS8EncodedKeySpec(Base64.getDecoder().decode(body)));
    }

    /** DER (SEQUENCE of two INTEGER) → JOSE r||s，各 32 bytes */
    static byte[] derToJose(byte[] der) {
        int offset = 2;
        if ((der[1] & 0xff) > 0x80) offset = 3;
        int rLen = der[offset + 1];
        byte[] r = Arrays.copyOfRange(der, offset + 2, offset + 2 + rLen);
        int sOff = offset + 2 + rLen;
        int sLen = der[sOff + 1];
        byte[] s = Arrays.copyOfRange(der, sOff + 2, sOff + 2 + sLen);
        byte[] out = new byte[64];
        byte[] rb = new BigInteger(1, r).toByteArray(), sb = new BigInteger(1, s).toByteArray();
        System.arraycopy(rb, Math.max(0, rb.length - 32), out, Math.max(0, 32 - rb.length), Math.min(32, rb.length));
        System.arraycopy(sb, Math.max(0, sb.length - 32), out, 32 + Math.max(0, 32 - sb.length), Math.min(32, sb.length));
        return out;
    }

    private static String b64(String s) { return Base64.getUrlEncoder().withoutPadding().encodeToString(s.getBytes(StandardCharsets.UTF_8)); }

}
