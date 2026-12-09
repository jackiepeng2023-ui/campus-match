package tw.edu.fcu.campus.llm;

import org.springframework.web.bind.annotation.*;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Current;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.notify.NotificationService;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 管理員後台的 AI 總開關（待改進事項 題 3）。
 * 金鑰仍然只從環境變數讀，這裡不收、不存、也不顯示金鑰；開關只決定「有金鑰的時候要不要用」。
 * 關掉之後不必重啟：AI 助理、AI 擷取、成長建議的「請 AI 回答」馬上改走固定流程。路徑在 /admin 底下，只有管理員能呼叫。
 */
@RestController
@RequestMapping("/api/v1/admin/ai")
public class AiSwitchController {
    private final ClaudeClient claude;
    private final Db db;
    private final NotificationService notify;

    public AiSwitchController(ClaudeClient claude, Db db, NotificationService notify) { this.claude = claude; this.db = db; this.notify = notify; }

    @GetMapping
    public Map<String, Object> status() {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("hasKey", claude.hasKey()); m.put("switchOn", claude.switchedOn()); m.put("enabled", claude.enabled());
        m.put("model", claude.model()); m.put("fastModel", claude.fastModel());
        return m;
    }

    public record SwitchIn(Boolean on) {}

    @PutMapping
    public Map<String, Object> set(@RequestBody SwitchIn in) {
        if (in == null || in.on() == null) throw ApiException.badRequest("請給 on：true 是開，false 是關");
        db.exec("INSERT INTO system_params (key, value, label) VALUES ('ai_enabled', :v, 'AI 功能總開關（1 開、0 關）') ON CONFLICT (key) DO UPDATE SET value = :v", "v", in.on() ? 1 : 0);
        notify.log(Current.id(), "system", null, in.on() ? "AI_SWITCH_ON" : "AI_SWITCH_OFF", null);
        return status();
    }
}
