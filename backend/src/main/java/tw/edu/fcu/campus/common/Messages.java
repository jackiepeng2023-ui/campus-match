package tw.edu.fcu.campus.common;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.core.io.ClassPathResource;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.io.InputStream;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 伺服器文字的英文版（3.1 第 5 批，D114）。
 *
 * <p>伺服器寫出來的字（錯誤訊息、通知、對話裡的系統訊息、推薦理由、固定選項的名稱）一律是中文，資料庫裡也存中文。
 * 英文版放在 {@code resources/i18n/messages_en.json}：鍵是中文的「句型」，值是英文的句型，例如
 * <pre>"「{0}」邀請你加入。可以先聊聊，再決定要不要接受" → "“{0}” invited you to join. …"</pre>
 * 句型是用 {@code backend/tools/i18n_extract.py} 從程式裡抽出來的。
 *
 * <p>用在兩個地方：
 * <ul>
 * <li>網頁：英文介面啟動時從 {@code GET /api/v1/meta/i18n/en} 拿這一份，顯示的時候把中文對回句型、換成英文
 *     （web/src/i18n.js 的 __fd）。只影響顯示，程式之間傳的值不變。</li>
 * <li>通知信與手機推播：信是伺服器寫的，所以收件人的語言是英文時，在這裡用 {@link #show} 換好再寄。</li>
 * </ul>
 * 對不到句型的字原樣留著（缺翻譯時退回中文）。比對規則和 web/src/i18n.js 相同，改一邊要記得改另一邊。
 */
@Component
public class Messages {
    public static final String ZH = "zh-TW", EN = "en";
    private static final Pattern HAN = Pattern.compile("[\\u3400-\\u9FFF]");
    private static final Pattern SLOT = Pattern.compile("\\{(\\d+)(?:\\|([^|}]*)\\|([^}]*))?}");
    private static final int MAX_LEN = 1200, MAX_DEPTH = 3;

    private record Shape(Pattern re, String en, int[] order, String longest, int size) {}

    private final Map<String, String> en;
    private final List<Shape> shapes = new ArrayList<>();
    private final String json;

    public Messages() { this(read("i18n/messages_en.json")); }

    Messages(String json) {
        this.json = json;
        try { this.en = new ObjectMapper().readValue(json, new TypeReference<LinkedHashMap<String, String>>() {}); }
        catch (IOException e) { throw new UncheckedIOException("i18n/messages_en.json 不是合法的 JSON", e); }
        for (var e : en.entrySet()) {
            String key = e.getKey();
            Matcher m = SLOT.matcher(key);
            List<Integer> order = new ArrayList<>();
            List<String> parts = new ArrayList<>();
            int last = 0;
            while (m.find()) { parts.add(key.substring(last, m.start())); order.add(Integer.parseInt(m.group(1))); last = m.end(); }
            if (order.isEmpty() || key.startsWith("#")) continue;
            parts.add(key.substring(last));
            String longest = parts.stream().max(Comparator.comparingInt(String::length)).orElse("");
            if (longest.length() < 2) continue;                                   // 文字太少的句型容易誤判，不用
            StringBuilder re = new StringBuilder("^");
            for (int i = 0; i < parts.size(); i++) { if (i > 0) re.append("([^\\n]*?)"); re.append(Pattern.quote(parts.get(i))); }
            shapes.add(new Shape(Pattern.compile(re.append('$').toString()), e.getValue(), order.stream().mapToInt(Integer::intValue).toArray(), longest, key.length() - order.size() * 3));
        }
        shapes.sort(Comparator.comparingInt(Shape::size).reversed());             // 文字多的句型先比，比較不會被籠統的句型搶走
    }

    private static String read(String path) {
        try (InputStream in = new ClassPathResource(path).getInputStream()) { return new String(in.readAllBytes(), StandardCharsets.UTF_8); }
        catch (IOException e) { throw new UncheckedIOException("讀不到 " + path, e); }
    }

    /** 整份字典，原樣回給網頁 */
    public String json() { return json; }
    public int size() { return en.size(); }

    /** 帳號的語言是不是英文；沒選過（null）算中文 */
    public static boolean english(String locale) { return EN.equals(locale); }

    /** 已經寫好的中文（通知的標題與內文）換成英文；整段、一行一行、用「 · 」隔開的幾段依序試，都對不到就原樣回傳 */
    public String show(String zh) {
        if (zh == null || zh.length() > MAX_LEN || !HAN.matcher(zh).find()) return zh;
        String s = zh.strip();
        int at = zh.indexOf(s);
        String head = zh.substring(0, at), tail = zh.substring(at + s.length());
        String hit = line(s);
        if (hit == null && s.contains("\n")) {
            List<String> lines = new ArrayList<>();
            for (String l : s.split("\n", -1)) {
                String t = l.strip(), r = t.isEmpty() || !HAN.matcher(t).find() ? null : line(t);
                lines.add(r == null ? l : l.replace(t, r));
            }
            String joined = String.join("\n", lines);
            if (!joined.equals(s)) hit = joined;
        }
        return hit == null ? zh : head + hit + tail;
    }

    /** 用空白隔開的幾個詞（「中階 1」）：每個有中文的詞字典裡都有，才一起換；有一個查不到就整段不動，免得把資料翻一半 */
    private String words(String s) {
        String[] w = s.split(" ", -1);
        if (w.length < 2) return null;
        List<String> out = new ArrayList<>();
        for (String x : w) {
            if (!HAN.matcher(x).find()) { out.add(x); continue; }
            String h = en.get(x);
            if (h == null) return null;
            out.add(h);
        }
        return String.join(" ", out);
    }

    /** 用「、」列出的幾項（「專案管理、英文溝通」）：每一項都查得到，才一起換 */
    private String listAll(String s) {
        if (s.length() > 200 || !s.contains("、")) return null;
        List<String> out = new ArrayList<>();
        for (String x : splitTop(s, '、')) {
            String t = x.strip();
            if (!HAN.matcher(t).find()) { out.add(t); continue; }
            String h = one(t);
            if (h == null) h = words(t);
            if (h == null) return null;
            out.add(h);
        }
        return String.join(", ", out);
    }

    private String loose(String s) { String h = listAll(s); return h != null ? h : words(s); }

    /** 一行字：整行 → 句型 → 用「 · 」或「｜」隔開的幾段各自查 → 整行是一串固定選項 */
    private String line(String s) {
        String hit = one(s);
        if (hit != null) return hit;
        for (String[] sep : new String[][]{{" · ", " · "}, {"｜", " | "}}) {
            if (!s.contains(sep[0])) continue;
            List<String> out = new ArrayList<>();
            boolean changed = false;
            for (String seg : s.split(Pattern.quote(sep[0]), -1)) {
                String t = seg.strip(), r = null;
                if (!t.isEmpty() && HAN.matcher(t).find()) { r = one(t); if (r == null) r = loose(t); }
                if (r != null) changed = true;
                out.add(r == null ? seg : seg.replace(t, r));
            }
            if (changed) return String.join(sep[1], out);
        }
        return loose(s);
    }

    /** 句型加參數：英文有這一句就用英文的句型，沒有就用中文的句型 */
    public String fmt(String zhTemplate, Object... args) {
        String tpl = en.get(zhTemplate);
        return fill(tpl == null ? zhTemplate : tpl, args);
    }

    private String one(String s) {
        String hit = en.get(s);
        return hit != null ? hit : match(s, 0);
    }

    private String match(String s, int depth) {
        for (Shape p : shapes) {
            if (!s.contains(p.longest())) continue;
            Matcher m = p.re().matcher(s);
            if (!m.matches() || !groupsBalanced(m)) continue;
            int max = 0;
            for (int i : p.order()) max = Math.max(max, i);
            Object[] args = new Object[max + 1];
            for (int k = 0; k < p.order().length; k++) args[p.order()[k]] = part(m.group(k + 1), depth);
            return fill(p.en(), args);
        }
        return null;
    }

    // 括號、引號要成對：句型對到的值如果括號不成對，表示切錯位置，換下一個句型
    private static final String OPEN = "（「(", CLOSE = "）」)";
    private static final Pattern TOKEN_SEP = Pattern.compile("(?<=[（）・：])|(?=[（）・：])");
    private static final Map<Character, String> PUNCT = Map.ofEntries(Map.entry('：', ": "), Map.entry('，', ", "), Map.entry('、', ", "), Map.entry('。', ". "), Map.entry('；', "; "),
            Map.entry('（', " ("), Map.entry('）', ")"), Map.entry('／', "/"), Map.entry('！', "! "), Map.entry('？', "? "), Map.entry('「', "“"), Map.entry('」', "”"), Map.entry('｜', " | "),
            Map.entry('　', " "), Map.entry('～', "–"), Map.entry('＋', "+"), Map.entry('・', " · "));

    private static boolean balanced(String s) {
        int d = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (OPEN.indexOf(c) >= 0) d++;
            else if (CLOSE.indexOf(c) >= 0 && --d < 0) return false;
        }
        return d == 0;
    }

    private static boolean groupsBalanced(Matcher m) {
        for (int i = 1; i <= m.groupCount(); i++) if (!balanced(m.group(i))) return false;
        return true;
    }

    /** 用「、」切開，但括號裡的「、」不切（「甲（補 A、B）、乙（補 C）」是兩項，不是三項） */
    private static List<String> splitTop(String s, char sep) {
        List<String> out = new ArrayList<>();
        StringBuilder cur = new StringBuilder();
        int d = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (OPEN.indexOf(c) >= 0) d++;
            else if (CLOSE.indexOf(c) >= 0) d--;
            if (c == sep && d <= 0) { out.add(cur.toString()); cur.setLength(0); } else cur.append(c);
        }
        out.add(cur.toString());
        return out;
    }

    private static String punct(String s) {
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < s.length(); i++) { String r = PUNCT.get(s.charAt(i)); if (r == null) b.append(s.charAt(i)); else b.append(r); }
        return b.toString().replaceAll(" {2,}", " ");
    }

    /** 句子裡帶的值：固定選項、另一個句型、用「、」列出的幾項，或「名稱（階級・狀態）」這種用括號與間隔號隔開的小段 */
    private String part(String v, int depth) {
        String s = v.strip();
        if (s.isEmpty() || !HAN.matcher(s).find()) return v;
        String hit = en.get(s);
        if (hit == null && depth < MAX_DEPTH) hit = match(s, depth + 1);
        if (hit == null) hit = words(s);
        if (hit != null) return v.replace(s, hit);
        if (depth < MAX_DEPTH + 1 && s.contains("、")) {
            List<String> items = splitTop(s, '、');
            if (items.size() > 1) {
                List<String> done = new ArrayList<>();
                for (String x : items) done.add(part(x, depth + 1));
                return v.replace(s, String.join(", ", done));
            }
        }
        String[] toks = TOKEN_SEP.split(s);
        if (toks.length > 1) {
            boolean changed = false;
            StringBuilder b = new StringBuilder();
            for (String tk : toks) {
                String t = tk.strip(), h = t.isEmpty() || !HAN.matcher(t).find() ? null : en.get(t);
                if (h != null) changed = true;
                b.append(h == null ? tk : tk.replace(t, h));
            }
            if (changed) return v.replace(s, punct(b.toString()));
        }
        return v;
    }

    private static boolean isOne(String v) {
        try { return Double.parseDouble(v.strip()) == 1; } catch (NumberFormatException e) { return false; }
    }

    /** {0} 換成參數；英文可以寫 {0|team|teams}：參數是 1 用前面的字，否則用後面的 */
    static String fill(String tpl, Object... args) {
        Matcher m = SLOT.matcher(tpl);
        StringBuilder b = new StringBuilder();
        while (m.find()) {
            int i = Integer.parseInt(m.group(1));
            String v = i < args.length ? String.valueOf(args[i]) : "";
            String out = m.group(2) == null ? v : (isOne(v) ? m.group(2) : m.group(3));
            m.appendReplacement(b, Matcher.quoteReplacement(out));
        }
        return m.appendTail(b).toString();
    }
}
