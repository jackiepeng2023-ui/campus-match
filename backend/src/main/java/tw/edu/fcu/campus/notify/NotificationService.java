package tw.edu.fcu.campus.notify;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.stereotype.Service;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.common.Messages;
import tw.edu.fcu.campus.config.DemoClock;

import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * 通知一律先寫入 notifications（網頁讀取）。Email、APNs 推播（iOS）與 WebSocket 推送都等資料庫交易提交後才送：
 * 不會送出還沒提交的資料，也不會在鎖定期間做網路呼叫（《軟體工程架構 3.1》第 6.4 節規則 4）。
 * <p>通知開關（D93）只有兩個，在帳號設定：
 * 「隊伍動態」關掉之後，有人加入、退出隊伍的通知不寫入、不寄信、不推播；
 * 「新訊息」關掉之後，不在線上時不寄提醒信、不推播（訊息頁的未讀數照常）。
 * 申請、邀請、報名截止提醒、成隊、互評等其他通知固定開著。
 */
@Service
public class NotificationService {
    private final Db db;
    private final DemoClock clock;
    private final ApnsSender apns;
    private final MailChannel mail;
    private final ApplicationEventPublisher events;
    /** 英文字典（D114）；欄位注入，測試裡自己建這個類別時是 null，推播就照中文送 */
    @Autowired(required = false) private Messages messages;

    /** 隊伍動態：有人加入、退出。受「隊伍動態」開關控制 */
    public static final Set<String> TEAM_ACTIVITY = Set.of("MEMBER_JOINED", "MEMBER_LEFT");
    /** 不寄 Email 的通知：資料整理類，一次可能連續很多則 */
    public static final Set<String> NO_EMAIL = Set.of("SKILL_MAP");

    public NotificationService(Db db, DemoClock clock, ApnsSender apns, MailChannel mail, ApplicationEventPublisher events) {
        this.db = db; this.clock = clock; this.apns = apns; this.mail = mail; this.events = events;
    }

    /** 已寫入一則站內通知；提交後由 {@link #deliver} 寄信、送 APNs，推送閘道送 WebSocket */
    public record Notified(int userId, String type, String title, String body, String link) {}

    public void notify(int userId, String type, String title, String body, String link) {
        if (TEAM_ACTIVITY.contains(type) && !wants(userId, "notify_team")) return;
        db.exec("INSERT INTO notifications (user_id, type, title, body, link, created_at) VALUES (:u, :t, :ti, :b, :l, :c)",
                "u", userId, "t", type, "ti", title, "b", body == null ? "" : body, "l", link, "c", Db.ts(clock.instant()));
        events.publishEvent(new Notified(userId, type, title, body == null ? "" : body, link));
    }

    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT, fallbackExecution = true)
    public void deliver(Notified n) {
        push(n.userId(), n.title(), n.body(), n.link());
        if (!NO_EMAIL.contains(n.type())) mail.notification(n.userId(), n.title(), n.body(), n.link());
    }

    /**
     * 新訊息的提醒（收訊人不在線上時）：Email 與 APNs，都只寫「你有新訊息」，不帶內文。
     * 不寫站內通知——未讀數已經在對話列表上。本人關掉「新訊息」就都不送。
     */
    public void messageAlert(int userId, int conversationId) {
        if (!wants(userId, "notify_message")) return;
        push(userId, "Fomo鬆", "你有新訊息", "/messages/" + conversationId);
        mail.newMessage(userId, conversationId);
    }

    /** 手機推播：帳號的語言是英文時，標題與內文用字典換成英文（站內通知存的是中文，網頁顯示時才換；推播是送出去的字，所以在這裡換） */
    private void push(int userId, String title, String body, String link) {
        if (!apns.configured()) return;
        if (messages != null && Messages.english(db.scalar(String.class, "SELECT locale FROM users WHERE id = :u", "u", userId))) { title = messages.show(title); body = messages.show(body); }
        for (var row : db.list("SELECT token FROM device_tokens WHERE user_id = :u", "u", userId))
            apns.send((String) row.get("token"), title, body, link);
    }

    /** 帳號設定裡的通知開關；column 只會是程式裡寫死的 notify_team、notify_message */
    private boolean wants(int userId, String column) {
        return Boolean.TRUE.equals(db.scalar(Boolean.class, "SELECT " + column + " FROM users WHERE id = :u", "u", userId));
    }

    public int unread(int userId) { return db.count("SELECT count(*) FROM notifications WHERE user_id = :u AND read_at IS NULL", "u", userId); }

    public void notifyAll(List<Integer> userIds, String type, String title, String body, String link) {
        for (int u : userIds) notify(u, type, title, body, link);
    }

    public Map<String, Object> list(int userId) {
        return Map.of(
                "unread", db.count("SELECT count(*) FROM notifications WHERE user_id = :u AND read_at IS NULL", "u", userId),
                "items", db.list("""
                        SELECT id, type, title, body, link, created_at "createdAt", read_at "readAt"
                        FROM notifications WHERE user_id = :u ORDER BY created_at DESC LIMIT 50""", "u", userId));
    }

    /** 把一則通知標成已讀；回傳剩下的未讀數。不是自己的通知不會被改到。 */
    public int read(int userId, int id) {
        db.exec("UPDATE notifications SET read_at = :n WHERE id = :id AND user_id = :u AND read_at IS NULL", "n", Db.ts(clock.instant()), "id", id, "u", userId);
        return unread(userId);
    }

    public void readAll(int userId) {
        db.exec("UPDATE notifications SET read_at = :n WHERE user_id = :u AND read_at IS NULL", "n", Db.ts(clock.instant()), "u", userId);
    }

    public void registerDevice(int userId, String token) {
        db.exec("INSERT INTO device_tokens (user_id, token, created_at) VALUES (:u, :t, :at) ON CONFLICT DO NOTHING", "u", userId, "t", token, "at", Db.ts(clock.instant()));
    }

    public void log(Integer actorId, String entity, Integer entityId, String action, String payloadJson) {
        db.exec("INSERT INTO event_logs (actor_id, entity, entity_id, action, payload, created_at) VALUES (:a, :e, :i, :ac, cast(:p AS jsonb), :c)",
                "a", actorId, "e", entity, "i", entityId, "ac", action, "p", payloadJson == null ? "{}" : payloadJson, "c", Db.ts(clock.instant()));
    }
}
