package tw.edu.fcu.campus.notify;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.Test;

import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.Base64;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;

/** Azure Communication Services 的 REST 寄信：連線字串、HMAC 簽章、寄出的內容、失敗時只記錄 */
class AcsEmailTest {
    private static final String KEY = "Zm9tby10ZXN0LWtleS0wMTIzNDU2Nzg5YWJjZGVmISE=";      // 測試用的假金鑰
    private static final String BASE = "https://fomo.example.edu";

    @Test
    void signatureMatchesTheDocumentedScheme() throws Exception {
        // 期望值用 Python 照 Microsoft〈Sign an HTTP request〉的寫法另外算出來（base64 解碼的金鑰、HMAC-SHA256、base64）
        String hash = Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-256").digest("{}".getBytes(StandardCharsets.UTF_8)));
        assertEquals("RBNvo1WzZ4oRRq0W9+hknpT7T8If536DEMBg9hyq/4o=", hash);
        String sts = AcsEmail.stringToSign("/emails:send?api-version=2023-03-31", "Sun, 13 Dec 2026 14:00:00 GMT", "example.communication.azure.com", hash);
        assertEquals("POST\n/emails:send?api-version=2023-03-31\nSun, 13 Dec 2026 14:00:00 GMT;example.communication.azure.com;" + hash, sts);
        assertEquals("TIRyXCxtjgvtxqCu5hQh3l07BO2ZnIHkwsN/mBBigKs=", AcsEmail.sign(Base64.getDecoder().decode(KEY), sts));
    }

    @Test
    void requestCarriesDateHashAndAuthorizationHeaders() throws Exception {
        AcsEmail a = AcsEmail.parse("Endpoint=https://fomo-acs.japan.communication.azure.com/;AccessKey=" + KEY);
        var r = a.request("{}", Instant.parse("2026-12-03T04:05:06Z"));
        assertEquals("https://fomo-acs.japan.communication.azure.com/emails:send?api-version=2023-03-31", r.uri().toString());
        assertEquals("Thu, 03 Dec 2026 04:05:06 GMT", r.headers().firstValue("x-ms-date").orElseThrow());       // 日期兩位數、英文星期
        assertEquals("RBNvo1WzZ4oRRq0W9+hknpT7T8If536DEMBg9hyq/4o=", r.headers().firstValue("x-ms-content-sha256").orElseThrow());
        assertTrue(r.headers().firstValue("Authorization").orElseThrow().startsWith("HMAC-SHA256 SignedHeaders=x-ms-date;host;x-ms-content-sha256&Signature="));
        assertEquals("fomo-acs.japan.communication.azure.com", a.host());
        assertFalse(a.local());
    }

    @Test
    void badConnectionStringsFailAtStartWithoutEchoingTheKey() {
        for (String cs : List.of("endpoint=https://x.communication.azure.com/", "accesskey=" + KEY, "nonsense",
                "endpoint=http://x.communication.azure.com/;accesskey=" + KEY,                  // 不是本機就要 https
                "endpoint=https://x.communication.azure.com/;accesskey=***not-base64***")) {
            var e = assertThrows(IllegalStateException.class, () -> AcsEmail.parse(cs), cs);
            assertFalse(e.getMessage().contains(KEY));
            assertFalse(e.getMessage().contains("not-base64"));
        }
        assertTrue(AcsEmail.parse("endpoint=http://127.0.0.1:9/;accesskey=" + KEY).local(), "本機測試可以用 http");
        assertThrows(IllegalStateException.class,
                () -> new MailChannel(null, "", 587, "", "", "", true, false, 30, BASE, "endpoint=https://x.communication.azure.com/;accesskey=" + KEY),
                "用 Azure 寄信時寄件人必填");
    }

    @Test
    void mailIsPostedSignedToTheServiceAndFailuresAreOnlyCounted() throws Exception {
        List<JsonNode> got = new CopyOnWriteArrayList<>();
        AtomicInteger badSignatures = new AtomicInteger();
        int[] answer = {202};
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/", ex -> {
            byte[] body = ex.getRequestBody().readAllBytes();
            try {      // 和服務端一樣，自己把簽章算一次
                String hash = Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-256").digest(body));
                String sts = "POST\n" + ex.getRequestURI() + "\n" + ex.getRequestHeaders().getFirst("x-ms-date") + ";" + ex.getRequestHeaders().getFirst("Host") + ";" + hash;
                String expect = "HMAC-SHA256 SignedHeaders=x-ms-date;host;x-ms-content-sha256&Signature=" + AcsEmail.sign(Base64.getDecoder().decode(KEY), sts);
                if (!hash.equals(ex.getRequestHeaders().getFirst("x-ms-content-sha256")) || !expect.equals(ex.getRequestHeaders().getFirst("Authorization"))) badSignatures.incrementAndGet();
                got.add(new ObjectMapper().readTree(body));
            } catch (Exception e) { badSignatures.incrementAndGet(); }
            byte[] out = answer[0] == 202 ? "{\"id\":\"1\",\"status\":\"Running\"}".getBytes() : "{\"error\":{\"code\":\"Denied\",\"message\":\"no\"}}".getBytes();
            ex.getResponseHeaders().add("Content-Type", "application/json");
            ex.sendResponseHeaders(answer[0], out.length);
            ex.getResponseBody().write(out);
            ex.close();
        });
        server.start();
        try {
            String cs = "endpoint=http://127.0.0.1:" + server.getAddress().getPort() + "/;accesskey=" + KEY;
            MailChannel ch = new MailChannel(new MailChannelTest.People(), "", 587, "", "", "Fomo鬆 <DoNotReply@abc.azurecomm.net>", true, false, 30, BASE, cs);
            assertTrue(ch.enabled());
            assertTrue(ch.canVerify());
            assertEquals("azure", ch.status().get("transport"));
            assertEquals(true, ch.status().get("demoAddresses"), "本機的假服務：示範帳號也寄");
            ch.notification(2, "成隊了", "「創業一號」人到齊了。", "/cases/3");
            waitFor(() -> ch.status().get("sent").equals(1));
            assertEquals(0, badSignatures.get());
            JsonNode m = got.get(0);
            assertEquals("DoNotReply@abc.azurecomm.net", m.path("senderAddress").asText());
            assertEquals("d1234567@o365.fcu.edu.tw", m.path("recipients").path("to").get(0).path("address").asText());
            assertEquals("[Fomo鬆] 成隊了", m.path("content").path("subject").asText());
            assertTrue(m.path("content").path("plainText").asText().contains("到 Fomo鬆 查看：https://fomo.example.edu/#/cases/3"));
            assertTrue(m.path("userEngagementTrackingDisabled").asBoolean());
            assertTrue(m.path("content").path("html").isMissingNode(), "只寄純文字");

            answer[0] = 401;
            assertTrue(ch.verification(2, "tok", 24));
            waitFor(() -> ch.status().get("failed").equals(1));
            assertEquals(1, ch.status().get("sent"));
            assertTrue(got.get(1).path("content").path("plainText").asText().contains("https://fomo.example.edu/#/verify?token=tok"));
            ch.stop();
        } finally { server.stop(0); }
    }

    private static void waitFor(java.util.function.BooleanSupplier ok) throws InterruptedException {
        for (int i = 0; i < 100 && !ok.getAsBoolean(); i++) Thread.sleep(50);
        assertTrue(ok.getAsBoolean());
    }
}
