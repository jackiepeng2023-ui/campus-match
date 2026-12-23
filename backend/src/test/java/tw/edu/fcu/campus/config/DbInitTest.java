package tw.edu.fcu.campus.config;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.security.crypto.password.PasswordEncoder;
import tw.edu.fcu.campus.common.Db;

import java.time.Instant;
import java.time.ZoneId;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.contains;
import static org.mockito.Mockito.*;

/** 正式模式的啟動檢查：設定錯了就不啟動，避免清掉有學生資料的資料庫（決策表：每一種設定組合一列） */
class DbInitTest {
    private static final String SECRET = "x".repeat(40);
    private final Db db = mock(Db.class);
    private final DemoClock clock = mock(DemoClock.class);

    private DbInit init(String mode, boolean reset, boolean demoClock, String secret, boolean allow) {
        return new DbInit(db, null, mock(PasswordEncoder.class), null, clock, reset, mode, "", "", "", "", demoClock, secret, allow);
    }
    private void database(boolean tables, int students) {
        when(db.count(contains("information_schema"))).thenReturn(tables ? 1 : 0); when(db.count(contains("role = 'STUDENT'"))).thenReturn(students);
    }
    @BeforeEach void base() { database(true, 3); }

    @ParameterizedTest(name = "重建 {0}、有資料表 {1}、學生 {2} 位、允許清除 {3} → 啟動 {4}")
    @CsvSource({"false,true,3,false,true", "true,false,0,false,true", "true,true,0,false,true", "true,true,1,false,false", "true,true,1,true,true"})
    void rebuildingADatabaseWithStudentsNeedsAnExplicitYes(boolean reset, boolean tables, int students, boolean allow, boolean starts) {
        database(tables, students); DbInit d = init("reference", reset, false, SECRET, allow);
        if (starts) assertDoesNotThrow(d::guard); else assertTrue(assertThrows(IllegalStateException.class, d::guard).getMessage().contains("拒絕重建"));
    }

    @Test
    void demoSettingsAreRefusedInReferenceMode() {
        assertTrue(assertThrows(IllegalStateException.class, () -> init("reference", false, false, DbInit.DEMO_JWT_SECRET, false).guard()).getMessage().contains("APP_JWT_SECRET"));
        assertTrue(assertThrows(IllegalStateException.class, () -> init("reference", false, true, SECRET, false).guard()).getMessage().contains("APP_DEMO_CLOCK"));
        assertDoesNotThrow(() -> init("DEMO", true, true, DbInit.DEMO_JWT_SECRET, false).guard());      // 示範模式不檢查
        assertTrue(init("Demo", true, true, "", false).isDemo()); assertTrue(init("reference", true, true, "", false).isReference());
    }

    @Test
    void refusingToStartTouchesNothing() {
        DbInit d = init("reference", true, false, SECRET, false);
        assertThrows(IllegalStateException.class, d::afterPropertiesSet);
        assertFalse(d.ready); verify(db, never()).exec(anyString(), any(Object[].class)); verify(clock, never()).reset();
    }

    @Test
    void seedScriptsUseTheSystemClock() {
        when(clock.instant()).thenReturn(Instant.parse("2026-12-01T16:30:00.9Z")); when(clock.getZone()).thenReturn(ZoneId.of("Asia/Taipei"));
        assertEquals("VALUES (TIMESTAMPTZ '2026-12-02T00:30+08:00', DATE '2026-12-02' + 3, snow(), current_dates)", init("demo", false, true, "", false).atClock("VALUES (NOW(), current_DATE + 3, snow(), current_dates)"));
    }
}
