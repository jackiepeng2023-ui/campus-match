package tw.edu.fcu.campus.ranking;

import net.jqwik.api.*;
import net.jqwik.api.constraints.IntRange;
import net.jqwik.api.constraints.Size;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.Random;

import static org.junit.jupiter.api.Assertions.*;

/** 名次的決定性（規格書第 14 節「同樣的資料與權重得到同樣的名次」；缺陷報告 DEF-003） */
@Label("名次：同樣的資料得到同樣的名次")
class RankingOrderPropertyTest {
    /** 分數與手上隊伍數都只有兩、三種，很容易同分 */
    private static List<RankingEngine.Result> people(List<Integer> seeds) {
        List<RankingEngine.Result> out = new ArrayList<>();
        for (int i = 0; i < seeds.size(); i++) out.add(new RankingEngine.Result(i + 1, true, List.of(), 60 + seeds.get(i) % 3, Map.of(), List.of(), seeds.get(i) / 3 % 2));
        return out;
    }

    @Property
    @Label("MR-5：候選人從資料庫讀出來的先後順序，不影響名次")
    void readingOrderDoesNotMatter(@ForAll @Size(min = 2, max = 20) List<@IntRange(min = 0, max = 100) Integer> seeds, @ForAll Random random) {
        List<RankingEngine.Result> a = people(seeds), b = new ArrayList<>(a);
        Collections.shuffle(b, random);
        assertEquals(a.stream().sorted(RankingService.ORDER).map(RankingEngine.Result::userId).toList(), b.stream().sorted(RankingService.ORDER).map(RankingEngine.Result::userId).toList());
    }

    @Property
    @Label("DF-3：名單的排序規則和權重調整器預覽的排序規則一致")
    void sameRuleAsTheTuner(@ForAll @Size(min = 2, max = 20) List<@IntRange(min = 0, max = 100) Integer> seeds) {
        var skillOnly = new RankingEngine.Weights(1, 0, 0, 0, 0);
        List<RankingEngine.Result> list = people(seeds);
        List<WeightTuner.Row> rows = list.stream().map(r -> new WeightTuner.Row(r.userId(), Map.of("S", r.score() / 100), r.activeCases())).toList();
        assertEquals(WeightTuner.order(rows, skillOnly), list.stream().sorted(RankingService.ORDER).map(RankingEngine.Result::userId).toList());
    }
}
