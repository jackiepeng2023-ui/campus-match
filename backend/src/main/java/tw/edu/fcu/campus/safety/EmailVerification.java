package tw.edu.fcu.campus.safety;

import org.springframework.context.ApplicationEventPublisher;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.notify.MailChannel;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.sql.Timestamp;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.function.Supplier;

/**
 * 信箱驗證（FR-01）。
 * <ul>
 * <li>有寄信主機、也設定了網址（APP_MAIL_HOST 與 APP_BASE_URL）時才要求：註冊後寄一封驗證信，連結 24 小時內有效。
 *     沒有寄信設定時（示範環境）新帳號直接視為已驗證——沒有信可收，要求驗證只會讓人卡住。正式上線前要開寄信（上線前清單）。</li>
 * <li>連結裡的代碼是 32 個位元組的亂數；資料庫只存它的 SHA-256，資料庫外流也拿不到能用的連結。</li>
 * <li>沒驗證前不能申請、邀請、傳訊息；其他功能（建立個人檔案、看隊伍牆）照常。</li>
 * <li>時間用真實時間，不跟示範時鐘走：信是真的寄出去的。</li>
 * </ul>
 */
@Service
public class EmailVerification {
    static final int HOURS = 24;
    static final Duration RESEND_GAP = Duration.ofSeconds(60);
    static final int MAX_PER_DAY = 5;

    private final Db db;
    private final MailChannel mail;
    private final ApplicationEventPublisher events;
    private final AccountStatus status;
    private static final SecureRandom RANDOM = new SecureRandom();
    Supplier<Instant> now = Instant::now;

    public EmailVerification(Db db, MailChannel mail, ApplicationEventPublisher events, AccountStatus status) {
        this.db = db; this.mail = mail; this.events = events; this.status = status;
    }

    /** 這個環境要不要求驗證信箱 */
    public boolean required() { return mail.canVerify(); }

    public boolean verified(int uid) {
        return Boolean.TRUE.equals(db.scalar(Boolean.class, "SELECT email_verified_at IS NOT NULL FROM users WHERE id = :u", "u", uid));
    }

    /** 申請、邀請、傳訊息之前 */
    public void require(int uid) {
        if (verified(uid)) return;
        throw new ApiException(403, "EMAIL_NOT_VERIFIED", "請先完成信箱驗證",
                List.of("到信箱點驗證信裡的連結；沒收到的話，可以在「帳號設定」重新寄一封"));
    }

    record Send(int userId, String token) {}

    /** 註冊時呼叫（在註冊的交易裡）：要求驗證就建立代碼，交易提交後寄信；不要求就直接標成已驗證 */
    public void start(int uid) {
        if (!required()) {
            db.exec("UPDATE users SET email_verified_at = :t WHERE id = :u", "t", Timestamp.from(now.get()), "u", uid);
            return;
        }
        events.publishEvent(new Send(uid, issue(uid)));
    }

    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT, fallbackExecution = true)
    public void send(Send s) { mail.verification(s.userId(), s.token(), HOURS); }

    /** 重新寄驗證信：一分鐘一封、一天五封 */
    @Transactional
    public Map<String, Object> resend(int uid) {
        if (verified(uid)) return Map.of("verified", true, "sent", false);
        if (!required()) throw ApiException.conflict("MAIL_OFF", "這個環境沒有設定寄信，無法寄驗證信");
        Instant t = now.get();
        var last = db.one("SELECT max(created_at) last, count(*) FILTER (WHERE created_at > :day) today FROM email_verifications WHERE user_id = :u",
                "u", uid, "day", Timestamp.from(t.minus(Duration.ofDays(1))));
        Timestamp lastAt = last == null ? null : (Timestamp) last.get("last");
        if (lastAt != null && lastAt.toInstant().plus(RESEND_GAP).isAfter(t))
            throw new ApiException(429, "TOO_SOON", "剛剛寄過了，請等一分鐘再試");
        if (last != null && Db.i(last.get("today")) >= MAX_PER_DAY)
            throw new ApiException(429, "TOO_MANY", "今天已經寄了 " + MAX_PER_DAY + " 封驗證信，請明天再試，或確認信箱是否填對");
        events.publishEvent(new Send(uid, issue(uid)));
        return Map.of("verified", false, "sent", true);
    }

    /** 點了信裡的連結。代碼不對、過期、用過，或寄出之後信箱改了，都回同一句話 */
    @Transactional
    public Map<String, Object> verify(String token) {
        if (token == null || !token.matches("[A-Za-z0-9_-]{20,100}")) throw invalid();
        Instant t = now.get();
        var r = db.one("""
                SELECT v.id, v.user_id, v.expires_at, v.used_at, v.email = u.email same_email, u.deidentified_at, u.email_verified_at
                FROM email_verifications v JOIN users u ON u.id = v.user_id WHERE v.token_hash = :h FOR UPDATE OF v""", "h", hash(token));
        if (r == null || r.get("deidentified_at") != null || !Boolean.TRUE.equals(r.get("same_email"))) throw invalid();
        int uid = Db.i(r.get("user_id"));
        if (r.get("used_at") != null || r.get("email_verified_at") != null) {
            if (r.get("email_verified_at") != null) return Map.of("verified", true);       // 同一封信點了兩次：已經驗證過，當作成功
            throw invalid();
        }
        if (((Timestamp) r.get("expires_at")).toInstant().isBefore(t)) throw invalid();
        db.exec("UPDATE email_verifications SET used_at = :t WHERE id = :id", "t", Timestamp.from(t), "id", r.get("id"));
        db.exec("UPDATE users SET email_verified_at = :t WHERE id = :u", "t", Timestamp.from(t), "u", uid);
        status.forget(uid);
        return Map.of("verified", true);
    }

    private static ApiException invalid() {
        return new ApiException(400, "VERIFY_INVALID", "驗證連結無效或已過期", List.of("登入後到「帳號設定」重新寄一封驗證信"));
    }

    private String issue(int uid) {
        String token = newToken();
        Instant t = now.get();
        db.exec("""
                INSERT INTO email_verifications (user_id, token_hash, email, expires_at, created_at)
                SELECT id, :h, email, :exp, :t FROM users WHERE id = :u""",
                "u", uid, "h", hash(token), "exp", Timestamp.from(t.plus(Duration.ofHours(HOURS))), "t", Timestamp.from(t));
        return token;
    }

    static String newToken() {
        byte[] b = new byte[32];
        RANDOM.nextBytes(b);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(b);
    }

    static String hash(String token) {
        try { return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(token.getBytes(StandardCharsets.UTF_8))); }
        catch (Exception e) { throw new IllegalStateException(e); }
    }
}
