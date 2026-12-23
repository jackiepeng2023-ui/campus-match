package tw.edu.fcu.campus.notify;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.common.Messages;

import java.util.HashMap;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.*;

/** 寄信的設定（D93、D112）：各種寫法會變成什麼、設定錯了在啟動時就擋下來；以及收件人的規則 */
class MailChannelConfigTest {
    private static final String ACS = "endpoint=https://mail.example.communication.azure.com/;accesskey=" + java.util.Base64.getEncoder().encodeToString(new byte[32]);
    private final Db db = mock(Db.class);

    private MailChannel smtp(String host, String user, String from, boolean starttls, boolean ssl, String base) { return new MailChannel(db, host, 2525, user, "", from, starttls, ssl, 30, base); }
    private void user(String email, String locale) {
        Map<String, Object> m = new HashMap<>(); m.put("name", "林小安"); m.put("email", email); m.put("locale", locale);
        when(db.one(anyString(), any(Object[].class))).thenReturn(m);
    }

    @Test
    void azureIsUsedWhenBothAreSetAndNeedsASender() {
        MailChannel a = new MailChannel(db, "smtp.example.org", 587, null, null, "no-reply@example.org", true, false, -5, null, ACS);
        assertEquals("azure", a.status().get("transport")); assertEquals(0, a.messageGapMinutes()); assertEquals(false, a.status().get("linksInMail")); assertFalse(a.canVerify());
        for (String from : new String[]{null, " "})
            assertTrue(assertThrows(IllegalStateException.class, () -> new MailChannel(db, null, 587, null, null, from, true, false, 30, "https://a.example", ACS)).getMessage().contains("APP_MAIL_FROM"));
    }

    @Test
    void withoutAHostNothingIsSentAndNobodyIsReached() {
        for (String host : new String[]{null, "", " "}) {
            MailChannel off = new MailChannel(db, host, 587, null, null, null, true, false, 30, "https://a.example/", null);
            assertFalse(off.enabled()); assertNull(off.status().get("transport")); assertFalse(off.canVerify()); assertFalse(off.reaches(1)); assertFalse(off.verification(1, "t", 24));
            off.notification(1, "甲", "乙", "/"); off.newMessage(1, 2);
        }
        verifyNoInteractions(db);
    }

    @Test
    void smtpCombinationsAreAccepted() {
        for (boolean tls : new boolean[]{true, false}) for (boolean ssl : new boolean[]{true, false}) for (String u : new String[]{null, " ", "robot@example.org"}) {
            MailChannel m = smtp(" 127.0.0.1 ", u, "", tls, ssl, " https://a.example// ");
            assertEquals("smtp", m.status().get("transport")); assertEquals(true, m.status().get("demoAddresses")); assertTrue(m.canVerify()); assertFalse(smtp("192.0.2.1", u, null, tls, ssl, "").canVerify());
        }
        assertEquals(false, smtp("192.0.2.1", "u", null, false, false, null).status().get("demoAddresses"));
    }

    @ParameterizedTest(name = "寄件人 {0}、帳號 {1} → {2}")
    @CsvSource(nullValues = "null", value = {"a@x.example,null,Fomo鬆 <a@x.example>", "社團 <a@x.example>,b@y.example,社團 <a@x.example>", "null,b@y.example,Fomo鬆 <b@y.example>", "' ',robot,Fomo鬆 <no-reply@mail.example>", "null,null,Fomo鬆 <no-reply@mail.example>"})
    void senderComesFromTheFirstSettingThatIsFilledIn(String from, String user, String expected) {
        assertEquals(expected, MailChannel.sender(from, user, "mail.example").toUnicodeString().replace("\"", ""));
    }

    @ParameterizedTest
    @ValueSource(strings = {"沒有信箱", "a@", "@x.example", "a b@x.example", "<>", "a@x..example"})
    void aWrongSenderStopsTheStart(String from) { assertThrows(IllegalStateException.class, () -> MailChannel.sender(from, null, "mail.example")); }

    @Test
    void whoGetsMail() {
        MailChannel real = smtp("192.0.2.1", null, null, true, false, "https://a.example"), local = smtp("127.0.0.1", null, null, false, false, "https://a.example");
        user("someone@mail.fcu.edu.tw", null); assertTrue(real.reaches(1));
        user("student001@example.edu", null); assertFalse(real.reaches(1)); assertTrue(local.reaches(1));               // 示範帳號：只寄到本機的收信工具
        user(" ", null); assertFalse(local.reaches(1)); user(null, null); assertFalse(local.reaches(1));
        when(db.one(anyString(), any(Object[].class))).thenReturn(null); assertFalse(local.reaches(1)); assertFalse(local.verification(1, "t", 24));      // 帳號已刪除
        when(db.one(anyString(), any(Object[].class))).thenThrow(new IllegalStateException("測試：資料庫斷線"));
        assertFalse(real.reaches(1)); assertFalse(real.verification(1, "t", 24)); real.notification(1, "甲", null, "/"); real.newMessage(1, 2);
        assertEquals(3, real.status().get("failed"));                                                                    // 驗證信、通知、提醒各一次；都不往外丟
    }

    @Test
    void reminderGapIsPerPersonAndConversation() {
        MailChannel m = smtp("127.0.0.1", null, null, false, false, ""); long t = 1_000_000_000L, gap = 30 * 60_000L;
        assertTrue(m.allow(1, 1, t)); assertFalse(m.allow(1, 1, t + gap - 1)); assertTrue(m.allow(1, 2, t)); assertTrue(m.allow(2, 1, t)); assertTrue(m.allow(1, 1, t + gap));
        m.reset(); assertTrue(m.allow(1, 1, t + gap + 1));
        for (int i = 0; i < 5001; i++) assertTrue(m.allow(i, 99, t + 2 * gap + i % 2));                                    // 紀錄很多時清掉過期的，還在間隔內的要留著
        assertFalse(m.allow(5000, 99, t + 2 * gap + 1));
    }

    @Test
    void englishMails() {
        Messages en = new Messages();
        MailChannel.Mail link = MailChannel.compose("Ann", "成隊了\n第二行", null, "/cases/3", "https://a.example", en), noLink = MailChannel.compose("Ann", "成隊了", " ", "/cases/3", "", en);
        assertFalse(link.subject().contains("\n")); assertTrue(link.text().startsWith("Hi Ann,")); assertTrue(link.text().contains("https://a.example/#/cases/3")); assertFalse(noLink.text().contains("http"));
        assertTrue(MailChannel.composeMessage("Ann", 5, "https://a.example", 30, en).text().contains("30")); assertFalse(MailChannel.composeMessage("Ann", 5, "", 0, en).text().contains("http"));
        assertTrue(MailChannel.composeVerification("Ann", "https://a.example/#/verify?token=x", 24, en).text().contains("24")); assertTrue(MailChannel.composeVerification("安", "https://a.example/#/v", 24, null).text().contains("24 小時內有效"));
        assertFalse(MailChannel.composeMessage("安", 5, "", 0).text().contains("分鐘內"));
    }

    @Test
    void connectionStringsAreCheckedAtStart() {
        for (String s : new String[]{"x", "endpoint=https://a.example", "endpoint=;accesskey=AAAA", "accesskey=AAAA", "endpoint=http://a.example/;accesskey=AAAA", "endpoint=ftp://a.example/;accesskey=AAAA", "endpoint=a.example;accesskey=AAAA", "endpoint=https://a.example/;accesskey="})
            assertThrows(IllegalStateException.class, () -> AcsEmail.parse(s), s);
        assertTrue(AcsEmail.parse("endpoint=http://localhost:9/;accesskey=AAAA").local());
    }
}
