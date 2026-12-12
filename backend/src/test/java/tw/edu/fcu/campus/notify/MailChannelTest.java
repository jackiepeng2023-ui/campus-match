package tw.edu.fcu.campus.notify;

import org.junit.jupiter.api.Test;
import tw.edu.fcu.campus.common.Db;

import java.time.Duration;
import java.util.HashMap;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/** Email 通知（D93）：信的內容、連結、新訊息提醒信的間隔、哪些信箱不寄、沒有設定寄信主機時什麼都不做 */
class MailChannelTest {
    private static final String BASE = "https://fomo.example.edu";

    private static MailChannel off(int gapMinutes) { return new MailChannel(null, "", 587, "", "", "", true, false, gapMinutes, BASE); }

    @Test
    void notificationMailCarriesTheSameTextAsTheInAppNoticeAndALinkBackToTheSite() {
        MailChannel.Mail m = MailChannel.compose("林小安", "收到組隊邀請", "「創業一號」邀請你加入。可以先聊聊，再決定要不要接受", "/messages?e=12", BASE + "/");
        assertEquals("[Fomo鬆] 收到組隊邀請", m.subject());
        assertTrue(m.text().startsWith("林小安 你好：\n\n收到組隊邀請\n「創業一號」邀請你加入。"));
        assertTrue(m.text().contains("到 Fomo鬆 查看：https://fomo.example.edu/#/messages?e=12\n"));      // 網頁用 hash 路由；網址結尾多的斜線不會變成兩條
        assertTrue(m.text().contains("「隊伍動態」與「新訊息」的通知可以在「個人管理中心 › 帳號設定」關掉"));
        assertTrue(m.text().contains("請不要直接回覆"));
    }

    @Test
    void withoutASiteAddressTheMailSaysWhereToLookInsteadOfGivingALink() {
        MailChannel.Mail m = MailChannel.compose("林小安", "成隊了", "「創業一號」人到齊了。", "/cases/3", "");
        assertFalse(m.text().contains("http"));
        assertTrue(m.text().contains("請登入 Fomo鬆，到右上角的通知中心查看。"));
        assertNull(MailChannel.url(" ", "/cases/3"));
        assertNull(MailChannel.url(BASE, null));
    }

    @Test
    void subjectStaysOnOneLineAndAnEmptyBodyLeavesNoBlankLine() {
        MailChannel.Mail m = MailChannel.compose("林小安", "成隊了\r\nBcc: someone@else.tw", null, "/cases/3", BASE);
        assertEquals("[Fomo鬆] 成隊了 Bcc: someone@else.tw", m.subject());
        assertFalse(m.subject().contains("\n") || m.subject().contains("\r"));
        assertTrue(MailChannel.compose("林小安", "成隊了", " ", "/cases/3", BASE).text().startsWith("林小安 你好：\n\n成隊了\n\n到 Fomo鬆 查看："));
    }

    @Test
    void newMessageMailNeverCarriesTheMessageAndSaysHowOftenItIsSent() {
        MailChannel.Mail m = MailChannel.composeMessage("林小安", 41, BASE, 30);
        assertEquals("[Fomo鬆] 你有新訊息", m.subject());
        assertTrue(m.text().contains("你在 Fomo鬆 有新訊息。信裡不放訊息內容。"));
        assertTrue(m.text().contains("到 Fomo鬆 查看：https://fomo.example.edu/#/messages/41\n"));
        assertTrue(m.text().contains("同一個對話 30 分鐘內只會寄一封提醒。"));
        assertFalse(MailChannel.composeMessage("林小安", 41, BASE, 0).text().contains("只會寄一封"));
        assertTrue(MailChannel.composeMessage("林小安", 41, "", 30).text().contains("請登入 Fomo鬆，到「訊息」查看。"));
    }

    @Test
    void oneReminderPerPersonPerConversationWithinTheGap() {
        MailChannel c = off(30);
        long t0 = 1_000_000L, gap = Duration.ofMinutes(30).toMillis();
        assertTrue(c.allow(7, 41, t0));
        assertFalse(c.allow(7, 41, t0 + 1));
        assertFalse(c.allow(7, 41, t0 + gap - 1));
        assertTrue(c.allow(7, 42, t0 + 1));                       // 另一個對話各算各的
        assertTrue(c.allow(8, 41, t0 + 1));                       // 另一個人也是
        assertTrue(c.allow(7, 41, t0 + gap));                     // 間隔到了再寄一封
        assertFalse(c.allow(7, 41, t0 + gap + 5));                // 間隔從最後寄出的那一封起算
        c.reset();
        assertTrue(c.allow(7, 41, t0 + gap + 6));                 // 示範資料重置之後從頭算
        MailChannel every = off(0);
        assertTrue(every.allow(7, 41, t0) && every.allow(7, 41, t0));
    }

    @Test
    void demoAndTestAddressesAreNotRealMailboxes() {
        for (String a : new String[]{"student001@example.edu", "x@EXAMPLE.com", "a@mail.example.org", "x@campus.test", "deleted-9@invalid", "a@localhost", "a@dept.example"})
            assertTrue(MailChannel.placeholder(a), a);
        for (String a : new String[]{"d1234567@o365.fcu.edu.tw", "someone@gmail.com", "a@contest.tw", "a@my-example.com", "a@example.edu.tw", "a@latest"})
            assertFalse(MailChannel.placeholder(a), a);
    }

    /** 只回答「這個人的姓名與信箱」：1 是示範帳號、2 是真的信箱、3 已去識別化（查不到）、4 沒有信箱 */
    static class People extends Db {
        People() { super(null); }
        @Override public Map<String, Object> one(String sql, Object... kv) {
            assertTrue(sql.contains("deidentified_at IS NULL"), "已去識別化的帳號不寄");
            Map<String, Object> row = new HashMap<>();
            switch ((Integer) kv[1]) {
                case 1 -> { row.put("name", "江筱涵"); row.put("email", "student001@example.edu"); }
                case 2 -> { row.put("name", "林小安"); row.put("email", " d1234567@o365.fcu.edu.tw "); }
                case 4 -> { row.put("name", "沒填信箱"); row.put("email", null); }
                default -> { return null; }
            }
            return row;
        }
    }

    @Test
    void demoAccountsAreOnlyMailedWhenTheMailHostIsThisMachine() {
        // 192.0.2.10 是文件用的保留位址，這裡只用來表示「不是本機」；reaches 不會連線
        MailChannel remote = new MailChannel(new People(), "192.0.2.10", 587, "", "", "", true, false, 30, BASE);
        assertTrue(remote.enabled());
        assertFalse(remote.reaches(1), "示範帳號的信箱不是真的：寄信主機不是本機時不寄");
        assertTrue(remote.reaches(2));
        assertFalse(remote.reaches(3), "已去識別化");
        assertFalse(remote.reaches(4), "沒有信箱");
        remote.notification(1, "成隊了", "「創業一號」人到齊了。", "/cases/3");        // 不會排進佇列，也就不會去連寄信主機
        remote.newMessage(3, 41);
        assertEquals(0, remote.status().get("queued"));
        assertEquals(0, remote.status().get("failed"));
        assertEquals(false, remote.status().get("demoAddresses"));
        remote.stop();
        MailChannel local = new MailChannel(new People(), "127.0.0.1", 8025, "", "", "", false, false, 30, BASE);
        assertTrue(local.reaches(1), "寄信主機是本機（收信替身）時，示範帳號也寄");
        assertTrue(local.reaches(2));
        assertFalse(local.reaches(3));
        assertEquals(true, local.status().get("demoAddresses"));
        local.stop();
        assertFalse(off(30).reaches(2), "沒有設定寄信主機");
    }

    @Test
    void senderFallsBackFromTheConfiguredAddressToTheLoginToNoReply() throws Exception {
        var a = MailChannel.sender("Fomo鬆 通知 <no-reply@fcu.edu.tw>", "robot@fcu.edu.tw", "smtp.fcu.edu.tw");
        assertEquals("no-reply@fcu.edu.tw", a.getAddress());
        assertEquals("Fomo鬆 通知", a.getPersonal());
        var b = MailChannel.sender("no-reply@fcu.edu.tw", null, "smtp.fcu.edu.tw");
        assertEquals("no-reply@fcu.edu.tw", b.getAddress());
        assertEquals("Fomo鬆", b.getPersonal());                   // 只給信箱時補上顯示名稱
        assertEquals("robot@fcu.edu.tw", MailChannel.sender(" ", "robot@fcu.edu.tw", "smtp.fcu.edu.tw").getAddress());
        assertEquals("no-reply@smtp.fcu.edu.tw", MailChannel.sender(null, "robot", "smtp.fcu.edu.tw").getAddress());   // 登入帳號不是信箱
        assertEquals("no-reply@localhost", MailChannel.sender("", null, "localhost").getAddress());
        assertThrows(IllegalStateException.class, () -> MailChannel.sender("不是信箱", null, "smtp.fcu.edu.tw"));
    }

    @Test
    void withoutAMailHostNothingIsSentAndNothingIsLookedUp() {
        MailChannel c = off(30);                                  // 資料庫給 null：真的去查收件人就會丟例外
        assertFalse(c.enabled());
        c.notification(1, "成隊了", "「創業一號」人到齊了。", "/cases/3");
        c.newMessage(1, 41);
        assertEquals(false, c.status().get("enabled"));
        assertEquals(0, c.status().get("sent"));
        assertEquals(0, c.status().get("queued"));
        assertEquals(30, c.messageGapMinutes());
        assertEquals(0, new MailChannel(null, "", 587, "", "", "", true, false, -5, "").messageGapMinutes());        // 負數當成 0
        c.stop();
    }

    @Test
    void verificationMailHasTheLinkHowLongItLastsAndNothingElse() {
        MailChannel.Mail m = MailChannel.composeVerification("林小安", "https://fomo.example.edu/#/verify?token=abc", 24, null);
        assertEquals("[Fomo鬆] 請驗證你的信箱", m.subject());
        assertTrue(m.text().startsWith("林小安 你好：\n\n請點下面的連結完成信箱驗證（24 小時內有效）：\nhttps://fomo.example.edu/#/verify?token=abc\n"));
        assertTrue(m.text().contains("如果你沒有註冊 Fomo鬆，請忽略這封信"));
        assertFalse(m.text().contains("帳號設定」關掉"), "驗證信不受通知開關影響，不放關掉通知的說明");
        assertFalse(off(0).canVerify(), "沒有寄信主機：不要求驗證信箱");
        assertFalse(off(0).verification(1, "abc", 24));
        assertFalse(new MailChannel(null, "localhost", 25, "", "", "", false, false, 0, "").canVerify(), "沒有網址：信裡放不了連結，也不要求");
    }
}
