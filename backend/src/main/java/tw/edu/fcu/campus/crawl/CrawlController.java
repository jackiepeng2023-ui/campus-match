package tw.edu.fcu.campus.crawl;

import org.springframework.web.bind.annotation.*;
import tw.edu.fcu.campus.common.Current;

import java.util.List;
import java.util.Map;

/**
 * 比賽抓取的管理 API。路徑都在 /admin 底下，只有管理員能呼叫；學生的請求不會讓伺服器對外連線。
 */
@RestController
@RequestMapping("/api/v1/admin/crawl")
public class CrawlController {
    private final CrawlService crawl;

    public CrawlController(CrawlService crawl) { this.crawl = crawl; }

    public record SwitchIn(Boolean on) {}

    /** 總開關、聯絡方式有沒有設定、每個來源的狀態與每顆按鈕能不能按 */
    @GetMapping public Map<String, Object> overview() { return crawl.overview(); }

    /** 第一層：總開關 */
    @PutMapping("/switch") public Map<String, Object> setSwitch(@RequestBody SwitchIn in) { return crawl.setSwitch(in == null ? null : in.on(), Current.id()); }

    @PostMapping("/sources") public Map<String, Object> create(@RequestBody CrawlService.SourceIn in) { return crawl.createSource(in, Current.id()); }
    @PutMapping("/sources/{id}") public Map<String, Object> update(@PathVariable int id, @RequestBody CrawlService.SourceIn in) { return crawl.updateSource(id, in, Current.id()); }
    @DeleteMapping("/sources/{id}") public Map<String, Object> delete(@PathVariable int id) { crawl.deleteSource(id, Current.id()); return Map.of("ok", true); }

    /** 「確認已取得平台同意」 */
    @PostMapping("/sources/{id}/consent") public Map<String, Object> consent(@PathVariable int id) { return crawl.confirmConsent(id, Current.id()); }
    /** 第二層：各來源的開關 */
    @PutMapping("/sources/{id}/enabled") public Map<String, Object> enabled(@PathVariable int id, @RequestBody SwitchIn in) { return crawl.setEnabled(id, in == null ? null : in.on(), Current.id()); }
    /** 「開啟自動抓取」 */
    @PutMapping("/sources/{id}/auto") public Map<String, Object> auto(@PathVariable int id, @RequestBody SwitchIn in) { return crawl.setAuto(id, in == null ? null : in.on(), Current.id()); }
    /** 第三層：「立即抓取」 */
    @PostMapping("/sources/{id}/fetch") public Map<String, Object> fetch(@PathVariable int id) { return crawl.fetchNow(id, Current.id()); }

    @GetMapping("/candidates") public List<Map<String, Object>> candidates(@RequestParam(required = false) String status) { return crawl.candidates(status); }
    /** 「轉成草稿」：這時才讀那一頁 */
    @PostMapping("/candidates/{id}/draft") public Map<String, Object> draft(@PathVariable int id) { return crawl.draftCandidate(id, Current.id()); }
    /** 略過、放回，或記下人工表單存成了哪一筆比賽 */
    @PutMapping("/candidates/{id}") public Map<String, Object> candidate(@PathVariable int id, @RequestBody CrawlService.CandidateIn in) { return crawl.updateCandidate(id, in, Current.id()); }

    /** 「貼網址」：只讀這一頁 */
    @PostMapping("/paste") public Map<String, Object> paste(@RequestBody CrawlService.PasteIn in) { return crawl.paste(in, Current.id()); }
}
