package tw.edu.fcu.campus.config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;

/**
 * 全系統唯一時鐘；Demo 時可快轉，讓逾時、提醒、自動結案現場可見（D20、D24、D34）。
 *
 * 示範模式的日期是固定的（APP_DEMO_TODAY，預設是示範資料的基準日）：示範資料裡的比賽截止日、畢業日、可投入期間都是真實或寫死的日期，
 * 放著不管，過幾個月比賽全部截止、示範學生「畢業」，畫面就空了。所以示範模式啟動時把「今天」移到基準日，時分秒照真實時間走。
 * 之後時間照常往前走（伺服器連續開著跨了日，系統日期也會到隔天）；每次重置示範資料或把時鐘歸零，再回到基準日。
 * 正式模式（APP_SEED_MODE=reference）一律用真實時間，不看這個設定。
 */
@Component
public class DemoClock extends Clock {
    private static final Logger log = LoggerFactory.getLogger(DemoClock.class);
    private final ZoneId zone = ZoneId.of("Asia/Taipei");
    private final Clock real;                             // 真實時間；測試時換成可以手動撥的時鐘
    private final LocalDate pinned;                       // 示範基準日；null 表示用真實日期
    private volatile Duration base;                       // 基準日和真實日期差幾天；啟動、重置時重算
    private volatile Duration offset = Duration.ZERO;     // 現場快轉的量（/admin/clock）

    /** 測試用：真實時間 */
    public DemoClock() { this("reference", ""); }

    @Autowired
    public DemoClock(@Value("${app.seed-mode}") String seedMode, @Value("${app.demo-today:}") String demoToday) { this(seedMode, demoToday, Clock.systemUTC()); }

    DemoClock(String seedMode, String demoToday, Clock real) {
        this.real = real;
        this.pinned = parse(seedMode, demoToday);
        this.base = daysToPin();
        if (pinned != null) log.info("示範模式：系統日期從 {} 起算（和真實日期差 {} 天）；要用真實日期請設定 APP_DEMO_TODAY=real", pinned, base.toDays());
    }

    private Duration daysToPin() { return pinned == null ? Duration.ZERO : Duration.ofDays(ChronoUnit.DAYS.between(LocalDate.ofInstant(real.instant(), zone), pinned)); }

    static LocalDate parse(String seedMode, String demoToday) {
        String v = demoToday == null ? "" : demoToday.trim();
        if (!"demo".equalsIgnoreCase(seedMode) || v.isEmpty() || v.equalsIgnoreCase("real")) return null;
        try { return LocalDate.parse(v); }
        catch (Exception e) { throw new IllegalStateException("APP_DEMO_TODAY 的格式要是 YYYY-MM-DD，或填 real 使用真實日期；目前是「" + v + "」"); }
    }

    public void advance(Duration d) { offset = offset.plus(d); }
    /** 回到示範基準日：快轉歸零，並重新對齊基準日（伺服器開著跨了日之後，重置示範資料要回到同一天） */
    public void reset() { offset = Duration.ZERO; base = daysToPin(); }
    /** 現場快轉了多久；不含示範基準日的位移 */
    public Duration offset() { return offset; }
    /** 示範基準日；null 表示系統用的是真實日期 */
    public LocalDate pinnedDate() { return pinned; }
    /** 系統時間和真實時間的差（基準日位移加上快轉） */
    public Duration skew() { return base.plus(offset); }

    @Override public ZoneId getZone() { return zone; }
    @Override public Clock withZone(ZoneId z) { return this; }
    @Override public Instant instant() { return real.instant().plus(base).plus(offset); }
}
