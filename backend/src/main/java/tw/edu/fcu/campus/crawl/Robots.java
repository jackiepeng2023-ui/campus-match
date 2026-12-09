package tw.edu.fcu.campus.crawl;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * robots.txt 的規則（照 RFC 9309）：挑出適用自己的那一組（先找指名自己的，沒有才用 *），
 * 路徑比對支援 * 與結尾的 $，最具體（位元組數最多）的規則優先，一樣時 Allow 優先。另外讀 Crawl-delay（非標準，有寫就照做）。
 *
 * robots.txt 也是外部來的內容：比對不用正規表示式（一堆 * 的規則會讓它算很久），規則太多就保守地當成全部不准。
 */
public final class Robots {
    private record Rule(boolean allow, String[] parts, boolean anchored, int length) {}
    private static final int MAX_RULES = 2000, MAX_RULE_LENGTH = 1000;
    private final List<Rule> rules = new ArrayList<>();
    private Integer crawlDelaySeconds;
    private final boolean denyAll;

    private Robots(boolean denyAll) { this.denyAll = denyAll; }

    /** 讀不到 robots.txt（站方拒絕或連不上）：保守起見當成全部不准 */
    public static Robots denyAll() { return new Robots(true); }
    /** 沒有 robots.txt：沒有限制 */
    public static Robots allowAll() { return new Robots(false); }

    /** @param agentToken 自己的名稱（User-Agent 的產品名稱，例如 CampusMatchBot） */
    public static Robots parse(String text, String agentToken) {
        String me = agentToken.toLowerCase(Locale.ROOT);
        List<String[]> mine = new ArrayList<>(), star = new ArrayList<>();
        boolean forMe = false, forStar = false, inAgents = false, named = false;
        for (String raw : text.split("\\r?\\n|\\r")) {
            int hash = raw.indexOf('#');
            String line = (hash < 0 ? raw : raw.substring(0, hash)).trim();
            int c = line.indexOf(':');
            if (c <= 0) continue;
            String key = line.substring(0, c).trim().toLowerCase(Locale.ROOT), val = line.substring(c + 1).trim();
            if (key.equals("user-agent")) {
                if (!inAgents) { forMe = false; forStar = false; }            // 新的一組開始
                inAgents = true;
                if (val.equals("*")) forStar = true;
                else if (token(val).equals(me)) { forMe = true; named = true; }
                continue;
            }
            inAgents = false;
            if (key.equals("allow") || key.equals("disallow") || key.equals("crawl-delay")) {
                if (forMe) mine.add(new String[]{key, val});
                if (forStar) star.add(new String[]{key, val});
            }
        }
        List<String[]> use = named ? mine : star;
        if (use.size() > MAX_RULES) return denyAll();                         // 規則多到不合理：不冒險
        Robots r = new Robots(false);
        for (String[] kv : use) {
            if (kv[0].equals("crawl-delay")) {
                try { double d = Double.parseDouble(kv[1]); if (d >= 0 && d < 86_400) r.crawlDelaySeconds = (int) Math.ceil(d); } catch (NumberFormatException ignored) { /* 寫壞的就略過 */ }
            } else if (!kv[1].isEmpty() && kv[1].length() <= MAX_RULE_LENGTH) {  // 空的 Disallow 表示沒有限制
                boolean anchored = kv[1].endsWith("$");
                String path = norm(anchored ? kv[1].substring(0, kv[1].length() - 1) : kv[1]);
                r.rules.add(new Rule(kv[0].equals("allow"), path.split("\\*", -1), anchored, octets(path)));
            }
        }
        return r;
    }

    /** User-agent 那一行的產品名稱：只取開頭的英數字、底線與連字號（CampusMatchBot/3.1 → campusmatchbot） */
    private static String token(String ua) {
        int i = 0;
        while (i < ua.length() && (Character.isLetterOrDigit(ua.charAt(i)) || ua.charAt(i) == '_' || ua.charAt(i) == '-') && ua.charAt(i) < 128) i++;
        return ua.substring(0, i).toLowerCase(Locale.ROOT);
    }

    /** 兩邊用同一種寫法再比：中文轉成 %XX、%xx 的十六進位用大寫、不需要編碼的字元（英數字與 - . _ ~）還原 */
    static String norm(String path) {
        String s = SafeFetcher.ascii(path);
        StringBuilder sb = new StringBuilder(s.length());
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '%' && i + 2 < s.length() && hex(s.charAt(i + 1)) >= 0 && hex(s.charAt(i + 2)) >= 0) {
                int v = hex(s.charAt(i + 1)) * 16 + hex(s.charAt(i + 2));
                if ((v >= 'a' && v <= 'z') || (v >= 'A' && v <= 'Z') || (v >= '0' && v <= '9') || v == '-' || v == '.' || v == '_' || v == '~') sb.append((char) v);
                else sb.append('%').append(Character.toUpperCase(s.charAt(i + 1))).append(Character.toUpperCase(s.charAt(i + 2)));
                i += 2;
            } else sb.append(c);
        }
        return sb.toString();
    }

    /** 規則有多具體：照 RFC 9309 用位元組數比（%XX 算一個位元組），同一條規則不管寫成中文或 %XX 都一樣長 */
    private static int octets(String normalized) {
        int n = 0;
        for (int i = 0; i < normalized.length(); i++, n++)
            if (normalized.charAt(i) == '%' && i + 2 < normalized.length() && hex(normalized.charAt(i + 1)) >= 0 && hex(normalized.charAt(i + 2)) >= 0) i += 2;
        return n;
    }

    private static int hex(char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; }

    /** 規則切成的各段要依序出現：第一段在開頭；有 $ 時最後一段要剛好在結尾 */
    private static boolean matches(Rule r, String s) {
        String[] p = r.parts();
        if (p.length == 1) return r.anchored() ? s.equals(p[0]) : s.startsWith(p[0]);
        if (!s.startsWith(p[0])) return false;
        int pos = p[0].length();
        for (int i = 1; i < p.length; i++) {
            if (i == p.length - 1 && r.anchored()) return s.length() - p[i].length() >= pos && s.endsWith(p[i]);
            int at = s.indexOf(p[i], pos);
            if (at < 0) return false;
            pos = at + p[i].length();
        }
        return true;
    }

    /** @param pathAndQuery 例如 /events-list/?id=1（沒有路徑時是 /） */
    public boolean allowed(String pathAndQuery) {
        if (denyAll) return false;
        String target = norm(pathAndQuery == null || pathAndQuery.isEmpty() ? "/" : pathAndQuery);
        Rule best = null;
        for (Rule r : rules) {
            if (!matches(r, target)) continue;
            if (best == null || r.length() > best.length() || (r.length() == best.length() && r.allow())) best = r;
        }
        return best == null || best.allow();
    }

    public Integer crawlDelaySeconds() { return crawlDelaySeconds; }
}
