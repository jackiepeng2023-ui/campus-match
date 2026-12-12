package tw.edu.fcu.campus.safety;

import org.springframework.stereotype.Component;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Db;

import java.util.HashSet;
import java.util.Set;

/**
 * 封鎖關係（FR-19）。任一方封鎖另一方，兩人之間就不能申請、邀請、在洽談對話傳訊息，
 * 推薦名單、找同學、隊伍牆也互相看不到。隊伍群組不受影響（兩人已經在同一支隊伍，要離開隊伍或檢舉訊息）。
 */
@Component
public class Blocks {
    private final Db db;

    public Blocks(Db db) { this.db = db; }

    /** a 封鎖了 b */
    public boolean byMe(int a, int b) {
        return db.count("SELECT count(*) FROM user_blocks WHERE blocker_id = :a AND blocked_id = :b", "a", a, "b", b) > 0;
    }

    /** 任一方向 */
    public boolean between(int a, int b) {
        return a != b && db.count("SELECT count(*) FROM user_blocks WHERE (blocker_id = :a AND blocked_id = :b) OR (blocker_id = :b AND blocked_id = :a)", "a", a, "b", b) > 0;
    }

    /** 和 uid 有封鎖關係（任一方向）的人 */
    public Set<Integer> related(int uid) {
        Set<Integer> out = new HashSet<>();
        for (var r : db.list("SELECT blocked_id id FROM user_blocks WHERE blocker_id = :u UNION SELECT blocker_id FROM user_blocks WHERE blocked_id = :u", "u", uid))
            out.add(Db.i(r.get("id")));
        return out;
    }

    /** uid 封鎖的人 */
    public Set<Integer> mine(int uid) {
        Set<Integer> out = new HashSet<>();
        for (var r : db.list("SELECT blocked_id id FROM user_blocks WHERE blocker_id = :u", "u", uid)) out.add(Db.i(r.get("id")));
        return out;
    }

    /** SQL 片段：兩個欄位（或參數）之間有封鎖關係。前後各留一個空白：接在文字區塊後面時，區塊行尾的空白會被 Java 去掉 */
    public static String sql(String a, String b) {
        return " EXISTS (SELECT 1 FROM user_blocks ub WHERE (ub.blocker_id = " + a + " AND ub.blocked_id = " + b + ") OR (ub.blocker_id = " + b + " AND ub.blocked_id = " + a + ")) ";
    }

    /**
     * 申請或邀請前的檢查。actor 是送出的人，other 是另一方（隊長或被邀請的同學）。
     * 自己封鎖了對方：說清楚、要先解除；對方封鎖了自己：只說目前不能送出，不說是對方封鎖。
     */
    public void assertCanReach(int actor, int other, boolean invite) {
        if (!between(actor, other)) return;
        if (byMe(actor, other)) throw new ApiException(403, "BLOCKED", invite ? "你封鎖了這位同學，要先解除封鎖才能邀請" : "你封鎖了這支隊伍的隊長，要先解除封鎖才能申請");
        throw new ApiException(403, "BLOCKED", invite ? "目前無法邀請這位同學" : "目前無法申請這支隊伍");
    }
}
