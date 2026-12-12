package tw.edu.fcu.campus.user;

import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Current;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.common.Messages;
import tw.edu.fcu.campus.config.DbInit;
import tw.edu.fcu.campus.config.DemoClock;
import tw.edu.fcu.campus.llm.ExtractService;
import tw.edu.fcu.campus.notify.ApnsSender;
import tw.edu.fcu.campus.notify.MailChannel;
import tw.edu.fcu.campus.profile.SkillProfileService;

import java.time.Duration;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1")
public class UserController {
    private final UserService users;
    private final Db db;
    private final DbInit dbInit;
    private final ExtractService extract;
    private final PeopleService people;
    private final DemoClock clock;
    private final MailChannel mail;
    private final ApnsSender apns;
    private final Messages messages;

    public UserController(UserService users, Db db, DbInit dbInit, ExtractService extract, PeopleService people, DemoClock clock, MailChannel mail, ApnsSender apns, Messages messages) {
        this.users = users; this.db = db; this.dbInit = dbInit; this.extract = extract; this.people = people; this.clock = clock; this.mail = mail; this.apns = apns; this.messages = messages;
    }

    // ----- 公開 -----
    @PostMapping("/auth/register") public Map<String, Object> register(@RequestBody UserService.RegisterIn in) { return users.register(in); }
    @PostMapping("/auth/login") public Map<String, Object> login(@RequestBody UserService.LoginIn in) { return users.login(in); }
    @GetMapping("/health") public Map<String, Object> health() { return Map.of("status", dbInit.ready ? "ok" : "starting", "ready", dbInit.ready); }

    /**
     * 伺服器文字的英文字典（中文句型 → 英文句型）。網頁的英文介面啟動時拿一次，用來把錯誤訊息、通知、系統訊息、固定選項顯示成英文。
     * 不用登入就能拿：登入頁的錯誤訊息也要用。內容只有介面文字，沒有任何使用者資料。
     */
    @GetMapping(value = "/meta/i18n/{lang}", produces = "application/json;charset=UTF-8")
    public ResponseEntity<String> i18n(@PathVariable String lang) {
        if (!Messages.EN.equals(lang)) throw ApiException.notFound("沒有這個語言的字典");
        return ResponseEntity.ok().cacheControl(CacheControl.maxAge(Duration.ofMinutes(5))).body(messages.json());
    }

    /**
     * 隱私權政策、服務條款、開源授權與素材來源（繁體中文與英文）。網頁的 /privacy、/terms、/licenses 與 App 的「關於」都讀這一份，兩邊的文字因此相同。
     * 不用登入就能拿：註冊前就要看得到。檔案是 resources/legal/legal.json，要改文字改那裡。
     */
    @GetMapping(value = "/meta/legal", produces = "application/json;charset=UTF-8")
    public ResponseEntity<String> legal() { return ResponseEntity.ok().cacheControl(CacheControl.maxAge(Duration.ofMinutes(5))).body(LEGAL); }
    private static final String LEGAL = readLegal();
    private static String readLegal() {
        try (var in = UserController.class.getResourceAsStream("/legal/legal.json")) {
            if (in == null) throw new IllegalStateException("找不到 legal/legal.json");      // i18n:skip 打包錯誤，只進紀錄
            return new String(in.readAllBytes(), java.nio.charset.StandardCharsets.UTF_8);
        } catch (java.io.IOException e) { throw new IllegalStateException("讀不到 legal/legal.json", e); }      // i18n:skip 打包錯誤，只進紀錄
    }

    /** 表單用參考資料 */
    @GetMapping("/meta")
    public Map<String, Object> meta() {
        return Map.ofEntries(Map.entry("colleges", db.list("SELECT id, name FROM colleges ORDER BY id")),
                Map.entry("departments", db.list("SELECT d.id, d.name, d.college_id \"collegeId\", c.name college FROM departments d JOIN colleges c ON c.id = d.college_id ORDER BY c.id, d.id")),
                Map.entry("skills", db.list("SELECT id, name, category, description FROM skills ORDER BY category, id")),
                Map.entry("currentAcademicYear", users.currentAcademicYear()),      // 科目清單改由 GET /courses 依 系所×學制×入學學年度 查詢（全校兩萬多筆，不再隨 /meta 回傳）
                Map.entry("caseTypes", List.of(Map.of("code", "PROJECT", "label", "專題"), Map.of("code", "COMPETITION", "label", "競賽"),
                        Map.of("code", "SHORT_TERM", "label", "短期支援"), Map.of("code", "RESEARCH", "label", "研究協作"))),
                Map.entry("levelBands", db.list("SELECT degree_group \"degreeGroup\", tier, name, min_score \"minScore\" FROM level_bands ORDER BY degree_group, tier")),
                Map.entry("maxSkillsPerEvidence", db.scalar(Integer.class, "SELECT value FROM system_params WHERE key = 'max_skills_per_evidence'")),
                Map.entry("termsVersion", UserService.TERMS_VERSION),
                Map.entry("demo", dbInit.isDemo()),                                   // 登入頁只在 Demo 模式列出示範帳號
                // 伺服器的現在時間：畫面上的「還有幾小時」「今天、昨天」用它算，不用瀏覽器的時間（示範模式的日期是固定的，Demo 時還會快轉）
                Map.entry("now", clock.instant().toString()),
                Map.entry("demoDate", clock.pinnedDate() == null ? "" : clock.pinnedDate().toString()),   // 示範基準日；空字串表示用真實日期
                Map.entry("mailEnabled", mail.enabled()),                             // 這台伺服器有沒有設定寄信、推播：帳號設定的「通知」用來說明通知會送到哪裡
                Map.entry("mailMessageGapMinutes", mail.messageGapMinutes()),
                Map.entry("pushEnabled", apns.configured()),
                Map.entry("certificateCatalog", db.list("""
                        SELECT c.id, c.name, c.issuer, c.score, c.note,
                               (SELECT string_agg(s.name, '、' ORDER BY s.name) FROM certificate_catalog_skills cs JOIN skills s ON s.id = cs.skill_id WHERE cs.catalog_id = c.id) skills
                        FROM certificate_catalog c ORDER BY c.issuer NULLS LAST, c.score, c.name""")),
                Map.entry("awardMatrix", db.list("SELECT rank, level, score FROM award_matrix ORDER BY rank, level")));
    }

    // ----- 本人 -----
    @GetMapping("/me") public Map<String, Object> me() { return users.me(Current.id()); }
    @PutMapping("/me/grades")
    public Map<String, Object> grades(@RequestBody List<UserService.GradeIn> in) {
        int uid = Current.id();
        Map<String, Object> me = users.upsertGrades(uid, in);
        // 還沒有任何技能對照的課：背景擷取課綱並由 AI（或關鍵字）對到 Skill 資料庫的 1–5 個技能，完成後通知學生
        for (UserService.GradeIn g : in) if (g.courseId() != null) extract.enqueueIfUnmapped(g.courseId(), uid);
        return me;
    }
    @DeleteMapping("/me/grades/{id}") public Map<String, Object> deleteGrade(@PathVariable int id) { return users.deleteGrade(Current.id(), id); }
    @PutMapping("/me/skills") public Map<String, Object> skills(@RequestBody List<UserService.SkillIn> in) { return users.upsertSkills(Current.id(), in); }
    @DeleteMapping("/me/skills/{skillId}") public Map<String, Object> deleteSkill(@PathVariable int skillId) { return users.deleteSkill(Current.id(), skillId); }
    /** 證照／作品集／自我評估：自述證據，可附證明連結，由管理員驗證後成為「已驗證」 */
    @PostMapping("/me/credentials") public Map<String, Object> credential(@RequestBody SkillProfileService.CredentialIn in) { return users.addCredential(Current.id(), in); }
    @DeleteMapping("/me/credentials/{id}") public Map<String, Object> deleteCredential(@PathVariable int id) { return users.deleteCredential(Current.id(), id); }
    public record ConsentIn(Boolean agree) {}
    /** AI 助理同意（可隨時撤回；未同意時助理只用規則模式，不呼叫外部 AI） */
    @PostMapping("/me/consents/ai") public Map<String, Object> aiConsent(@RequestBody ConsentIn in) { return users.setAiConsent(Current.id(), in.agree() != null && in.agree()); }
    @PostMapping("/me/awards") public Map<String, Object> award(@RequestBody UserService.AwardIn in) { return users.addAward(Current.id(), in); }
    @DeleteMapping("/me/awards/{id}") public Map<String, Object> deleteAward(@PathVariable int id) { return users.deleteAward(Current.id(), id); }
    /** 履歷上自己填的欄位：開放被邀請、自我介紹、頭像、合作偏好、可合作時段、每週時數、要不要公開證照與得獎的名稱 */
    @PutMapping("/me/profile") public Map<String, Object> profile(@RequestBody UserService.ProfileIn in) { return users.updateProfile(Current.id(), in); }
    /** 介面語言：zh-TW 或 en。網頁切換語言、或第一次登入時存進來 */
    @PutMapping("/me/locale") public Map<String, Object> locale(@RequestBody Map<String, Object> in) { return users.setLocale(Current.id(), in.get("locale")); }
    @PutMapping("/me/availability") public Map<String, Object> availability(@RequestBody UserService.AvailabilityIn in) { return users.updateAvailability(Current.id(), in); }
    @PostMapping("/me/graduation") public Map<String, Object> graduation(@RequestBody UserService.GraduationIn in) { return users.confirmGraduation(Current.id(), in); }

    @DeleteMapping("/me")
    public ResponseEntity<Void> deleteMe() { users.deleteAccount(Current.id()); return ResponseEntity.noContent().build(); }

    /** 公開檔案：只回傳技能階級與「自述／已驗證」，絕不含分數與原始成績（D16） */
    @GetMapping("/users/{id}") public Map<String, Object> publicProfile(@PathVariable int id) { return users.publicProfile(id, Current.id()); }

    /** 別人看得到的履歷（網頁的個人頁與「看履歷」用）：技能階級、合作偏好、合作標籤、參賽紀錄；沒有任何分數 */
    @GetMapping("/users/{id}/resume") public Map<String, Object> resume(@PathVariable int id) { return people.resume(id, Current.id()); }

    /** 找同學：開放被邀請的同學。caseId 是我當隊長的隊伍時依那支隊伍還缺的技能排序；skillId、q 是篩選 */
    @GetMapping("/people")
    public Map<String, Object> people(@RequestParam(required = false) Integer caseId, @RequestParam(required = false) Integer skillId, @RequestParam(required = false) String q,
                                      @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return people.people(Current.id(), caseId, skillId, q, page, size);
    }
}
