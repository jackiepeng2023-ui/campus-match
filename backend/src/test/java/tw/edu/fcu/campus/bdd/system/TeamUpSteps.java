package tw.edu.fcu.campus.bdd.system;

import com.fasterxml.jackson.databind.JsonNode;
import io.cucumber.java.zh_tw.假如;
import io.cucumber.java.zh_tw.當;
import io.cucumber.java.zh_tw.那麼;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.StreamSupport;

import static org.junit.jupiter.api.Assertions.*;

/** features/system/teamup.feature 的步驟。角色名稱在每個情境裡固定對到一個示範帳號 */
public class TeamUpSteps {
    private final Api api = new Api();
    private final Map<String, String> tokens = new HashMap<>();
    private final Map<String, Integer> userIds = new HashMap<>();
    private int team, role, engagement, talk;
    private JsonNode answer;

    // ---------- 前提 ----------
    @假如("示範資料已經重置")
    public void reset() {
        String admin = api.login("admin@example.edu");
        api.post("/admin/reset", admin, Map.of());
        tokens.put("管理員", api.login("admin@example.edu"));
    }

    @假如("{string} 開了一支隊伍參加 {string}，還缺 {int} 位會 {string} 的人")
    public void openTeam(String who, String competition, int need, String skill) {
        signIn(who, "student001@example.edu");
        JsonNode t = api.post("/cases", tokens.get(who), teamIn(who, competition, need, skill));
        team = t.get("id").asInt(); role = t.get("roles").get(0).get("id").asInt();
        // 找兩位符合條件、而且還沒有隊伍的同學來當「小資」和「小企」
        List<String> cast = List.of("小資", "小企");
        for (int n = 10, i = 0; n <= 50 && i < cast.size(); n++) {
            String account = "student%03d@example.edu".formatted(n), token = api.login(account);
            JsonNode card = find(api.get("/cases/wall?competitionId=" + t.get("competitionId").asInt(), token), c -> c.get("id").asInt() == team);
            boolean free = api.get("/cases/wall?mine=true", token).isEmpty();
            if (free && card != null && card.path("fit").path("passed").asBoolean()) signIn(cast.get(i++), account);
        }
        assertTrue(tokens.keySet().containsAll(cast), "示範資料裡找不到兩位符合條件的同學");
    }

    private void signIn(String who, String account) {
        tokens.put(who, api.login(account));
        userIds.put(who, api.get("/me", tokens.get(who)).get("id").asInt());
    }

    private Map<String, Object> teamIn(String who, String competition, int need, String skill) {
        JsonNode c = find(api.get("/competitions?status=open", tokens.get(who)), x -> x.get("name").asText().contains(competition));
        JsonNode s = find(api.get("/meta", null).get("skills"), x -> x.get("name").asText().equals(skill));
        assertNotNull(c, "找不到比賽 " + competition); assertNotNull(s, "找不到技能 " + skill);
        return Map.of("competitionId", c.get("id").asInt(), "title", "情境測試隊", "need", need, "intro", "", "sizeConfirmed", true,
                "skills", List.of(Map.of("skillId", s.get("id").asInt(), "required", false, "minLevel", 1)));
    }

    private static JsonNode find(JsonNode list, java.util.function.Predicate<JsonNode> p) { return StreamSupport.stream(list.spliterator(), false).filter(p).findFirst().orElse(null); }

    // ---------- 動作 ----------
    private void engage(String who, Map<String, Object> body) {
        engagement = api.post("/roles/" + role + "/engagements", tokens.get(who), body).get("id").asInt();
        talk = find(api.get("/conversations", tokens.get(who)), c -> c.path("engagement").path("id").asInt() == engagement).get("id").asInt();
    }

    @當("{string} 申請加入，附上 {string}")
    public void apply(String who, String message) { engage(who, Map.of("direction", "APPLY", "message", message)); }

    @當("{string} 邀請 {string}")
    public void invite(String who, String whom) { engage(who, Map.of("direction", "INVITE", "userId", userIds.get(whom))); }

    @當("{string} 接受 {string} 的申請")
    public void accept(String who, String whom) { api.post("/engagements/" + engagement + "/accept", tokens.get(who), Map.of()); }

    @當("{string} 婉拒邀請")
    public void decline(String who) { api.post("/engagements/" + engagement + "/decline", tokens.get(who), Map.of()); }

    @當("過了 {int} 小時")
    public void hoursPass(int hours) { api.post("/admin/clock", tokens.get("管理員"), Map.of("hours", hours)); }

    @當("{string} 標記已報名")
    public void register(String who) { api.post("/cases/" + team + "/registration", tokens.get(who), Map.of()); }

    @當("{string} 對 AI 助理說 {string}")
    public void ask(String who, String text) throws InterruptedException {
        int id = api.post("/assistant/messages", tokens.get(who), Map.of("text", text)).get("assistantMessageId").asInt();
        for (int i = 0; i < 150; i++) {
            answer = api.get("/assistant/messages/" + id, tokens.get(who));
            if (!"RUNNING".equals(answer.get("status").asText())) return;
            Thread.sleep(200);
        }
        fail("AI 助理 30 秒內沒有回覆");
    }

    // ---------- 結果 ----------
    @那麼("{string} 看得到對話裡寫著 {string}")
    public void readsMessage(String who, String text) { assertNotNull(find(api.get("/conversations/" + talk + "/messages", tokens.get(who)), m -> text.equals(m.path("body").asText()))); }

    @那麼("{string} 打開這則洽談對話會得到 {int}")
    public void cannotRead(String who, int status) { assertEquals(status, api.call("GET", "/conversations/" + talk + "/messages", tokens.get(who), null).status()); }

    @那麼("隊伍有 {int} 位成員，還缺 {int} 位")
    public void teamHas(int members, int need) {
        JsonNode t = api.get("/cases/" + team, tokens.get("小隊長"));
        assertEquals(members, t.get("members").size()); assertEquals(need, t.get("need").asInt());
    }

    @那麼("{string} 再申請一次會被拒絕，代碼是 {int}")
    public void cannotApplyAgain(String who, int status) { assertEquals(status, api.call("POST", "/roles/" + role + "/engagements", tokens.get(who), Map.of("direction", "APPLY")).status()); }

    @那麼("{string} 在對話裡傳訊息會被拒絕，代碼是 {int}")
    public void cannotWrite(String who, int status) { assertEquals(status, api.call("POST", "/conversations/" + talk + "/messages", tokens.get(who), Map.of("body", "還可以聊嗎")).status()); }

    @那麼("這份邀請的狀態是 {string}")
    public void engagementIs(String status) {
        assertEquals(status, find(api.get("/conversations", tokens.get("小資")), c -> c.path("engagement").path("id").asInt() == engagement).get("engagement").get("status").asText());
    }

    @那麼("{string} 再開一隊參加 {string} 會被拒絕，代碼是 {int}")
    public void cannotOpenAnother(String who, String competition, int status) {
        assertEquals(status, api.call("POST", "/cases", tokens.get(who), teamIn(who, competition, 1, "簡報設計")).status());
    }

    @那麼("{string} 退出隊伍會被拒絕，代碼是 {int}")
    public void cannotLeave(String who, int status) { assertEquals(status, api.call("POST", "/cases/" + team + "/leave", tokens.get(who), Map.of()).status()); }

    @那麼("AI 助理擬好一份等待確認的草稿")
    public void draftWaits() {
        assertEquals("DONE", answer.get("status").asText());
        JsonNode action = find(answer.get("cards"), c -> "action".equals(c.get("type").asText()));
        assertNotNull(action, "沒有草稿卡片"); assertEquals("PENDING", action.get("status").asText());
    }

    @那麼("{string} 還沒有任何隊伍")
    public void hasNoTeam(String who) { assertTrue(api.get("/cases/wall?mine=true", tokens.get(who)).isEmpty()); }
}
