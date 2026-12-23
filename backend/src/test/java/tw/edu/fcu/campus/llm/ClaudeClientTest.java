package tw.edu.fcu.campus.llm;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.config.DemoClock;

import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Deque;
import java.util.List;
import java.util.concurrent.Executors;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.*;

/** 呼叫模型的規矩（D32）：請求的樣子、什麼時候重試、失敗怎麼回報、每一次都留用量紀錄。接本機的替身，不會連到 Anthropic */
class ClaudeClientTest {
    private static final ObjectMapper JSON = new ObjectMapper();
    private record Answer(int status, String body, long delayMs) {}
    private final Deque<Answer> answers = new ArrayDeque<>();
    private final List<JsonNode> asked = new ArrayList<>();
    private final List<String> headers = new ArrayList<>();
    private final Db db = mock(Db.class);
    private final DemoClock clock = mock(DemoClock.class);
    private HttpServer server;

    @BeforeEach void up() throws Exception {
        when(clock.instant()).thenReturn(Instant.parse("2026-12-01T00:00:00Z"));
        server = HttpServer.create(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0), 0);
        server.setExecutor(Executors.newCachedThreadPool(r -> { Thread t = new Thread(r); t.setDaemon(true); return t; }));
        server.createContext("/v1/messages", x -> {
            synchronized (asked) { asked.add(JSON.readTree(x.getRequestBody())); headers.add(x.getRequestHeaders().getFirst("anthropic-version") + "|" + x.getRequestHeaders().getFirst("x-api-key")); }
            Answer a; synchronized (answers) { a = answers.size() > 1 ? answers.poll() : answers.peek(); }
            try { Thread.sleep(a.delayMs); } catch (InterruptedException e) { Thread.currentThread().interrupt(); }
            byte[] b = a.body.getBytes(StandardCharsets.UTF_8);
            try { x.sendResponseHeaders(a.status, b.length == 0 ? -1 : b.length); x.getResponseBody().write(b); } catch (java.io.IOException ignored) { /* 逾時的測試：對方已經斷線 */ }
            x.close();
        });
        server.start();
    }
    @AfterEach void down() { server.stop(0); }

    private ClaudeClient client(String key, String extra, int timeout) {
        return new ClaudeClient(db, clock, key, "main-model", "fast-model", "2023-06-01", "http://127.0.0.1:" + server.getAddress().getPort() + "//", extra, timeout);
    }
    private void answer(int status, String body) { answers.add(new Answer(status, body, 0)); }
    private static String reply(String stop, String... blocks) { return "{\"stop_reason\":\"" + stop + "\",\"content\":[" + String.join(",", blocks) + "],\"usage\":{\"input_tokens\":10,\"output_tokens\":5,\"cache_read_input_tokens\":3,\"cache_creation_input_tokens\":2}}"; }
    private static String text(String s) { return "{\"type\":\"text\",\"text\":" + JSON.valueToTree(s) + "}"; }
    private static ArrayNode say(String s) { ArrayNode a = JSON.createArrayNode(); a.addObject().put("role", "user").put("content", s); return a; }
    private static ArrayNode tools() { ArrayNode a = JSON.createArrayNode(); a.addObject().put("name", "t"); return a; }
    private ClaudeClient.LlmException fails(ClaudeClient c) { return assertThrows(ClaudeClient.LlmException.class, () -> c.send("p", 7, "main-model", "系統", say("嗨"), null, null, 100)); }

    /** 用量紀錄的狀態欄（依序） */
    private List<Object> statuses() {
        ArgumentCaptor<Object[]> kv = ArgumentCaptor.forClass(Object[].class);
        verify(db, atLeast(0)).exec(anyString(), kv.capture());
        return kv.getAllValues().stream().map(a -> a[Arrays.asList(a).indexOf("s") + 1]).toList();
    }

    @Test
    void withoutAKeyOrWhenSwitchedOffNothingIsSent() {
        for (String key : new String[]{null, "", "  "}) {
            ClaudeClient c = client(key, null, 5);
            assertFalse(c.hasKey()); assertFalse(c.enabled()); assertEquals("not_configured", fails(c).type);
        }
        when(db.scalar(eq(Integer.class), anyString())).thenReturn(0);
        ClaudeClient off = client("local-stand-in", " ", 5);
        assertTrue(off.hasKey()); assertFalse(off.enabled());
        assertTrue(fails(off).getMessage().contains("管理員關閉"));
        assertTrue(asked.isEmpty());
    }

    @Test
    void theSwitchDefaultsToOnWhenItCannotBeRead() {
        ClaudeClient c = client("local-stand-in", null, 5);
        assertTrue(c.enabled());                                                // 沒有這一列
        when(db.scalar(eq(Integer.class), anyString())).thenReturn(1); assertTrue(c.enabled());
        when(db.scalar(eq(Integer.class), anyString())).thenThrow(new IllegalStateException("測試：資料庫斷線")); assertTrue(c.enabled());
    }

    @Test
    void plainRequestCarriesOnlyWhatIsNeeded() {
        answer(200, reply("end_turn", text(" 你好"), "{\"type\":\"thinking\",\"thinking\":\"…\"}", text("！ "), "{\"type\":\"tool_use\",\"id\":\"1\"}"));
        ClaudeClient.Reply r = client(" local-stand-in ", null, 5).send("chat", 7, "main-model", "系統", say("嗨"), null, null, 100);
        assertEquals("你好！", r.text()); assertEquals(1, r.toolUses().size()); assertEquals("end_turn", r.stopReason()); assertEquals(1, r.attempts());
        assertEquals(List.of(10, 5, 3, 2), List.of(r.inputTokens(), r.outputTokens(), r.cacheReadTokens(), r.cacheWriteTokens()));
        JsonNode b = asked.get(0);
        assertEquals("main-model", b.path("model").asText()); assertEquals(100, b.path("max_tokens").asInt()); assertEquals("系統", b.path("system").asText());
        for (String k : new String[]{"temperature", "top_p", "top_k", "tool_choice", "tools", "cache_control", "output_config"}) assertFalse(b.has(k), k);
        assertEquals("2023-06-01|local-stand-in", headers.get(0));
        assertEquals(List.of("OK"), statuses());
    }

    @Test
    void toolsTurnOnPromptCachingAndExtrasNeverOverrideOurOwnFields() {
        answer(200, reply("end_turn", text("好")));
        client("k", "{\"model\":\"別的模型\",\"thinking\":{\"type\":\"adaptive\"}}", 5).send("chat", 7, "main-model", "系統", say("嗨"), tools(), JSON.createObjectNode().put("type", "object"), 100);
        JsonNode b = asked.get(0);
        assertEquals("ephemeral", b.path("system").get(0).path("cache_control").path("type").asText()); assertEquals("ephemeral", b.path("cache_control").path("type").asText());
        assertEquals("main-model", b.path("model").asText()); assertEquals("adaptive", b.path("thinking").path("type").asText());
        assertEquals("json_schema", b.path("output_config").path("format").path("type").asText());
        for (String system : new String[]{null, " "}) client("k", "[1]", 5).send("chat", null, "fast-model", system, say("嗨"), JSON.createArrayNode(), null, 100);      // 不是物件的額外參數：忽略
        assertFalse(asked.get(1).has("system")); assertFalse(asked.get(2).has("system")); assertFalse(asked.get(1).has("tools"));
    }

    @Test
    void overloadIsRetriedOnceThenWorks() {
        answer(529, "{\"error\":{\"type\":\"overloaded_error\",\"message\":\"忙\"}}"); answer(200, reply("end_turn", text("好")));
        ClaudeClient.Reply r = client("k", null, 5).send("chat", 7, "main-model", "系統", say("嗨"), null, null, 100);
        assertEquals(2, r.attempts()); assertEquals(List.of("HTTP_529", "OK"), statuses());
    }

    @Test
    void serverErrorsStopAfterTwoTries() {
        answer(429, "{}"); answer(500, "壞掉的網頁");
        ClaudeClient.LlmException e = fails(client("k", null, 5));
        assertEquals("invalid_response", e.type); assertEquals(500, e.status); assertEquals(2, asked.size()); assertEquals(List.of("HTTP_429", "HTTP_500"), statuses());
    }

    @Test
    void badRequestsAreNotRetried() {
        answer(400, "{\"error\":{\"type\":\"invalid_request_error\",\"message\":\"" + "長".repeat(400) + "\"}}");
        ClaudeClient.LlmException e = fails(client("k", null, 5));
        assertEquals("invalid_request_error", e.type); assertEquals(400, e.status); assertEquals(1, asked.size());
        answers.clear(); answer(404, "{}"); assertEquals("http_404", fails(client("k", null, 5)).type);
        answers.clear(); answer(200, "{\"ok\":true}"); assertEquals("http_200", fails(client("k", null, 5)).type);        // 200 卻沒有 content
        answers.clear(); answer(200, ""); assertEquals("invalid_response", fails(client("k", null, 5)).type);
    }

    @Test
    void slowAnswersCountAsTimeouts() {
        answers.add(new Answer(200, reply("end_turn", text("太晚")), 1500));
        assertEquals("timeout", fails(client("k", null, 1)).type);
        assertEquals(List.of("TIMEOUT", "TIMEOUT"), statuses());
    }

    @Test
    void aBrokenConnectionIsReportedAndAFailingLogDoesNotHideIt() {
        ClaudeClient c = client("k", null, 5); server.stop(0);
        doThrow(new IllegalStateException("測試：資料庫斷線")).when(db).exec(anyString(), any(Object[].class));
        assertEquals("network", fails(c).type);
    }

    @Test
    void interruptionStopsTheWait() {
        answer(500, "{}");
        Thread.currentThread().interrupt();
        ClaudeClient.LlmException e = fails(client("k", null, 5));
        assertTrue(Thread.interrupted()); assertEquals("interrupted", e.type); assertTrue(asked.size() <= 1);
    }

    @Test
    void structuredOutputMustBeCompleteJson() {
        ClaudeClient c = client("k", null, 5);
        answer(200, reply("end_turn", text("{\"a\":1}")));
        assertEquals(1, c.structured("x", null, "fast-model", "s", "u", JSON.createObjectNode(), 50).path("a").asInt());
        for (String[] x : new String[][]{{"refusal", "{}", "refusal"}, {"max_tokens", "{\"a\":", "max_tokens"}, {"end_turn", "不是 JSON", "invalid_json"}, {"end_turn", "", "invalid_json"}}) {
            answers.clear(); answer(200, reply(x[0], text(x[1])));
            assertEquals(x[2], assertThrows(ClaudeClient.LlmException.class, () -> c.structured("x", null, "fast-model", "s", "u", JSON.createObjectNode(), 50)).type);
        }
    }
}
