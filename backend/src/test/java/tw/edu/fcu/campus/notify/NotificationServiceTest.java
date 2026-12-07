package tw.edu.fcu.campus.notify;

import org.junit.jupiter.api.Test;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.config.DemoClock;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/** 通知開關（D93）：「隊伍動態」關掉就完全不產生那兩種通知；「新訊息」關掉就不提醒；其他通知不看開關。Email 與推播送的是同一批。 */
class NotificationServiceTest {
    /** 只回答這個測試用到的三種查詢，並記下寫入了什麼 */
    static class FakeDb extends Db {
        boolean notifyTeam = true, notifyMessage = true;
        final List<String> asked = new ArrayList<>(), written = new ArrayList<>();
        FakeDb() { super(null); }
        @Override @SuppressWarnings("unchecked")
        public <T> T scalar(Class<T> type, String sql, Object... kv) {
            asked.add(sql);
            if (sql.startsWith("SELECT notify_team ")) return (T) Boolean.valueOf(notifyTeam);
            if (sql.startsWith("SELECT notify_message ")) return (T) Boolean.valueOf(notifyMessage);
            throw new AssertionError("沒有預期的查詢：" + sql);
        }
        @Override public int exec(String sql, Object... kv) { written.add(sql.substring(0, sql.indexOf('(')).strip() + " " + kv[3]); return 1; }
        @Override public List<Map<String, Object>> list(String sql, Object... kv) { return List.of(Map.of("token", "device-a"), Map.of("token", "device-b")); }
    }

    static class FakeApns extends ApnsSender {
        final List<String> sent = new ArrayList<>();
        FakeApns() { super("key.p8", "KEYID", "TEAMID", "tw.edu.fcu.campus", true); }
        @Override public void send(String deviceToken, String title, String body, String link) { sent.add(deviceToken + "|" + title + "|" + body + "|" + link); }
    }

    static class FakeMail extends MailChannel {
        final List<String> sent = new ArrayList<>();
        FakeMail() { super(null, "", 587, "", "", "", true, false, 30, ""); }
        @Override public void notification(int userId, String title, String body, String link) { sent.add("notice|" + userId + "|" + title + "|" + body + "|" + link); }
        @Override public void newMessage(int userId, int conversationId) { sent.add("message|" + userId + "|" + conversationId); }
    }

    private final FakeDb db = new FakeDb();
    private final FakeApns apns = new FakeApns();
    private final FakeMail mail = new FakeMail();
    private final List<Object> events = new ArrayList<>();
    private final NotificationService notify = new NotificationService(db, new DemoClock("demo", "2026-12-08"), apns, mail, events::add);

    @Test
    void teamActivityIsNotCreatedAtAllWhenThePersonTurnedItOff() {
        db.notifyTeam = false;
        notify.notify(5, "MEMBER_JOINED", "有新隊友加入", "王小明 加入了「創業一號」", "/cases/3");
        notify.notify(5, "MEMBER_LEFT", "有隊友退出", "王小明 退出了「創業一號」", "/cases/3");
        assertTrue(db.written.isEmpty(), "不寫站內通知");
        assertTrue(events.isEmpty(), "沒有事件，也就不會寄信、推播、更新小鈴鐺");
        db.notifyTeam = true;
        notify.notify(5, "MEMBER_JOINED", "有新隊友加入", "王小明 加入了「創業一號」", "/cases/3");
        assertEquals(List.of("INSERT INTO notifications MEMBER_JOINED"), db.written);
        assertEquals(List.of(new NotificationService.Notified(5, "MEMBER_JOINED", "有新隊友加入", "王小明 加入了「創業一號」", "/cases/3")), events);
    }

    @Test
    void everyOtherNoticeIgnoresBothSwitches() {
        db.notifyTeam = false; db.notifyMessage = false;
        for (String type : List.of("APPLY", "INVITE", "REMINDER", "ACCEPTED", "DECLINED", "WITHDRAWN", "EXPIRED", "FULL", "FORMED", "REGISTERED", "REG_REMINDER",
                "CASE_CANCELLED", "CASE_EXPIRED", "MEMBER_REMOVED", "REVIEW", "CLOSE_VOTE", "CLOSE_REJECTED", "GRADUATION", "SKILL_MAP"))
            notify.notify(5, type, "標題", null, "/x");
        assertEquals(19, db.written.size());
        assertEquals(19, events.size());
        assertTrue(db.asked.isEmpty(), "固定會通知的種類不去查開關");
        assertEquals("", ((NotificationService.Notified) events.get(0)).body());      // 沒有內文時存空字串
    }

    @Test
    void afterCommitANoticeGoesToPushAndMailExceptBulkDataNotices() {
        notify.deliver(new NotificationService.Notified(5, "INVITE", "收到組隊邀請", "「創業一號」邀請你加入", "/messages?e=12"));
        assertEquals(List.of("device-a|收到組隊邀請|「創業一號」邀請你加入|/messages?e=12", "device-b|收到組隊邀請|「創業一號」邀請你加入|/messages?e=12"), apns.sent);
        assertEquals(List.of("notice|5|收到組隊邀請|「創業一號」邀請你加入|/messages?e=12"), mail.sent);
        notify.deliver(new NotificationService.Notified(5, "SKILL_MAP", "課程已對照到技能", "「資料庫系統」依課綱對照", "/profile"));
        assertEquals(4, apns.sent.size());
        assertEquals(1, mail.sent.size(), "課程對照一次可能很多則，不寄信");
    }

    @Test
    void newMessageReminderFollowsItsOwnSwitchAndNeverCarriesTheText() {
        db.notifyMessage = false;
        notify.messageAlert(5, 41);
        assertTrue(apns.sent.isEmpty() && mail.sent.isEmpty());
        db.notifyMessage = true; db.notifyTeam = false;                                 // 「隊伍動態」關著不影響新訊息的提醒
        notify.messageAlert(5, 41);
        assertEquals(List.of("device-a|Fomo鬆|你有新訊息|/messages/41", "device-b|Fomo鬆|你有新訊息|/messages/41"), apns.sent);
        assertEquals(List.of("message|5|41"), mail.sent);
        assertTrue(db.written.isEmpty(), "新訊息不寫站內通知：未讀數已經在對話列表上");
    }
}
