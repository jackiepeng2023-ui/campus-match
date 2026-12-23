package tw.edu.fcu.campus.notify;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.ByteArrayOutputStream;
import java.math.BigInteger;
import java.net.http.HttpRequest;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.Signature;
import java.security.spec.ECGenParameterSpec;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Base64;
import java.util.List;
import java.util.concurrent.Flow;

import static org.junit.jupiter.api.Assertions.*;

/** 推播請求（D44）：送到哪一台主機、標頭、內容與簽章都照 Apple 的規定；測試用的金鑰當場產生，不會連到 Apple */
class ApnsSenderTest {
    private static final ObjectMapper JSON = new ObjectMapper();

    private static KeyPair newKey() throws Exception {
        KeyPairGenerator g = KeyPairGenerator.getInstance("EC"); g.initialize(new ECGenParameterSpec("secp256r1")); return g.generateKeyPair();
    }
    private static String pem(KeyPair kp) { return "-----BEGIN PRIVATE KEY-----\n" + Base64.getMimeEncoder().encodeToString(kp.getPrivate().getEncoded()) + "\n-----END PRIVATE KEY-----\n"; }

    private static String body(HttpRequest r) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        r.bodyPublisher().orElseThrow().subscribe(new Flow.Subscriber<>() {
            @Override public void onSubscribe(Flow.Subscription s) { s.request(Long.MAX_VALUE); }
            @Override public void onNext(ByteBuffer b) { byte[] x = new byte[b.remaining()]; b.get(x); out.writeBytes(x); }
            @Override public void onError(Throwable t) { fail(t); }
            @Override public void onComplete() { }
        });
        return out.toString(StandardCharsets.UTF_8);
    }
    private static String bearer(HttpRequest r) { return r.headers().firstValue("authorization").orElseThrow().substring("bearer ".length()); }

    /** 只記下請求，不送出去 */
    private static final class Recorder extends ApnsSender {
        final List<HttpRequest> sent = new ArrayList<>();
        final boolean broken;
        Recorder(String keyPath, String key, boolean sandbox, boolean broken) { super(keyPath, key, "KEY1234567", "TEAM123456", "tw.example.app", sandbox); this.broken = broken; }
        @Override void post(HttpRequest req) throws Exception { if (broken) throw new java.net.ConnectException("測試：連不上"); sent.add(req); }
    }

    @Test
    void requestGoesToTheRightHostWithTheHeadersAppleAsksFor() throws Exception {
        Recorder live = new Recorder("", pem(newKey()), false, false), sandbox = new Recorder("", pem(newKey()), true, false);
        live.send("abc123", "成隊了", "人到齊了", "/cases/3"); sandbox.send("abc123", "成隊了", "人到齊了", null);
        HttpRequest r = live.sent.get(0);
        assertEquals("https://api.push.apple.com/3/device/abc123", r.uri().toString());
        assertEquals("https://api.sandbox.push.apple.com/3/device/abc123", sandbox.sent.get(0).uri().toString());
        assertEquals("POST", r.method());
        assertEquals("tw.example.app", r.headers().firstValue("apns-topic").orElseThrow());
        assertEquals("alert", r.headers().firstValue("apns-push-type").orElseThrow());
        assertEquals("/cases/3", JSON.readTree(body(r)).path("link").asText());
        assertEquals("", JSON.readTree(body(sandbox.sent.get(0))).path("link").asText("沒有這個欄位"));
    }

    @Test
    void quotesNewlinesAndControlCharactersStayValidJson() throws Exception {
        String title = "「A\"B\\C」", text = "第一行\n第二行\t欄位\r結尾\u0001";
        Recorder a = new Recorder("", pem(newKey()), false, false);
        a.send("t", title, text, "/x");
        JsonNode alert = JSON.readTree(body(a.sent.get(0))).path("aps").path("alert");      // 不是合法的 JSON 會在這裡丟例外
        assertEquals(title, alert.path("title").asText());
        assertEquals(text, alert.path("body").asText());
    }

    @Test
    void tokenIsSignedWithTheKeyNamesTheTeamAndIsReused() throws Exception {
        KeyPair kp = newKey();
        Recorder a = new Recorder("", pem(kp), false, false);
        a.send("t1", "甲", "乙", null); a.send("t2", "甲", "乙", null);
        String jwt = bearer(a.sent.get(0));
        assertEquals(jwt, bearer(a.sent.get(1)));                              // 50 分鐘內用同一張，Apple 不允許太常換
        String[] p = jwt.split("\\.");
        assertEquals("{\"alg\":\"ES256\",\"kid\":\"KEY1234567\"}", new String(Base64.getUrlDecoder().decode(p[0]), StandardCharsets.UTF_8));
        JsonNode claims = JSON.readTree(Base64.getUrlDecoder().decode(p[1]));
        assertEquals("TEAM123456", claims.path("iss").asText());
        assertTrue(Math.abs(System.currentTimeMillis() / 1000 - claims.path("iat").asLong()) < 60);
        Signature v = Signature.getInstance("SHA256withECDSAinP1363Format");    // JOSE 的簽章格式：r 與 s 各 32 位元組接在一起
        v.initVerify(kp.getPublic()); v.update((p[0] + "." + p[1]).getBytes(StandardCharsets.US_ASCII));
        assertTrue(v.verify(Base64.getUrlDecoder().decode(p[2])));
    }

    @Test
    void keyCanBeAFile(@TempDir Path dir) throws Exception {
        Path f = Files.writeString(dir.resolve("key.p8"), pem(newKey()));
        Recorder a = new Recorder(f.toString(), "", false, false);
        a.send("t", "甲", "乙", null);
        assertEquals(1, a.sent.size());
    }

    @Test
    void missingSettingsOrFailuresNeverReachTheCaller() throws Exception {
        String key = pem(newKey());
        ApnsSender noPath = new ApnsSender(null, null, "K", "T", "b", false);
        assertFalse(noPath.configured());
        assertFalse(new ApnsSender("", key, null, "T", "b", false).configured());
        assertFalse(new ApnsSender("", key, "K", null, "b", false).configured());
        assertFalse(new ApnsSender("", key, "K", " ", "b", false).configured());
        assertDoesNotThrow(() -> noPath.send("t", "甲", "乙", null));
        assertDoesNotThrow(() -> new Recorder("", key, false, true).send("t", "甲", "乙", null));      // 連不上
        Recorder bad = new Recorder("", "不是金鑰", false, false);
        assertDoesNotThrow(() -> bad.send("t", "甲", "乙", null));
        assertTrue(bad.sent.isEmpty());                                         // 金鑰讀不出來就不送
    }

    @Test
    void signatureIsPaddedAndTrimmedTo32BytesEach() {
        byte[] small = {0x30, 0x06, 0x02, 0x01, 0x05, 0x02, 0x01, 0x07};        // r=5、s=7：前面補零
        byte[] out = ApnsSender.derToJose(small);
        assertEquals(64, out.length); assertEquals(5, out[31]); assertEquals(7, out[63]);
        assertEquals(BigInteger.valueOf(5), new BigInteger(1, Arrays.copyOf(out, 32)));
        byte[] big = new byte[2 + 2 + 33 + 2 + 33 + 1];                          // 最高位元是 1 的數，DER 會多一個 0；長度用長格式寫
        big[0] = 0x30; big[1] = (byte) 0x81; big[2] = 70; big[3] = 0x02; big[4] = 33; big[5] = 0; Arrays.fill(big, 6, 38, (byte) 0xAA);
        big[38] = 0x02; big[39] = 33; big[40] = 0; Arrays.fill(big, 41, 73, (byte) 0xBB);
        byte[] j = ApnsSender.derToJose(big);
        for (int i = 0; i < 64; i++) assertEquals(i < 32 ? (byte) 0xAA : (byte) 0xBB, j[i], "第 " + i + " 個位元組");
    }
}
