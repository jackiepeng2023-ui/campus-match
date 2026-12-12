package tw.edu.fcu.campus.safety;

import org.junit.jupiter.api.Test;
import tw.edu.fcu.campus.common.ApiException;

import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

import static org.junit.jupiter.api.Assertions.*;

/** 信箱驗證代碼（FR-01）、帳號狀態的暫存與停權的錯誤（FR-24）、封鎖的 SQL 片段（FR-19） */
class SafetyRulesTest {
    @Test
    void verificationTokensAreLongRandomAndOnlyTheirHashIsStored() {
        Set<String> seen = new HashSet<>();
        for (int i = 0; i < 200; i++) {
            String t = EmailVerification.newToken();
            assertTrue(t.matches("[A-Za-z0-9_-]{43}"), "32 個位元組、網址安全的 Base64、沒有補位：" + t);
            assertTrue(seen.add(t), "不重複");
        }
        String h = EmailVerification.hash("abc");
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", h, "SHA-256（十六進位）");
        assertEquals(64, h.length());
        assertNotEquals(EmailVerification.hash("abd"), h);
    }

    @Test
    void accountStatusIsCachedForAMinuteAndCanBeForgottenAtOnce() {
        AtomicInteger loads = new AtomicInteger();
        AtomicLong now = new AtomicLong(1_000_000);
        AccountStatus.State[] db = {AccountStatus.State.ACTIVE};
        var status = new AccountStatus(uid -> { loads.incrementAndGet(); return db[0]; }, now::get);
        assertFalse(status.of(5).suspended());
        db[0] = new AccountStatus.State(false, true, "洗版");
        now.addAndGet(59_000);
        assertFalse(status.of(5).suspended(), "60 秒內用暫存的");
        assertEquals(1, loads.get());
        now.addAndGet(1_000);
        assertTrue(status.of(5).suspended(), "滿 60 秒重新讀");
        db[0] = AccountStatus.State.ACTIVE;
        status.forget(5);
        assertFalse(status.of(5).suspended(), "解除停權時清掉，立刻生效");
        assertEquals(3, loads.get());
        status.clear();
        status.of(5);
        assertEquals(4, loads.get(), "示範資料重置：全部清掉");
    }

    @Test
    void suspendedAccountsGetACodeTheReasonAndWhereToAsk() {
        ApiException e = AccountGuard.suspended("多次傳送騷擾訊息", "ops@example.org");
        assertEquals(403, e.status);
        assertEquals("ACCOUNT_SUSPENDED", e.code);
        assertEquals("這個帳號已經停權，暫時不能使用", e.getMessage());
        assertEquals(List.of("原因：多次傳送騷擾訊息", "如有疑問，請寫信到 ops@example.org"), e.reasons);
        assertEquals(List.of("如有疑問，請寫信到 ops@example.org"), AccountGuard.suspended(" ", "ops@example.org").reasons, "沒寫原因就不放那一行");
    }

    @Test
    void blockSqlCoversBothDirections() {
        String sql = Blocks.sql("c.owner_id", ":uid");
        assertTrue(sql.contains("ub.blocker_id = c.owner_id AND ub.blocked_id = :uid"));
        assertTrue(sql.contains("ub.blocker_id = :uid AND ub.blocked_id = c.owner_id"));
    }

    @Test
    void reportReasonsAreAFixedList() {
        assertEquals(List.of("HARASSMENT", "SPAM", "INAPPROPRIATE", "OTHER"), List.copyOf(SafetyService.REASONS.keySet()));
        assertEquals("{\"reason\":\"a \\\"b\\\" \\\\ c \"}", SafetyService.json("reason", "a \"b\" \\ c\n"), "停權原因寫進操作紀錄時跳脫引號與換行");
    }
}
