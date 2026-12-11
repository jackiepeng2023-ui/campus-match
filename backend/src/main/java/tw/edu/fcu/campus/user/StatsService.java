package tw.edu.fcu.campus.user;

import org.springframework.stereotype.Service;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.review.ReviewTags;

import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** 評價、可信度、回應率：全部即時由互評與申請紀錄計算（D9、D22、D38、D41） */
@Service
public class StatsService {
    private final Db db;

    public StatsService(Db db) { this.db = db; }

    public record Stats(Double peerScore, Double avgRating, Double avgMatch, int reviewCount,
                        double awardScore, double responseRate, int responded, int missed,
                        double credibility, int closedCases, int activeCases) {
        public Map<String, Object> toMap() {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("avgRating", avgRating); m.put("avgMatch", avgMatch); m.put("reviewCount", reviewCount);
            m.put("awardScore", awardScore); m.put("responseRate", responseRate);
            m.put("responded", responded); m.put("missed", missed);
            m.put("credibility", credibility); m.put("closedCases", closedCases); m.put("activeCases", activeCases);
            m.put("peerScore", peerScore);
            return m;
        }

        /**
         * 給其他同學看的版本（規格書第 12 節）：評價平均、相符度、互評分數不給；可信度係數是由相符度算出來的，固定回中性值 1.0；
         * 得獎分數回 0（得獎要本人打開「公開名稱」才列出）。欄位都留著，因為舊版用戶端的模型把它們當成必填。
         * 互評表單上寫明「實際能力和履歷相符嗎」那一題不會公開，所以這幾個數字只有本人（部分）與管理員看得到。
         */
        public Map<String, Object> toPublicMap() {
            Map<String, Object> m = toMap();
            m.put("avgRating", null); m.put("avgMatch", null); m.put("peerScore", null);
            m.put("credibility", 1.0); m.put("awardScore", 0.0);
            return m;
        }
    }

    public Stats of(int userId) { return all(List.of(userId)).getOrDefault(userId, empty()); }

    private Stats empty() { return new Stats(null, null, null, 0, 0, 1.0, 0, 0, 1.0, 0, 0); }

    /** 一次算出多位使用者的統計（推薦名單用） */
    public Map<Integer, Stats> all(List<Integer> userIds) {
        // [舊制四題的平均（沒有就是 -1）, 相符度平均, 則數, 平均每則收到的標籤數]
        Map<Integer, double[]> peer = new HashMap<>();
        for (var r : db.list("""
                SELECT reviewee_id uid, avg((satisfaction + on_time + communication) / 3.0) r, avg(match_score) m, count(*) n,
                       avg(CASE WHEN tags IS NULL OR tags = '' THEN 0 ELSE array_length(string_to_array(tags, ','), 1) END) t
                FROM reviews WHERE submitted_at IS NOT NULL AND revealed_at IS NOT NULL GROUP BY reviewee_id"""))
            peer.put(Db.i(r.get("uid")), new double[]{r.get("r") == null ? -1 : Db.d(r.get("r")), Db.d(r.get("m")), Db.d(r.get("n")), Db.d(r.get("t"))});

        Map<Integer, Double> award = new HashMap<>();
        // 同一競賽（去掉年份與屆次後同名）不疊加，取最高名次
        for (var r : db.list("""
                SELECT uid, sum(s) s FROM (
                  SELECT a.user_id uid, lower(regexp_replace(a.competition, '\\s|[0-9]{4}|第[0-9]+屆', '', 'g')) k, max(am.score) s
                  FROM user_awards a JOIN award_matrix am ON am.rank = a.rank AND am.level = a.level GROUP BY 1, 2) x GROUP BY uid"""))
            award.put(Db.i(r.get("uid")), Db.d(r.get("s")));

        // 回應率：以「應回應者」計 —— APPLY 由發案方回應，INVITE 由被邀請者回應；互評逾時未填也算未回應
        Map<Integer, int[]> resp = new HashMap<>();
        for (var r : db.list("""
                SELECT uid, sum(responded) responded, sum(missed) missed FROM (
                  SELECT CASE WHEN e.direction = 'INVITE' THEN e.user_id ELSE c.owner_id END uid,
                         CASE WHEN e.status IN ('ACCEPTED','DECLINED') THEN 1 ELSE 0 END responded,
                         CASE WHEN e.status = 'EXPIRED' THEN 1 ELSE 0 END missed
                  FROM engagements e JOIN case_roles cr ON cr.id = e.case_role_id JOIN cases c ON c.id = cr.case_id
                  UNION ALL
                  SELECT reviewer_id, CASE WHEN submitted_at IS NOT NULL THEN 1 ELSE 0 END, CASE WHEN missed THEN 1 ELSE 0 END FROM reviews
                ) x GROUP BY uid"""))
            resp.put(Db.i(r.get("uid")), new int[]{Db.i(r.get("responded")), Db.i(r.get("missed"))});

        Map<Integer, int[]> cases = new HashMap<>();  // [closed, active]
        for (var r : db.list("""
                SELECT m.user_id uid,
                       count(*) FILTER (WHERE c.status = 'CLOSED') closed,
                       count(*) FILTER (WHERE c.status IN ('OPEN','FORMED','IN_PROGRESS','CLOSING')) active
                FROM case_members m JOIN cases c ON c.id = m.case_id GROUP BY m.user_id"""))
            cases.put(Db.i(r.get("uid")), new int[]{Db.i(r.get("closed")), Db.i(r.get("active"))});

        Map<Integer, Double> coef = new HashMap<>();
        for (var r : db.list("SELECT match_level, coefficient FROM credibility_coefficients"))
            coef.put(Db.i(r.get("match_level")), Db.d(r.get("coefficient")));

        Map<Integer, Stats> out = new HashMap<>();
        for (int uid : userIds) {
            double[] p = peer.get(uid);
            Double peerScore = p == null ? null : ReviewTags.peerScore(p[3]);      // 平均每則互評收到的標籤數 ÷ 3
            Double avgRating = p == null || p[0] < 0 ? null : round(p[0]);          // 只有舊制四題的互評才有；3.1 的互評不再評分
            Double avgMatch = p == null ? null : round(p[1]);
            int n = p == null ? 0 : (int) p[2];
            double credibility = p == null ? coef.getOrDefault(0, 1.0) : coef.getOrDefault((int) Math.round(p[1]), 1.0);
            int[] rs = resp.getOrDefault(uid, new int[]{0, 0});
            double rate = (rs[0] + rs[1]) == 0 ? 1.0 : rs[0] / (double) (rs[0] + rs[1]);
            int[] cs = cases.getOrDefault(uid, new int[]{0, 0});
            out.put(uid, new Stats(peerScore, avgRating, avgMatch, n, Math.min(1.0, award.getOrDefault(uid, 0.0)),
                    rate, rs[0], rs[1], credibility, cs[0], cs[1]));
        }
        return out;
    }

    private static double round(double v) { return Math.round(v * 100) / 100.0; }
}
