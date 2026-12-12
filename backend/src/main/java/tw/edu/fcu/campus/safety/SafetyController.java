package tw.edu.fcu.campus.safety;

import org.springframework.web.bind.annotation.*;
import tw.edu.fcu.campus.common.Current;

import java.util.List;
import java.util.Map;

/** 信箱驗證（FR-01）、封鎖與檢舉（FR-19）、檢舉處理與停權（FR-24，/admin 開頭的只給管理員） */
@RestController
@RequestMapping("/api/v1")
public class SafetyController {
    private final SafetyService safety;
    private final EmailVerification verification;

    public SafetyController(SafetyService safety, EmailVerification verification) { this.safety = safety; this.verification = verification; }

    public record TokenIn(String token) {}

    /** 點驗證信裡的連結：不用登入（可能在另一台裝置上打開） */
    @PostMapping("/auth/verify-email")
    public Map<String, Object> verify(@RequestBody(required = false) TokenIn in) { return verification.verify(in == null ? null : in.token()); }

    @PostMapping("/me/verify-email")
    public Map<String, Object> resend() { return verification.resend(Current.id()); }

    @PostMapping("/users/{id}/block")
    public Map<String, Object> block(@PathVariable int id) { return safety.block(Current.id(), id); }

    @DeleteMapping("/users/{id}/block")
    public Map<String, Object> unblock(@PathVariable int id) { return safety.unblock(Current.id(), id); }

    @GetMapping("/me/blocks")
    public List<Map<String, Object>> blocks() { return safety.myBlocks(Current.id()); }

    @PostMapping("/messages/{id}/report")
    public Map<String, Object> report(@PathVariable long id, @RequestBody(required = false) SafetyService.ReportIn in) { return safety.report(id, Current.id(), in); }

    // ---------- 管理員 ----------
    @GetMapping("/admin/reports")
    public List<Map<String, Object>> reports(@RequestParam(required = false) String status) { return safety.reports(status); }

    @PostMapping("/admin/reports/{id}/resolve")
    public Map<String, Object> resolve(@PathVariable int id, @RequestBody(required = false) SafetyService.ResolveIn in) { return safety.resolve(id, Current.id(), in); }

    @GetMapping("/admin/users")
    public List<Map<String, Object>> users(@RequestParam(required = false) String q) { return safety.findUsers(q); }

    @GetMapping("/admin/users/suspended")
    public List<Map<String, Object>> suspended() { return safety.suspended(); }

    @PostMapping("/admin/users/{id}/suspend")
    public Map<String, Object> suspend(@PathVariable int id, @RequestBody(required = false) SafetyService.SuspendIn in) { return safety.suspendUser(id, Current.id(), in); }

    @PostMapping("/admin/users/{id}/unsuspend")
    public Map<String, Object> unsuspend(@PathVariable int id, @RequestBody(required = false) SafetyService.SuspendIn in) { return safety.unsuspendUser(id, Current.id(), in); }
}
