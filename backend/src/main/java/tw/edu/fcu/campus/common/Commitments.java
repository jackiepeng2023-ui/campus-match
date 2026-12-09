package tw.edu.fcu.campus.common;

/**
 * 每週時數的累計（2026-12-10 確認的規則，待改進事項 6-b）：
 * 一個人還沒結束的隊伍（招募中、已成隊、已報名；含自己開的）每週時數加總，加上新隊伍不能超過他在履歷填的每週可投入時數。
 * 隊友算他所在缺口的時數；隊長沒有缺口，算這支隊伍各缺口裡最大的時數。草稿、已結束、已解散的隊伍不算。
 */
public final class Commitments {
    private Commitments() {}

    /**
     * 子查詢：某人已承諾的每週時數。
     * userExpr、exceptCaseExpr 是 SQL 運算式或具名參數（例如 "u.id"、":x"）；exceptCaseExpr 給 "NULL" 表示不排除任何隊伍。
     */
    public static String sql(String userExpr, String exceptCaseExpr) {
        return """
                (SELECT coalesce(sum(coalesce((SELECT hr.hours_per_week FROM case_roles hr WHERE hr.id = hm.case_role_id),
                                               (SELECT max(hr.hours_per_week) FROM case_roles hr WHERE hr.case_id = hm.case_id), 0)), 0)
                 FROM case_members hm JOIN cases hc ON hc.id = hm.case_id
                 WHERE hm.user_id = %s AND hc.status IN ('OPEN','FORMED','IN_PROGRESS')
                   AND (cast(%s AS int) IS NULL OR hc.id <> cast(%s AS int)))""".formatted(userExpr, exceptCaseExpr, exceptCaseExpr);
    }

    /**
     * 鎖住一個人（交易結束才放）：同一個人的加入、開隊、調整每週時數一次只處理一件，時數上限與「同場一隊」才不會被同時進來的請求繞過。
     * 用 FOR NO KEY UPDATE：只擋別的同類鎖，不擋外鍵檢查（別的交易寫入指向這個人的訊息、通知時不必等，也不會互相卡死）。
     * 鎖的順序：隊伍 → 申請與缺口 → 人；只會開隊的流程沒有隊伍可鎖，直接鎖人。
     */
    public static void lockUser(Db db, int userId) { db.one("SELECT id FROM users WHERE id = :u FOR NO KEY UPDATE", "u", userId); }

    /** 已承諾的每週時數；exceptCaseId 不為 null 時不算那一支隊伍 */
    public static int committed(Db db, int userId, Integer exceptCaseId) {
        return db.count("SELECT " + sql(":u", ":x"), "u", userId, "x", exceptCaseId);
    }

    /** 履歷上填的每週可投入時數；沒填過當成 0 */
    public static int weekly(Db db, int userId) {
        return db.count("SELECT coalesce((SELECT hours_per_week FROM user_availability WHERE user_id = :u), 0)", "u", userId);
    }

    /**
     * 一個缺口同時等待回覆的邀請上限（6-d）：缺額的 invite_factor 倍、最多 max_pending_invites 位，兩個數字管理員可調。
     * 缺額本身比上限大時以缺額為準，不然連名額都邀不滿。
     */
    public static int inviteLimit(Db db, int need) {
        if (need <= 0) return 0;
        int factor = Math.max(1, param(db, "invite_factor", 3)), cap = Math.max(1, param(db, "max_pending_invites", 10));
        return Math.max(need, Math.min(need * factor, cap));
    }

    private static int param(Db db, String key, int dflt) {
        Integer v = db.scalar(Integer.class, "SELECT value FROM system_params WHERE key = :k", "k", key);
        return v == null ? dflt : v;
    }

    /** 還能投入的每週時數（不會小於 0） */
    public static int free(Db db, int userId, Integer exceptCaseId) {
        return Math.max(0, weekly(db, userId) - committed(db, userId, exceptCaseId));
    }
}
