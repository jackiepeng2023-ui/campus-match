package tw.edu.fcu.campus.cases;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.web.bind.annotation.*;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Current;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/v1")
public class CaseController {
    private final CaseService cases;
    private final TeamService teams;
    private final ObjectMapper json;

    public CaseController(CaseService cases, TeamService teams, ObjectMapper json) { this.cases = cases; this.teams = teams; this.json = json; }

    /**
     * 開隊。3.1 的精簡表單（competitionId、title、need、skills、intro）直接建立招募中的比賽隊伍；
     * 沒有 need 欄位的是 2.0 的完整表單（AI 助理的待確認動作與 iOS 仍在用），建立草稿後再發布。
     */
    @PostMapping("/cases")
    public Map<String, Object> create(@RequestBody JsonNode body) {
        try {
            if (body.has("need")) return teams.create(Current.id(), json.treeToValue(body, TeamService.TeamIn.class));
            return cases.create(Current.id(), json.treeToValue(body, CaseService.CaseIn.class));
        } catch (com.fasterxml.jackson.core.JsonProcessingException e) { throw ApiException.badRequest("請求格式錯誤"); }
    }

    /** 隊伍牆：招募中的比賽隊伍；fit=true 只看「適合我」並依排序分數由高到低；mine=true 看我參加的隊伍 */
    @GetMapping("/cases/wall")
    public List<Map<String, Object>> wall(@RequestParam(required = false) Integer competitionId, @RequestParam(required = false) Integer skillId,
                                          @RequestParam(required = false) String q, @RequestParam(defaultValue = "false") boolean fit,
                                          @RequestParam(defaultValue = "false") boolean mine) {
        return teams.wall(Current.id(), competitionId, skillId, q, fit, mine);
    }
    @PutMapping("/cases/{id}") public Map<String, Object> update(@PathVariable int id, @RequestBody CaseService.CaseIn in) { return cases.update(id, Current.id(), in); }

    @GetMapping("/cases")
    public List<Map<String, Object>> list(@RequestParam(required = false) String status, @RequestParam(required = false) String type,
                                          @RequestParam(required = false) Integer skillId, @RequestParam(required = false) String q,
                                          @RequestParam(defaultValue = "false") boolean mine, @RequestParam(defaultValue = "false") boolean member) {
        return cases.list(Current.id(), status, type, skillId, q, mine, member);
    }

    @GetMapping("/cases/{id}") public Map<String, Object> detail(@PathVariable int id) { return cases.detail(id, Current.id(), Current.isAdmin()); }
    @PostMapping("/cases/{id}/publish") public Map<String, Object> publish(@PathVariable int id) { return cases.publish(id, Current.id()); }
    @PostMapping("/cases/{id}/cancel") public Map<String, Object> cancel(@PathVariable int id) { return cases.cancel(id, Current.id()); }
    @PostMapping("/cases/{id}/start") public Map<String, Object> start(@PathVariable int id) { return cases.start(id, Current.id()); }

    // 主線的後半段：提前成隊、退出、請離、標記已報名
    @PostMapping("/cases/{id}/form") public Map<String, Object> form(@PathVariable int id) { return teams.form(id, Current.id()); }
    @PostMapping("/cases/{id}/size-confirm") public Map<String, Object> confirmSize(@PathVariable int id, @RequestBody(required = false) TeamService.SizeIn in) { return teams.confirmSize(id, Current.id(), in); }
    @PutMapping("/cases/{id}/recruit") public Map<String, Object> adjust(@PathVariable int id, @RequestBody TeamService.AdjustIn in) { return teams.adjust(id, Current.id(), in); }
    @PostMapping("/cases/{id}/leave") public Map<String, Object> leave(@PathVariable int id) { return teams.leave(id, Current.id()); }
    @DeleteMapping("/cases/{id}/members/{userId}") public Map<String, Object> remove(@PathVariable int id, @PathVariable int userId) { return teams.remove(id, Current.id(), userId); }
    @PutMapping("/cases/{id}/advisor") public Map<String, Object> advisor(@PathVariable int id, @RequestBody TeamService.AdvisorIn in) { return teams.setAdvisorFound(id, Current.id(), in); }
    @PostMapping("/cases/{id}/registration") public Map<String, Object> register(@PathVariable int id) { return teams.markRegistered(id, Current.id()); }
    @DeleteMapping("/cases/{id}/registration") public Map<String, Object> unregister(@PathVariable int id) { return teams.unmarkRegistered(id, Current.id()); }
    @GetMapping("/cases/{id}/engagements") public List<Map<String, Object>> engagements(@PathVariable int id) {
        cases.detail(id, Current.id(), Current.isAdmin());
        return cases.engagementsOfCase(id);
    }

    @PostMapping("/roles/{roleId}/engagements")
    public Map<String, Object> engage(@PathVariable int roleId, @RequestBody CaseService.EngagementIn in) { return cases.createEngagement(roleId, Current.id(), in); }

    @GetMapping("/me/engagements") public List<Map<String, Object>> mine() { return cases.myEngagements(Current.id()); }
    @PostMapping("/engagements/{id}/accept") public Map<String, Object> accept(@PathVariable int id) { return cases.accept(id, Current.id()); }
    @PostMapping("/engagements/{id}/decline") public Map<String, Object> decline(@PathVariable int id) { return cases.decline(id, Current.id()); }
    @PostMapping("/engagements/{id}/withdraw") public Map<String, Object> withdraw(@PathVariable int id) { return cases.withdraw(id, Current.id()); }
}
