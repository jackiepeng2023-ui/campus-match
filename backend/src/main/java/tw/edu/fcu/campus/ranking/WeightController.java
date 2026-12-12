package tw.edu.fcu.campus.ranking;

import org.springframework.web.bind.annotation.*;
import tw.edu.fcu.campus.common.Current;

import java.util.Map;

/** 權重調整器與推薦快照（FR-26、FR-23）；/admin 開頭，只給管理員 */
@RestController
@RequestMapping("/api/v1/admin")
public class WeightController {
    private final WeightTuner tuner;

    public WeightController(WeightTuner tuner) { this.tuner = tuner; }

    @GetMapping("/weights")
    public Map<String, Object> state() { return tuner.state(); }

    @PostMapping("/weights/preview")
    public Map<String, Object> preview(@RequestBody(required = false) WeightTuner.PreviewIn in) { return tuner.preview(in); }

    @PutMapping("/weights")
    public Map<String, Object> save(@RequestBody(required = false) WeightTuner.SaveIn in) { return tuner.save(Current.id(), in); }

    @GetMapping("/snapshots/{id}")
    public Map<String, Object> snapshot(@PathVariable int id) { return tuner.snapshot(id); }
}
