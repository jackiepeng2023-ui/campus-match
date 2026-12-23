package tw.edu.fcu.campus.agent;

import org.springframework.web.bind.annotation.*;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Current;
import tw.edu.fcu.campus.common.Db;

import java.util.*;

/**
 * 三個媒合 Agent 與其資料（競賽、教師）的 API。
 * Agent 都可以單獨呼叫（網頁的「競賽」「找隊友」「找老師」頁），也可以由 AI 助理當成工具串起來用（/assistant）。
 */
@RestController
@RequestMapping("/api/v1")
public class AgentController {
    private final Db db;
    private final CatalogService catalog;
    private final CompetitionAgent competitionAgent;
    private final StudentAgent studentAgent;
    private final TeacherAgent teacherAgent;
    private final tw.edu.fcu.campus.notify.NotificationService notify;
    private final StudentCompetitionService mine;

    public AgentController(Db db, CatalogService catalog, CompetitionAgent competitionAgent, StudentAgent studentAgent, TeacherAgent teacherAgent,
                           tw.edu.fcu.campus.notify.NotificationService notify, StudentCompetitionService mine) {
        this.db = db; this.catalog = catalog; this.competitionAgent = competitionAgent; this.studentAgent = studentAgent; this.teacherAgent = teacherAgent; this.notify = notify;
        this.mine = mine;
    }

    /** 學生帶比賽編號進來的地方：沒有上架的比賽（還沒審核的投稿、草稿、已停用）當成不存在 */
    private void requireListed(Integer competitionId) {
        if (competitionId != null && !Current.isAdmin()) catalog.listed(competitionId);
    }

    private static void studentOnly() { if (Current.isAdmin()) throw ApiException.forbidden("這是學生的功能"); }

    // ----- 競賽 Agent -----
    /** 推薦競賽：優點、弱項、能力缺口 */
    @GetMapping("/agents/competitions")
    public Map<String, Object> recommendCompetitions(@RequestParam(required = false) Integer limit, @RequestParam(required = false) String category) {
        Map<String, Object> out = competitionAgent.recommend(Current.id(), limit, category);
        Set<Integer> wanted = mine.wantedIds(Current.id());
        for (Object o : (List<?>) out.get("recommended")) { @SuppressWarnings("unchecked") Map<String, Object> m = (Map<String, Object>) o; m.put("wanted", wanted.contains((Integer) m.get("id"))); }
        return out;
    }

    /** 競賽清單（全部已核准的競賽；status=open 只看還能報名的） */
    @GetMapping("/competitions")
    public List<Map<String, Object>> competitions(@RequestParam(required = false) String status, @RequestParam(required = false) String category, @RequestParam(required = false) String q) {
        String kw = q == null || q.isBlank() ? null : q.trim().toLowerCase();
        Set<Integer> wanted = Current.isAdmin() ? Set.of() : mine.wantedIds(Current.id());
        return catalog.competitions(true).stream().map(catalog::view).peek(m -> m.put("wanted", wanted.contains((Integer) m.get("id"))))
                .filter(m -> status == null || status.isBlank() || "all".equalsIgnoreCase(status) || ("open".equalsIgnoreCase(status) ? !"CLOSED".equals(m.get("status")) : status.equalsIgnoreCase((String) m.get("status"))))
                .filter(m -> category == null || category.isBlank() || category.equals(m.get("category")))
                .filter(m -> kw == null || (m.get("name") + " " + m.get("shortName") + " " + m.get("organizer") + " " + m.get("description")).toLowerCase().contains(kw))
                .toList();
    }

    /** 競賽詳情＋我的契合度（學生）；管理員只看資料 */
    @GetMapping("/competitions/{id}")
    public Map<String, Object> competition(@PathVariable int id) {
        if (Current.isAdmin()) return mine.adminView(id);
        if (!catalog.competition(id).approved() && !mine.linkedTo(Current.id(), id)) throw ApiException.notFound("找不到競賽");     // 沒上架的看不到；已經有隊伍連到它的除外
        Map<String, Object> m = competitionAgent.fitFor(Current.id(), id);
        m.put("wanted", mine.wantedIds(Current.id()).contains(id));
        m.put("myCases", db.list("""
                SELECT c.id, c.title, c.status FROM cases c WHERE c.competition_id = :c AND c.status NOT IN ('CANCELLED','EXPIRED')
                  AND EXISTS (SELECT 1 FROM case_members m WHERE m.case_id = c.id AND m.user_id = :u) ORDER BY c.id DESC""", "c", id, "u", Current.id()));
        m.put("openTeams", db.list("""
                SELECT c.id, c.title, u.name "ownerName", c.apply_deadline "applyDeadline",
                       (SELECT coalesce(sum(r.headcount - r.filled_count), 0) FROM case_roles r WHERE r.case_id = c.id) seats
                FROM cases c JOIN users u ON u.id = c.owner_id WHERE c.competition_id = :c AND c.status = 'OPEN' ORDER BY c.apply_deadline""", "c", id));
        return m;
    }

    // ----- 想參加的比賽（學生自己選；個人頁的成長方向先列這些） -----
    @GetMapping("/me/wanted-competitions")
    public Map<String, Object> wanted() { studentOnly(); return mine.wanted(Current.id()); }

    @PutMapping("/me/wanted-competitions/{competitionId}")
    public Map<String, Object> want(@PathVariable int competitionId) { studentOnly(); return mine.want(Current.id(), competitionId); }

    @DeleteMapping("/me/wanted-competitions/{competitionId}")
    public Map<String, Object> unwant(@PathVariable int competitionId) { studentOnly(); return mine.unwant(Current.id(), competitionId); }

    // ----- 學生投稿比賽：管理員核准後才上架、才能開隊 -----
    @GetMapping("/me/competition-submissions")
    public Map<String, Object> submissions() { studentOnly(); return mine.mine(Current.id()); }

    @PostMapping("/me/competition-submissions")
    public Map<String, Object> submit(@RequestBody StudentCompetitionService.SubmitIn in) { studentOnly(); return mine.submit(Current.id(), in); }

    @DeleteMapping("/me/competition-submissions/{id}")
    public Map<String, Object> withdrawSubmission(@PathVariable int id) { studentOnly(); mine.withdraw(Current.id(), id); return Map.of("ok", true); }

    // ----- 學生 Agent -----
    /** 推薦互補隊友：互補原因、團隊缺口、建議組合 */
    @PostMapping("/agents/teammates")
    public Map<String, Object> teammates(@RequestBody StudentAgent.Req req) { requireListed(req.competitionId()); return StudentAgent.forStudents(studentAgent.recommend(Current.id(), req)); }

    // ----- 教師 Agent -----
    /** 推薦指導老師：專長契合原因、待確認條件 */
    @PostMapping("/agents/teachers")
    public Map<String, Object> recommendTeachers(@RequestBody TeacherAgent.Req req) { requireListed(req.competitionId()); return teacherAgent.recommend(Current.id(), req); }

    @GetMapping("/teachers")
    public List<Map<String, Object>> teachers(@RequestParam(required = false) Integer departmentId, @RequestParam(required = false) Integer skillId, @RequestParam(required = false) String q) {
        String kw = q == null || q.isBlank() ? null : q.trim().toLowerCase();
        return catalog.teachers(!Current.isAdmin()).stream()
                .filter(t -> departmentId == null || departmentId.equals(t.departmentId()))
                .filter(t -> skillId == null || t.skills().containsKey(skillId))
                .filter(t -> kw == null || (t.name() + " " + t.department() + " " + t.expertise() + " " + t.research()).toLowerCase().contains(kw))
                .map(catalog::view).toList();
    }

    /**
     * 找老師頁：全部老師依優先順序完整排列（專長相符的在前，其他老師接在後面），可搜尋、可依系所篩選，分頁回傳。
     * competitionId 有值時依那場比賽需要的技能排；沒有就用「我的系所優先」。不回傳分數與名次，也沒有任何聯絡方式。
     */
    @GetMapping("/teachers/ranking")
    public Map<String, Object> teacherRanking(@RequestParam(required = false) Integer competitionId, @RequestParam(required = false) String q,
                                              @RequestParam(required = false) Integer departmentId, @RequestParam(required = false) Integer page,
                                              @RequestParam(required = false) Integer size) {
        CatalogService.Comp comp = competitionId == null ? null : catalog.competition(competitionId);
        if (comp != null && !comp.approved() && !Current.isAdmin()) throw tw.edu.fcu.campus.common.ApiException.notFound("找不到競賽");       // 還沒審核的比賽，學生看不到
        return teacherAgent.ranking(Current.id(), comp, q, departmentId, page, size);
    }

    @GetMapping("/teachers/{id}")
    public Map<String, Object> teacher(@PathVariable int id) {
        Map<String, Object> t = catalog.teacherDetail(id);
        if (!Boolean.TRUE.equals(t.get("active")) && !Current.isAdmin()) throw tw.edu.fcu.campus.common.ApiException.notFound("找不到教師");   // 已下架的教師只有管理員看得到
        return t;
    }

    // ----- 管理：競賽與教師資料（人工維護；AI 擷取的草稿見 /admin/extract/*） -----
    @GetMapping("/admin/competitions")
    public List<Map<String, Object>> adminCompetitions() {
        var info = mine.reviewInfo();                                           // 學生投稿的：誰投的、審核狀態
        return catalog.competitions(false).stream().map(catalog::view).peek(m -> { var x = info.get((Integer) m.get("id")); if (x != null) m.putAll(x); }).toList();
    }

    @PostMapping("/admin/competitions")
    public Map<String, Object> addCompetition(@RequestBody CatalogService.CompIn in) { return mine.adminSave(null, in, Current.id()); }

    @PutMapping("/admin/competitions/{id}")
    public Map<String, Object> updateCompetition(@PathVariable int id, @RequestBody CatalogService.CompIn in) { return mine.adminSave(id, in, Current.id()); }

    public record ApproveIn(Boolean approved) {}

    @PutMapping("/admin/competitions/{id}/approval")
    public Map<String, Object> approveCompetition(@PathVariable int id, @RequestBody ApproveIn in) {
        return mine.adminApprove(id, in.approved() == null || in.approved(), Current.id());
    }

    /** 退回學生投稿的比賽：要寫原因，投稿人會收到通知 */
    @PutMapping("/admin/competitions/{id}/reject")
    public Map<String, Object> rejectCompetition(@PathVariable int id, @RequestBody StudentCompetitionService.RejectIn in) { return mine.adminReject(id, in, Current.id()); }

    @DeleteMapping("/admin/competitions/{id}")
    public Map<String, Object> deleteCompetition(@PathVariable int id) { catalog.deleteCompetition(id); return Map.of("ok", true); }

    @PostMapping("/admin/teachers")
    public Map<String, Object> addTeacher(@RequestBody CatalogService.TeacherIn in) { return catalog.saveTeacher(null, in, "ADMIN"); }

    @PutMapping("/admin/teachers/{id}")
    public Map<String, Object> updateTeacher(@PathVariable int id, @RequestBody CatalogService.TeacherIn in) { return catalog.saveTeacher(id, in, "ADMIN"); }

    public record ActiveIn(Boolean active) {}

    /** 教師要求下架（或恢復）：停用後不出現在名單與教師 Agent 的推薦裡；資料列保留，之後重新匯入公開網頁也不會被加回來 */
    @PutMapping("/admin/teachers/{id}/active")
    public Map<String, Object> setTeacherActive(@PathVariable int id, @RequestBody ActiveIn in) {
        boolean active = in.active() == null || in.active();
        catalog.setTeacherActive(id, active);
        notify.log(Current.id(), "teacher", id, active ? "ACTIVATE" : "DEACTIVATE", null);
        return catalog.teacherDetail(id);
    }

    /** 核准或退回 AI 對到的教師技能（信心未達門檻者） */
    @PutMapping("/admin/teachers/{id}/skills/{skillId}")
    public Map<String, Object> approveTeacherSkill(@PathVariable int id, @PathVariable int skillId, @RequestBody ApproveIn in) {
        catalog.approveTeacherSkill(id, skillId, in.approved() == null || in.approved());
        return catalog.teacherDetail(id);
    }

    /** 待核准的教師技能（AI 擷取、信心未達門檻） */
    @GetMapping("/admin/teacher-skills/pending")
    public List<Map<String, Object>> pendingTeacherSkills() {
        return db.list("""
                SELECT t.id "teacherId", t.name teacher, d.name department, ts.skill_id "skillId", s.name skill, ts.confidence, ts.source, left(t.expertise, 120) expertise
                FROM teacher_skills ts JOIN teachers t ON t.id = ts.teacher_id JOIN skills s ON s.id = ts.skill_id LEFT JOIN departments d ON d.id = t.department_id
                WHERE NOT ts.approved ORDER BY ts.confidence DESC, t.name LIMIT 300""");
    }
}
