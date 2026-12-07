package tw.edu.fcu.campus.config;

import org.junit.jupiter.api.Test;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;

import static org.junit.jupiter.api.Assertions.*;

/** 示範模式的系統日期從示範基準日起算；正式模式一律用真實時間；種子腳本的「現在」跟著系統時鐘 */
class DemoClockTest {
    private static final ZoneId TPE = ZoneId.of("Asia/Taipei");

    @Test
    void demoModePinsTheDateAndKeepsTheRealTimeOfDay() {
        DemoClock c = new DemoClock("demo", "2026-12-08");
        assertEquals(LocalDate.of(2026, 12, 8), c.pinnedDate());
        assertEquals(LocalDate.of(2026, 12, 8), LocalDate.now(c));
        long days = ChronoUnit.DAYS.between(LocalDate.now(TPE), LocalDate.of(2026, 12, 8));
        assertEquals(Duration.ofDays(days), c.skew());                                   // 只差整數天：時分秒照真實時間走
        assertTrue(Math.abs(Duration.between(Instant.now().plus(Duration.ofDays(days)), c.instant()).toMillis()) < 2000);
    }

    @Test
    void fastForwardStacksOnTopOfThePinAndResetReturnsToIt() {
        DemoClock c = new DemoClock("demo", "2026-12-08");
        assertEquals(Duration.ZERO, c.offset());                                         // 快轉量不含基準日的位移
        c.advance(Duration.ofHours(48));
        assertEquals(LocalDate.of(2026, 12, 10), LocalDate.now(c));
        assertEquals(48, c.offset().toHours());
        c.reset();
        assertEquals(LocalDate.of(2026, 12, 8), LocalDate.now(c));
        assertEquals(Duration.ZERO, c.offset());
    }

    /** 可以手動往前撥的假時鐘：模擬伺服器連續開著好幾天 */
    private static final class Wall extends Clock {
        Instant now;
        Wall(String iso) { now = Instant.parse(iso); }
        @Override public ZoneId getZone() { return TPE; }
        @Override public Clock withZone(ZoneId z) { return this; }
        @Override public Instant instant() { return now; }
    }

    @Test
    void timeKeepsRunningWhileTheServerStaysUpAndResetReturnsToThePin() {
        Wall wall = new Wall("2026-12-20T15:00:00Z");                                    // 真實時間：台北 12/20 23:00
        DemoClock c = new DemoClock("demo", "2026-12-08", wall);
        assertEquals("2026-12-08T23:00", c.instant().atZone(TPE).toLocalDateTime().toString());       // 啟動：日期對齊基準日，時分秒照真實時間
        wall.now = wall.now.plus(Duration.ofHours(50));                                  // 伺服器開著過了兩個午夜
        assertEquals("2026-12-11T01:00", c.instant().atZone(TPE).toLocalDateTime().toString());       // 時間照常往前走，不會在午夜跳回去
        c.advance(Duration.ofHours(24));
        assertEquals(LocalDate.of(2026, 12, 12), LocalDate.now(c));
        c.reset();                                                                       // 重置示範資料：快轉歸零，日期回到基準日
        assertEquals("2026-12-08T01:00", c.instant().atZone(TPE).toLocalDateTime().toString());
        assertEquals(Duration.ZERO, c.offset());
    }

    @Test
    void realDateWhenAskedOrOutsideDemoMode() {
        for (DemoClock c : new DemoClock[]{new DemoClock("demo", "real"), new DemoClock("demo", ""), new DemoClock("demo", null),
                new DemoClock("reference", "2026-12-08"), new DemoClock()}) {            // 正式模式不看這個設定
            assertNull(c.pinnedDate());
            assertEquals(Duration.ZERO, c.skew());
            assertEquals(LocalDate.now(TPE), LocalDate.now(c));
        }
    }

    @Test
    void rejectsAMalformedDate() {
        var e = assertThrows(IllegalStateException.class, () -> new DemoClock("demo", "12/08"));
        assertTrue(e.getMessage().contains("APP_DEMO_TODAY"));
    }

    @Test
    void seedScriptsUseTheClockInsteadOfTheDatabaseTime() {
        DemoClock c = new DemoClock("demo", "2026-12-08");
        DbInit init = new DbInit(null, null, null, null, c, false, "demo", "", "", "", "", true, "", false);
        String sql = init.atClock("SELECT now() - make_interval(days => 3), NOW(), current_date - 2, CURRENT_DATE, snow(), nowhere, current_dates");
        assertFalse(sql.matches("(?is).*\\bnow\\(\\).*"), sql);
        assertFalse(sql.matches("(?is).*\\bcurrent_date\\b.*"), sql);
        assertEquals(2, sql.split("DATE '2026-12-08'", -1).length - 1, sql);             // 兩個 current_date
        assertEquals(2, sql.split("TIMESTAMPTZ '2026-12-08T", -1).length - 1, sql);     // 兩個 now()
        assertTrue(sql.contains("snow()") && sql.contains("nowhere") && sql.contains("current_dates"), sql);   // 只換整個字
    }
}
