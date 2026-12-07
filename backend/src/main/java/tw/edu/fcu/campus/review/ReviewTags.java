package tw.edu.fcu.campus.review;

import java.util.*;

/**
 * 互評的標籤（FR-17、D72）：六個固定選項，每則互評最多選 3 個。資料庫存代號，畫面顯示中文。
 * 選項取自同學版 Fomo鬆 的合作互評。
 */
public final class ReviewTags {
    private ReviewTags() {}

    public static final int MAX_PER_REVIEW = 3;

    /** 代號 → 顯示文字；順序就是畫面上的順序 */
    public static final Map<String, String> LABEL;
    static {
        Map<String, String> m = new LinkedHashMap<>();
        m.put("HELPFUL", "熱心助人"); m.put("PROACTIVE", "積極主動"); m.put("COMMUNICATIVE", "善於溝通");
        m.put("RELIABLE", "準時可靠"); m.put("TEAMWORK", "團隊合作"); m.put("PROBLEM_SOLVING", "問題解決");
        LABEL = Collections.unmodifiableMap(m);
    }

    /** 給畫面的選項清單 */
    public static List<Map<String, String>> options() {
        return LABEL.entrySet().stream().map(e -> Map.of("code", e.getKey(), "label", e.getValue())).toList();
    }

    /** 檢查並整理一則互評的標籤：去掉重複、依固定順序排列。不認得的代號或超過 3 個會丟出 IllegalArgumentException。 */
    public static List<String> normalize(Collection<String> tags) {
        if (tags == null) return List.of();
        Set<String> picked = new HashSet<>();
        for (String t : tags) {
            if (t == null || !LABEL.containsKey(t)) throw new IllegalArgumentException("沒有這個標籤：" + t);
            picked.add(t);
        }
        if (picked.size() > MAX_PER_REVIEW) throw new IllegalArgumentException("每位隊友最多選 " + MAX_PER_REVIEW + " 個標籤");
        return LABEL.keySet().stream().filter(picked::contains).toList();
    }

    /** 舊格式（四題 1–5 分）換算成標籤，和遷移腳本 V3_2_0 用同一條規則 */
    public static List<String> fromRatings(Integer satisfaction, Integer onTime, Integer communication) {
        List<String> out = new ArrayList<>();
        if (onTime != null && onTime >= 4) out.add("RELIABLE");
        if (communication != null && communication >= 4) out.add("COMMUNICATIVE");
        if (satisfaction != null && satisfaction >= 4) out.add("TEAMWORK");
        return normalize(out);
    }

    /** 累計次數 → 畫面用的清單（次數多的在前；同次數依固定順序） */
    public static List<Map<String, Object>> view(Map<String, Integer> counts) {
        List<String> order = new ArrayList<>(LABEL.keySet());
        return counts.entrySet().stream().filter(e -> LABEL.containsKey(e.getKey()) && e.getValue() > 0)
                .sorted(Comparator.<Map.Entry<String, Integer>>comparingInt(e -> -e.getValue()).thenComparingInt(e -> order.indexOf(e.getKey())))
                .map(e -> { Map<String, Object> m = new LinkedHashMap<>(); m.put("code", e.getKey()); m.put("label", LABEL.get(e.getKey())); m.put("count", e.getValue()); return m; })
                .toList();
    }

    /** 排序用的隊友互評分數（規格書第 8.8 節）：平均每則互評收到的標籤數 ÷ 3，介於 0 與 1 */
    public static double peerScore(double avgTagsPerReview) {
        return Math.max(0, Math.min(1, avgTagsPerReview / MAX_PER_REVIEW));
    }
}
