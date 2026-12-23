package tw.edu.fcu.campus.ranking;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.config.DemoClock;
import tw.edu.fcu.campus.notify.NotificationService;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

/**
 * 權重調整器的服務層（預覽、回放、儲存），用 Mockito 換掉資料庫、名單、時鐘與通知，只測這個類別自己的判斷。
 * 替身的角色：Db 與 RankingService 是 Stub（給固定資料）；儲存時的 Db 與 NotificationService 是 Mock（驗證寫了幾次、寫了什麼）。
 * 真的 SQL 由 backend/tools/safety_e2e.py 接真的 PostgreSQL 驗證。
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
@DisplayName("權重調整器：服務層（Mockito）")
class WeightTunerWithMocksTest {
    @Mock Db db;
    @Mock RankingService ranking;
    @Mock DemoClock clock;
    @Mock NotificationService notify;
    WeightTuner tuner;

    static final Map<String, Object> DEFAULTS = Map.of("S", 40, "T", 20, "R", 20, "P", 10, "C", 10);
    static final Map<String, Object> CROSS_FIRST = Map.of("S", 10, "T", 10, "R", 10, "P", 10, "C", 60);

    @BeforeEach
    void setUp() {
        tuner = new WeightTuner(db, ranking, clock, notify);
        when(ranking.weights()).thenReturn(RankingEngine.Weights.DEFAULT);
        when(clock.instant()).thenReturn(Instant.parse("2026-12-08T00:00:00Z"));
        when(db.list(startsWith("SELECT key, label"))).thenReturn(List.of(Map.of("key", "S", "label", "技能符合度"), Map.of("key", "C", "label", "跨系互補")));
    }

    // ---------- 儲存 ----------
    private String rejected(Map<String, Object> w, String reason) {
        String m = assertThrows(ApiException.class, () -> tuner.save(1, new WeightTuner.SaveIn(w, reason))).getMessage();
        verify(db, never()).exec(anyString(), any(Object[].class));
        verify(db, never()).insertReturningId(anyString(), any(Object[].class));
        verifyNoInteractions(notify);
        return m;
    }

    @Test
    @DisplayName("沒寫原因、原因太長、沒有變更：都拒絕，而且一筆都不寫")
    void refusesToSaveWithoutWritingAnything() {
        assertEquals("請寫下這次調整的原因", rejected(CROSS_FIRST, null));
        assertEquals("請寫下這次調整的原因", rejected(CROSS_FIRST, "   "));
        assertEquals("調整原因最多 300 個字", rejected(CROSS_FIRST, "字".repeat(301)));
        assertEquals("權重沒有變更", rejected(DEFAULTS, "試試看"));
        assertEquals("權重須包含 S、T、R、P、C 五項", assertThrows(ApiException.class, () -> tuner.save(1, null)).getMessage());
    }

    @ParameterizedTest(name = "原因 {0} 個字可以存")
    @CsvSource({"1", "299", "300"})
    void savesEveryWeightOnceAndLeavesATrail(int length) {
        when(db.insertReturningId(contains("ranking_weight_changes"), any(Object[].class))).thenReturn(77);
        tuner.save(9, new WeightTuner.SaveIn(CROSS_FIRST, " " + "字".repeat(length) + " "));

        ArgumentCaptor<Object> written = ArgumentCaptor.forClass(Object.class);
        verify(db, times(5)).exec(startsWith("UPDATE ranking_weights"), written.capture(), written.capture(), written.capture(), written.capture());
        Map<Object, Object> byKey = new HashMap<>();
        List<Object> v = written.getAllValues();
        for (int i = 0; i < v.size(); i += 4) byKey.put(v.get(i + 3), v.get(i + 1));
        assertEquals(Map.of("S", new BigDecimal("0.10"), "T", new BigDecimal("0.10"), "R", new BigDecimal("0.10"), "P", new BigDecimal("0.10"), "C", new BigDecimal("0.60")), byKey);

        ArgumentCaptor<String> detail = ArgumentCaptor.forClass(String.class);
        verify(notify, times(1)).log(eq(9), eq("ranking_weights"), eq(77), eq("UPDATE"), detail.capture());
        assertTrue(detail.getValue().contains("\"old\":{\"S\":40") && detail.getValue().contains("\"new\":{\"S\":10") && detail.getValue().contains("\"reason\":\"字"), detail.getValue());
    }

    // ---------- 回放 ----------
    private static Map<String, Object> item(int user, double skill, double cross) {
        return Map.of("user_id", user, "active_cases", 0, "b", "{\"S\":" + skill + ",\"T\":1,\"R\":0.5,\"P\":1,\"C\":" + cross + "}");
    }

    /** 名單 n 人：編號 i 的技能分數依序變低；picked 是被核准的人，他的跨系是 1，其他人是 0 */
    private void snapshot(int id, int n, int picked) {
        List<Map<String, Object>> rows = new ArrayList<>();
        for (int i = 1; i <= n; i++) rows.add(item(i, 1 - i * 0.05, i == picked ? 0.2 : 0));
        when(db.list(contains("FROM recommendation_snapshot_items WHERE snapshot_id"), eq("s"), eq(id))).thenReturn(rows);
    }

    @Test
    @DisplayName("回放：平均名次、前五名人數；名單裡沒有這個人就不算")
    void replayAveragesRanksOfAcceptedPeople() {
        when(db.list(contains("e.status = 'ACCEPTED'"))).thenReturn(List.of(
                Map.of("user_id", 5, "snapshot_id", 1), Map.of("user_id", 7, "snapshot_id", 2), Map.of("user_id", 99, "snapshot_id", 1)));
        snapshot(1, 10, 5); snapshot(2, 10, 7);
        var skillOnly = new RankingEngine.Weights(1, 0, 0, 0, 0);
        var crossOnly = new RankingEngine.Weights(0, 0, 0, 0, 1);
        var out = tuner.replay(skillOnly, crossOnly);
        assertEquals(2, out.get("accepted"), "99 號不在快照裡，不列入");
        assertEquals(6.0, out.get("currentAvgRank"), "只看技能：第 5 名與第 7 名，平均 6");
        assertEquals(1.0, out.get("nextAvgRank"), "只看跨系：兩位都是第 1 名");
        assertEquals(1, out.get("currentTop5"), "第 5 名算前五，第 7 名不算");
        assertEquals(2, out.get("nextTop5"));
        var swapped = tuner.replay(crossOnly, skillOnly);
        assertEquals(2, swapped.get("currentTop5")); assertEquals(1, swapped.get("nextTop5"));
    }

    @Test
    @DisplayName("回放：沒有被核准的紀錄時平均名次是空的，不會除以零；讀不到的列略過")
    void replayWithoutDataOrWithBrokenRows() {
        when(db.list(contains("e.status = 'ACCEPTED'"))).thenReturn(List.of());
        var none = tuner.replay(RankingEngine.Weights.DEFAULT, RankingEngine.Weights.DEFAULT);
        assertEquals(0, none.get("accepted")); assertNull(none.get("currentAvgRank")); assertNull(none.get("nextAvgRank"));

        when(db.list(contains("e.status = 'ACCEPTED'"))).thenReturn(List.of(Map.of("user_id", 2, "snapshot_id", 3)));
        when(db.list(contains("FROM recommendation_snapshot_items WHERE snapshot_id"), eq("s"), eq(3))).thenReturn(List.of(
                Map.of("user_id", 1, "active_cases", 0, "b", "{壞掉的 JSON"), item(2, 0.5, 0)));
        assertEquals(1.0, tuner.replay(RankingEngine.Weights.DEFAULT, RankingEngine.Weights.DEFAULT).get("currentAvgRank"));
    }

    // ---------- 預覽 ----------
    private static RankingEngine.Result result(int user, double s, double c) {
        Map<String, Double> b = Map.of("S", s, "T", 1.0, "R", 0.5, "P", 1.0, "C", c);
        return new RankingEngine.Result(user, true, List.of(), WeightTuner.score(b, RankingEngine.Weights.DEFAULT), b, List.of(), 0);
    }

    @SuppressWarnings("unchecked")
    @Test
    @DisplayName("預覽：列出新舊名次與分數，第一名換人時標出來")
    void previewComparesOldAndNewRanks() {
        var ctx = new RankingService.RoleCtx(3, 1, 9, "E 化小組", "COMPETITION", "設計", 1, 0, 0, null);
        when(ranking.loadRole(3)).thenReturn(ctx);
        var a = new RankingService.UserRow(1, "甲", "資電學院", "資訊工程學系", "BACHELOR", 3, 8, LocalDate.MIN, LocalDate.MAX, true, 0);
        when(ranking.rank(eq(ctx), any())).thenReturn(new RankingService.Ranked(ctx, List.of(result(1, 0.9, 0), result(2, 0.6, 1)), List.of(), Map.of(1, a), Map.of(), RankingEngine.Weights.DEFAULT));

        var out = tuner.preview(new WeightTuner.PreviewIn(CROSS_FIRST, 3));
        var role = ((List<Map<String, Object>>) out.get("roles")).get(0);
        assertEquals(2, role.get("candidates")); assertEquals("E 化小組", role.get("title"));
        assertEquals(true, role.get("top1Changed")); assertEquals(2, role.get("top3Overlap")); assertEquals(2, role.get("changedTop10"));
        var people = (List<Map<String, Object>>) role.get("people");
        assertEquals(List.of(2, 1), people.stream().map(p -> p.get("userId")).toList(), "照新名次排");
        assertEquals(2, people.get(0).get("oldRank")); assertEquals(1, people.get(0).get("newRank"));
        assertEquals(1, people.get(1).get("oldRank")); assertEquals(2, people.get(1).get("newRank"));
        assertEquals("甲", people.get(1).get("name")); assertEquals("資訊工程學系", people.get(1).get("department"));
        assertEquals("", people.get(0).get("name"), "名單裡查不到的人留白，不會整頁失敗");
        assertEquals(76.0, people.get(1).get("oldScore"), "甲：40×0.9 + 20×1 + 20×0.5 + 10×1 + 10×0");
        assertEquals(List.of("技能符合度低於 30%：推薦可能不再以能力為主"), ((List<String>) out.get("warnings")));
        assertEquals(Map.of("S", 10, "T", 10, "R", 10, "P", 10, "C", 60), out.get("next"));
        verify(ranking, times(1)).rank(any(), any());
    }

    @Test
    @DisplayName("預覽：沒指定職缺時，用最近三個招募中的職缺")
    void previewFallsBackToRecruitingRoles() {
        when(db.list(contains("c.status = 'OPEN'"), eq("n"), eq(3))).thenReturn(List.of());
        assertEquals(List.of(), tuner.preview(new WeightTuner.PreviewIn(DEFAULTS, null)).get("roles"));
        verify(db).list(contains("c.status = 'OPEN'"), eq("n"), eq(3));
        assertThrows(ApiException.class, () -> tuner.preview(null));
    }

    // ---------- 畫面資料與快照 ----------
    @SuppressWarnings("unchecked")
    @Test
    @DisplayName("畫面資料：五組預設組合加起來都是 100；跨系減半把少掉的加給技能")
    void statePresetsAlwaysAddUpTo100() {
        when(ranking.weights()).thenReturn(new RankingEngine.Weights(0.36, 0.2, 0.2, 0.09, 0.15));
        var s = tuner.state();
        var presets = (List<Map<String, Object>>) s.get("presets");
        assertEquals(List.of("CURRENT", "EQUAL", "SKILL_FIRST", "HALF_CROSS", "DEFAULT"), presets.stream().map(p -> p.get("key")).toList());
        for (var p : presets) assertEquals(100, ((Map<String, Integer>) p.get("weights")).values().stream().mapToInt(Integer::intValue).sum(), p.get("key").toString());
        assertEquals(Map.of("S", 44, "T", 20, "R", 20, "P", 9, "C", 7), presets.get(3).get("weights"));
        var ws = (List<Map<String, Object>>) s.get("weights");
        assertEquals("技能符合度", ws.get(0).get("label")); assertEquals("T", ws.get(1).get("label"), "沒有名稱時用代號"); assertEquals(36, ws.get(0).get("percent"));
        verify(db).list(contains("c.status = 'OPEN'"), eq("n"), eq(30));
    }

    @Test
    @DisplayName("快照明細：帶出名單")
    void snapshotCarriesItems() {
        when(db.required(contains("recommendation_snapshots"), anyString(), eq("id"), eq(5))).thenReturn(Map.of("id", 5));
        when(db.list(contains("recommendation_snapshot_items"), eq("id"), eq(5))).thenReturn(List.of(Map.of("rank", 1)));
        assertEquals(Map.of("id", 5, "items", List.of(Map.of("rank", 1))), tuner.snapshot(5));
    }
}
