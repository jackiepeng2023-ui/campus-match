package tw.edu.fcu.campus.growth;

import com.fasterxml.jackson.databind.node.ArrayNode;
import org.springframework.stereotype.Service;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.common.Messages;
import tw.edu.fcu.campus.config.DemoClock;
import tw.edu.fcu.campus.llm.ClaudeClient;
import tw.edu.fcu.campus.notify.NotificationService;
import tw.edu.fcu.campus.profile.SkillProfileService;
import tw.edu.fcu.campus.user.UserService;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.time.LocalDate;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Pattern;

/**
 * 成長建議「請 AI 回答」（待改進事項 題 9 選 9A，補充決定 3a）。和「產生 Prompt 自己複製去貼」並存：
 *
 *   - 系統代送只送階級版：學制年級系所、各技能的階級與可信狀態、得獎的層級與名次、參賽次數、目標與問題。
 *     不送姓名、學號、Email、技能分數、修課成績、比賽名稱、隊友與評語（D16、D32）。
 *   - 兩層同意：先要有「AI 助理使用外部語言模型」那一項同意（D56，沒同意或已撤回的人只能用複製的方式）；
 *     有了之後，每一次送出前還要本人再確認一次：先呼叫 preview 拿到「這一次會送出的全文」與它的指紋，畫面列給本人看；
 *     本人按「同意並送出」時把指紋帶回來，後端重新組一次，指紋對得上才送。內容在這中間變了就要重新確認。
 *   - 回答不保存：只在 llm_calls 記用量、在 consents 記這一次同意的時間、在 event_logs 記勾了哪幾段。
 *   - 管理員的 AI 總開關關掉、沒有金鑰、今天次數用完、模型沒回應時，一律回錯誤碼，畫面退回複製的方式。
 */
@Service
public class GrowthAdviceService {
    private final Db db;
    private final ClaudeClient claude;
    private final SkillProfileService profile;
    private final UserService users;
    private final NotificationService notify;
    private final DemoClock clock;
    /** 同一個人同時只處理一個請求：次數上限才算得準，也避免連點送出好幾次 */
    private final Set<Integer> inFlight = ConcurrentHashMap.newKeySet();

    public GrowthAdviceService(Db db, ClaudeClient claude, SkillProfileService profile, UserService users, NotificationService notify, DemoClock clock) {
        this.db = db; this.claude = claude; this.profile = profile; this.users = users; this.notify = notify; this.clock = clock;
    }

    static final String PURPOSE = "growth_advice", CONSENT = "GROWTH_ADVICE";
    static final int MAX_GOAL = 200, MAX_QUESTION = 500;
    static final String LABEL = "AI 產生，僅供參考";
    static final String RECIPIENT = "Anthropic 的 Claude API（由境外的服務商處理）";

    /** 可以勾選的段落；順序就是送出時的順序。目標與問題一定會送，不在這裡 */
    public static final List<String> SECTIONS = List.of("BASIC", "SKILLS", "AWARDS", "EXPERIENCE");
    private static final Map<String, String> SECTION_LABEL = Map.of("BASIC", "學制、年級、系所", "SKILLS", "各技能的階級與可信狀態",
            "AWARDS", "得獎的層級與名次", "EXPERIENCE", "參賽次數");

    // i18n:off 給 AI 模型的指示
    static final String SYSTEM = """
            你是一位大學生涯與技能發展顧問。請根據學生提供的資料，給具體、可以執行的成長建議。
            規則：
            1. 只能依據訊息裡的資料回答；資料裡沒有的事不要猜，也不要編造課程名稱、比賽名稱或數字。
            2. 資料已經去識別化。方括號裡的代號（例如 [本人]、[同學1]、[已遮蔽]）是遮蔽過的內容，照原樣使用，不要猜是誰。
            3. 不要要求學生提供姓名、學號、聯絡方式或成績。
            4. 用繁體中文、純文字條列回答，不要用 Markdown 符號（不要 #、*、表格）。""";

    /** 帳號的介面語言是英文時，第 4 條改成請模型用英文回答（D115）。學生資料本身照原文送，不翻譯。 */
    static String system(String locale) {
        return Messages.english(locale) ? SYSTEM.replace("用繁體中文、純文字條列回答", "用英文（English）、純文字條列回答") : SYSTEM;
    }

    // i18n:on

    public record AdviceIn(String goal, String question, List<String> sections, String digest) {}

    /** 這一次會送出的內容：給模型的指示（system）與本人的資料（text）。兩者一起算指紋，預覽之後有任何一邊變了都要重新確認 */
    record Draft(String system, String text, List<String> sections, int masked) {
        String digest() {
            try {
                byte[] h = MessageDigest.getInstance("SHA-256").digest((system + "\n---\n" + text).getBytes(StandardCharsets.UTF_8));
                return HexFormat.of().formatHex(h);
            } catch (Exception e) { throw new IllegalStateException(e); }
        }
    }

    // ---------- 狀態：畫面要不要出現「請 AI 回答」 ----------
    public Map<String, Object> status(int uid) {
        Map<String, Object> m = new LinkedHashMap<>();
        boolean on = claude.enabled(), consent = users.hasAiConsent(uid);
        int limit = limit(), used = usedToday(uid);
        m.put("available", on && consent);
        m.put("reason", !claude.hasKey() ? "NO_KEY" : !on ? "SWITCH_OFF" : !consent ? "NO_CONSENT" : null);
        m.put("aiConsent", consent);
        m.put("dailyLimit", limit); m.put("usedToday", used); m.put("left", Math.max(0, limit - used));
        m.put("recipient", RECIPIENT); m.put("model", claude.model());
        m.put("sections", SECTIONS.stream().map(s -> Map.of("key", s, "label", SECTION_LABEL.get(s))).toList());
        m.put("maxGoal", MAX_GOAL); m.put("maxQuestion", MAX_QUESTION);
        return m;
    }

    // ---------- 預覽：列出這一次會送出的內容 ----------
    public Map<String, Object> preview(int uid, AdviceIn in) {
        requireOn(uid);
        Draft d = draft(uid, in);
        int limit = limit(), used = usedToday(uid);
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("system", d.system()); m.put("text", d.text()); m.put("digest", d.digest());
        m.put("sections", d.sections().stream().map(s -> Map.of("key", s, "label", SECTION_LABEL.get(s))).toList());
        m.put("masked", d.masked());
        m.put("recipient", RECIPIENT); m.put("model", claude.model());
        m.put("notSent", List.of("姓名、學號、Email", "技能分數與修課成績", "比賽名稱、隊伍名稱", "隊友的姓名與評語", "聊天內容"));
        m.put("dailyLimit", limit); m.put("usedToday", used); m.put("left", Math.max(0, limit - used));
        return m;
    }

    // ---------- 送出：本人按了「同意並送出」 ----------
    public Map<String, Object> send(int uid, AdviceIn in) {
        requireOn(uid);
        if (in.digest() == null || in.digest().isBlank()) throw ApiException.badRequest("送出前要先看過這一次會送出的內容，並按「同意並送出」");
        if (!inFlight.add(uid)) throw ApiException.conflict("BUSY", "上一個問題還在處理中，等它回來再問");
        try {
            int limit = limit(), used = usedToday(uid);
            if (used >= limit) throw new ApiException(429, "DAILY_LIMIT", "今天的 " + limit + " 次已經用完，明天再問；現在可以改用下面的複製方式。");
            Draft d = draft(uid, in);
            String digest = d.digest();
            if (!digest.equalsIgnoreCase(in.digest().trim()))
                throw ApiException.conflict("CONTENT_CHANGED", "要送出的內容和你剛才看到的不一樣了（資料有更新），請重新確認一次。");

            // 同意的紀錄先寫（誰、什麼時候、同意送哪幾段）；內容與回答都不保存
            users.recordConsent(uid, CONSENT);
            notify.log(uid, "growth_advice", null, "CONSENT_SEND", "{\"sections\":\"" + String.join(",", d.sections()) + "\",\"chars\":" + d.text().length()
                    + ",\"masked\":" + d.masked() + ",\"digest\":\"" + digest.substring(0, 16) + "\"}");

            ArrayNode messages = claude.mapper().createArrayNode();
            messages.addObject().put("role", "user").put("content", d.text());
            ClaudeClient.Reply reply;
            try {
                reply = claude.send(PURPOSE, uid, claude.model(), d.system(), messages, null, null, ClaudeClient.MAX_REPLY);
            } catch (ClaudeClient.LlmException e) {
                if ("not_configured".equals(e.type)) throw disabled();
                throw new ApiException(502, "LLM_FAILED", "AI 這一次沒有回答，請稍後再試，或改用下面的複製方式。");
            }
            String answer = reply.text();
            if ("refusal".equals(reply.stopReason()) || answer.isBlank())
                throw new ApiException(502, "LLM_NO_ANSWER", "AI 沒有回答這個問題。可以換個問法，或改用下面的複製方式。");
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("answer", answer);
            m.put("truncated", "max_tokens".equals(reply.stopReason()));
            m.put("label", LABEL); m.put("model", claude.model());
            int after = usedToday(uid);
            m.put("dailyLimit", limit); m.put("usedToday", after); m.put("left", Math.max(0, limit - after));
            return m;
        } finally { inFlight.remove(uid); }
    }

    /** AI 要開著，而且本人同意過「AI 助理使用外部語言模型」；少一樣就只能用複製的方式 */
    private void requireOn(int uid) {
        if (!claude.enabled()) throw disabled();
        if (!users.hasAiConsent(uid))
            throw new ApiException(403, "NO_CONSENT", "你還沒開啟「AI 助理使用外部語言模型」的同意，所以不會把資料送到外部的 AI。到「帳號設定」開啟後才能請 AI 回答；不開啟也可以改用下面的複製方式。");
    }

    private ApiException disabled() {
        return new ApiException(409, "LLM_DISABLED", claude.hasKey() ? "管理員把 AI 功能關掉了，請改用下面的複製方式。" : "這個環境沒有接上 AI，請改用下面的複製方式。");
    }

    private int limit() { return Math.max(0, profile.param("growth_advice_daily_limit", 5)); }

    /** 今天成功送出的次數（模型有回應才算；連不上、逾時不算） */
    private int usedToday(int uid) {
        Instant start = LocalDate.now(clock).atStartOfDay(UserService.zone()).toInstant();
        return db.count("SELECT count(*) FROM llm_calls WHERE purpose = :p AND user_id = :u AND status = 'OK' AND created_at >= :t", "p", PURPOSE, "u", uid, "t", Db.ts(start));
    }

    // ---------- 組出階級版的內容 ----------
    Draft draft(int uid, AdviceIn in) {
        String goal = in.goal() == null ? "" : in.goal().trim(), question = in.question() == null ? "" : in.question().trim();
        if (goal.isEmpty() || question.isEmpty()) throw ApiException.badRequest("請先填寫成長目標與想問的問題");
        if (goal.length() > MAX_GOAL) throw ApiException.badRequest("成長目標最多 " + MAX_GOAL + " 個字");
        if (question.length() > MAX_QUESTION) throw ApiException.badRequest("想問的問題最多 " + MAX_QUESTION + " 個字");
        List<String> picked = new ArrayList<>();
        if (in.sections() != null) for (String s : in.sections()) {
            if (s == null || !SECTIONS.contains(s)) throw ApiException.badRequest("不認得的段落：" + s);
            if (!picked.contains(s)) picked.add(s);
        }
        picked.sort(Comparator.comparingInt(SECTIONS::indexOf));

        var u = db.required("""
                SELECT u.name, u.student_no, u.email, u.degree, u.year, d.name dept, c.name college
                FROM users u JOIN departments d ON d.id = u.department_id JOIN colleges c ON c.id = d.college_id WHERE u.id = :u""", "找不到使用者", "u", uid);
        var bands = profile.bands();
        StringBuilder sb = new StringBuilder();
        // i18n:off 送給 AI 的內容：本人的資料，照原文送，預覽時也照原文列出
        sb.append("以下是一位大學生的資料，由本人在校園組隊平台看過內容、按下同意後送出。資料已經去識別化：沒有姓名、學號、Email，也沒有技能分數與修課成績。\n\n");
        if (picked.contains("BASIC"))
            sb.append("【基本資料】\n學制：").append(degree((String) u.get("degree"))).append("，").append(u.get("year")).append(" 年級，")
              .append(u.get("college")).append("／").append(u.get("dept")).append("\n\n");
        if (picked.contains("SKILLS")) {
            sb.append("【技能階級】（三階：").append(bands.nameOf(1)).append("、").append(bands.nameOf(2)).append("、").append(bands.nameOf(3))
              .append("；「已驗證」表示有審核過的證明，或結束比賽時隊友互評確認；「修課成績」表示由修過的課推估；「自述」表示還沒有驗證）\n");
            var skills = db.list("SELECT s.name, us.level, us.trust FROM user_skills us JOIN skills s ON s.id = us.skill_id WHERE us.user_id = :u ORDER BY us.level DESC, s.name", "u", uid);
            if (skills.isEmpty()) sb.append("- 還沒有技能紀錄\n");
            for (var s : skills)
                sb.append("- ").append(s.get("name")).append("：").append(bands.nameOf(Db.i(s.get("level")))).append("（").append(SkillProfileService.trustLabel((String) s.get("trust"))).append("）\n");
            sb.append("\n");
        }
        if (picked.contains("AWARDS")) {
            sb.append("【得獎紀錄】（只列層級與名次）\n");
            var awards = db.list("SELECT level, rank FROM user_awards WHERE user_id = :u ORDER BY award_date", "u", uid);
            if (awards.isEmpty()) sb.append("- 無\n");
            for (var a : awards) sb.append("- ").append(level((String) a.get("level"))).append("，").append(rank((String) a.get("rank"))).append("\n");
            sb.append("\n");
        }
        if (picked.contains("EXPERIENCE")) {
            int joined = db.count("""
                    SELECT count(*) FROM case_members m JOIN cases c ON c.id = m.case_id
                    WHERE m.user_id = :u AND c.competition_id IS NOT NULL AND c.status IN ('FORMED','IN_PROGRESS','CLOSING','CLOSED')""", "u", uid);
            int closed = db.count("""
                    SELECT count(*) FROM case_members m JOIN cases c ON c.id = m.case_id
                    WHERE m.user_id = :u AND c.competition_id IS NOT NULL AND c.status = 'CLOSED'""", "u", uid);
            sb.append("【參賽次數】\n").append(joined == 0 ? "- 還沒有成隊參賽的紀錄\n" : "- 成隊參加過 " + joined + " 場比賽，其中 " + closed + " 場已經結束\n").append("\n");
        }
        Masker mask = masker(uid, u);
        sb.append("【成長目標】\n").append(mask.apply(goal)).append("\n\n【我想問的問題】\n").append(mask.apply(question)).append("\n\n");
        sb.append("請依序回答：\n1. 目前的能力和目標之間的落差（引用上面的資料）\n2. 未來一學期最值得補強的 3 項技能，以及原因\n")
          .append("3. 建議修習的課程類型、可以參加的競賽或專案類型\n若資料不足以判斷，請直接說明還需要哪些資訊。");
        return new Draft(system(db.scalar(String.class, "SELECT locale FROM users WHERE id = :u", "u", uid)), sb.toString(), List.copyOf(picked), mask.count);
    }

    // i18n:on

    // ---------- 目標與問題是本人自己打的字：送出前把認得的姓名與聯絡方式換掉 ----------
    private static final Pattern EMAIL = Pattern.compile("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}");
    private static final Pattern PHONE = Pattern.compile("(?<!\\d)09\\d{2}[- ]?\\d{3}[- ]?\\d{3}(?!\\d)");
    private static final Pattern STUDENT_NO = Pattern.compile("(?<![A-Za-z0-9])[A-Za-z]\\d{7,8}(?![A-Za-z0-9])");

    /** 依序套用：本人的姓名、學號、Email，同隊或有過申請邀請往來的同學姓名（長的先換），再來是任何 Email、手機號碼、學號樣式的字串 */
    static final class Masker {
        /** 要換掉的字串 → 代號；同學的代號先空著，第一次在文字裡出現時才依序編號（[同學1]、[同學2]…），送出的內容看不出平台上有多少人 */
        private final LinkedHashMap<String, String> names = new LinkedHashMap<>();
        private int classmates = 0;
        int count = 0;

        /** 本人的姓名 → [本人]；本人的學號與 Email（不管格式）→ [已遮蔽]；同隊或有過申請、邀請往來的同學姓名 → [同學N] */
        static Masker of(String ownName, String studentNo, String email, List<String> classmateNames) {
            Masker k = new Masker();
            List<String[]> pairs = new ArrayList<>();
            if (ownName != null && ownName.trim().length() >= 2) pairs.add(new String[]{ownName.trim(), "[本人]"});      // i18n:skip 遮蔽用的代號
            for (String v : new String[]{studentNo, email}) if (v != null && v.trim().length() >= 4) pairs.add(new String[]{v.trim(), "[已遮蔽]"});
            for (String n : classmateNames) if (n != null && n.trim().length() >= 2) pairs.add(new String[]{n.trim(), null});
            pairs.sort((a, b) -> b[0].length() - a[0].length());              // 長的先換，短的才不會把長的切開
            for (String[] p : pairs) k.names.putIfAbsent(p[0], p[1]);
            return k;
        }

        String apply(String text) {
            String out = text;
            for (var e : names.entrySet()) {
                Pattern p = Pattern.compile(Pattern.quote(e.getKey()), Pattern.CASE_INSENSITIVE);
                if (!p.matcher(out).find()) continue;
                if (e.getValue() == null) e.setValue("[同學" + (++classmates) + "]");      // i18n:skip 遮蔽用的代號
                out = replace(out, p, e.getValue());
            }
            out = replace(out, EMAIL, "[已遮蔽]");      // i18n:skip 遮蔽用的代號
            out = replace(out, PHONE, "[已遮蔽]");      // i18n:skip 遮蔽用的代號
            out = replace(out, STUDENT_NO, "[已遮蔽]");      // i18n:skip 遮蔽用的代號
            return out;
        }

        private String replace(String text, Pattern p, String with) {
            var m = p.matcher(text);
            StringBuilder sb = new StringBuilder();
            while (m.find()) { count++; m.appendReplacement(sb, java.util.regex.Matcher.quoteReplacement(with)); }
            m.appendTail(sb);
            return sb.toString();
        }
    }

    private Masker masker(int uid, Map<String, Object> me) {
        List<String> classmates = new ArrayList<>();
        for (var r : db.list("""
                SELECT u.name FROM users u WHERE u.id <> :u AND u.deidentified_at IS NULL AND u.id IN (
                    SELECT m2.user_id FROM case_members m1 JOIN case_members m2 ON m2.case_id = m1.case_id WHERE m1.user_id = :u
                    UNION SELECT c.owner_id FROM engagements e JOIN case_roles r ON r.id = e.case_role_id JOIN cases c ON c.id = r.case_id WHERE e.user_id = :u
                    UNION SELECT e.user_id FROM engagements e JOIN case_roles r ON r.id = e.case_role_id JOIN cases c ON c.id = r.case_id WHERE c.owner_id = :u)
                ORDER BY u.id""", "u", uid)) classmates.add((String) r.get("name"));
        return Masker.of((String) me.get("name"), (String) me.get("student_no"), (String) me.get("email"), classmates);
    }

    private static String degree(String d) { return switch (d) { case "MASTER" -> "碩士"; case "PHD" -> "博士"; default -> "學士"; }; }      // i18n:skip 送給 AI 的內容
    private static String level(String l) { return switch (l) { case "NATIONAL" -> "全國"; case "INTERNATIONAL" -> "國際"; default -> "校內"; }; }      // i18n:skip 送給 AI 的內容
    private static String rank(String r) { return switch (r) { case "FIRST" -> "第一名"; case "TOP3" -> "前三名"; case "HONORABLE" -> "佳作"; default -> "入圍"; }; }      // i18n:skip 送給 AI 的內容
}
