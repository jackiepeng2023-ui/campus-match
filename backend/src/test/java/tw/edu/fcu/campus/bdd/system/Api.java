package tw.edu.fcu.campus.bdd.system;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.Map;

/** 情境測試用的 API 用戶端：網址由 SQA_BASE_URL 指定，示範帳號的密碼由 APP_DEMO_PASSWORD 指定（和後端同一個環境變數） */
final class Api {
    record Reply(int status, JsonNode body) {
        Reply ok() { if (status != 200) throw new AssertionError("預期 200，得到 " + status + "：" + body); return this; }
    }

    private static final String BASE = System.getenv().getOrDefault("SQA_BASE_URL", "http://localhost:8080") + "/api/v1";
    private static final ObjectMapper JSON = new ObjectMapper();
    private final HttpClient http = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).build();

    Reply call(String method, String path, String token, Object body) {
        try {
            var b = HttpRequest.newBuilder(URI.create(BASE + path)).header("Content-Type", "application/json").timeout(Duration.ofSeconds(30));
            if (token != null) b.header("Authorization", "Bearer " + token);
            b.method(method, body == null ? HttpRequest.BodyPublishers.noBody() : HttpRequest.BodyPublishers.ofString(JSON.writeValueAsString(body)));
            var r = http.send(b.build(), HttpResponse.BodyHandlers.ofString());
            return new Reply(r.statusCode(), r.body().isBlank() ? JSON.nullNode() : JSON.readTree(r.body()));
        } catch (IOException e) { throw new AssertionError("連不到後端 " + BASE + "：" + e, e); }
        catch (InterruptedException e) { Thread.currentThread().interrupt(); throw new AssertionError(e); }
    }

    JsonNode get(String path, String token) { return call("GET", path, token, null).ok().body(); }
    JsonNode post(String path, String token, Object body) { return call("POST", path, token, body).ok().body(); }

    String login(String account) {
        String password = System.getenv("APP_DEMO_PASSWORD");
        if (password == null || password.isBlank()) throw new AssertionError("請先設定 APP_DEMO_PASSWORD（示範帳號的密碼，和後端用同一個值）");
        return post("/auth/login", null, Map.of("account", account, "password", password)).get("token").asText();
    }
}
