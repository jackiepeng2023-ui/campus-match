package tw.edu.fcu.campus.crawl;

import java.net.URI;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 從網頁取出需要的三樣東西：標題、內文的純文字、頁面上的連結。只做字串處理，不執行任何腳本，也不載入圖片與樣式。
 *
 * 網頁是外部來的、不可信的輸入，所以標籤的處理都是從頭到尾掃一次（不用會回頭重試的正規表示式），
 * 寫壞的或故意刁難的頁面最多讓結果變短，不會讓伺服器卡住。
 *
 * 文字裡的 Email 與電話一律遮掉：簡章與轉知公告常附承辦人的聯絡方式，系統不存這些。
 * 「聯絡人：王小明」這種最常見的寫法，姓名也遮掉；其他寫法的姓名認不出來（已知限制），所以草稿沒有聯絡人欄位、核准前要人工看過。
 */
public final class HtmlTool {
    private HtmlTool() {}

    /** 裡面不是標記的元素：整段丟掉；沒有結尾標籤就丟到文件結尾 */
    private static final Set<String> RAW = Set.of("script", "style");
    /** 不算內文的元素（選單、表單元件、內嵌內容）：有結尾標籤才整段丟掉 */
    private static final Set<String> NOT_CONTENT = Set.of("noscript", "svg", "template", "iframe", "object", "canvas", "select", "button", "textarea", "nav");
    /** 一段一行 */
    private static final Set<String> BLOCKS = Set.of("p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "section", "article", "header", "footer", "main", "aside",
            "dd", "dt", "dl", "blockquote", "table", "ul", "ol", "form", "figure", "figcaption", "address", "pre", "hr", "br", "title", "body", "html");
    /** 夾在句子裡的標籤：拿掉就好，不補空白（中文字之間不該多出空白） */
    private static final Set<String> INLINE = Set.of("b", "strong", "i", "em", "u", "span", "font", "mark", "small", "sub", "sup", "abbr", "cite", "code", "s", "del", "ins", "q", "time", "wbr");
    private static final int MAX_LINKS = 2000, MAX_ATTRS = 2000, MAX_ANCHOR_TEXT = 2000;

    private static final Pattern HREF = Pattern.compile("\\bhref\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", Pattern.CASE_INSENSITIVE);
    private static final Pattern TITLE_ATTR = Pattern.compile("\\btitle\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')", Pattern.CASE_INSENSITIVE);
    private static final Pattern ENTITY = Pattern.compile("&(#[xX][0-9a-fA-F]{1,6}|#[0-9]{1,7}|[a-zA-Z]{2,8});");
    private static final Map<String, String> NAMED = Map.ofEntries(Map.entry("amp", "&"), Map.entry("lt", "<"), Map.entry("gt", ">"), Map.entry("quot", "\""), Map.entry("apos", "'"),
            Map.entry("nbsp", " "), Map.entry("ndash", "–"), Map.entry("mdash", "—"), Map.entry("hellip", "…"), Map.entry("middot", "·"), Map.entry("lsquo", "‘"), Map.entry("rsquo", "’"),
            Map.entry("ldquo", "“"), Map.entry("rdquo", "”"), Map.entry("copy", "©"), Map.entry("reg", "®"), Map.entry("times", "×"));
    // 電話認這幾種寫法：手機、(04)2451-7250、04-24517250、+886-4-2451-7250、分機。每一段的長度都有上限。
    private static final Pattern PHONE = Pattern.compile("(?<!\\d)09\\d{2}[-\\s]?\\d{3}[-\\s]?\\d{3}(?!\\d)"
            + "|(?<!\\d)(?:\\+886[-\\s]?\\d{1,2}[-\\s]?|\\(0\\d{1,2}\\)\\s?|0\\d{1,2}[-\\s])\\d{3,4}[-\\s]?\\d{3,4}(?!\\d)"
            + "|(?:分機|ext\\.?)\\s{0,2}[:：]?\\s{0,2}\\d{3,5}", Pattern.CASE_INSENSITIVE);
    private static final Pattern CONTACT = Pattern.compile("(聯絡人|承辦人|聯絡窗口|承辦窗口)(\\s{0,2}[:：]\\s{0,2}|\\s{1,2})[\\u4e00-\\u9fff]{1,4}?"
            + "(?:先生|小姐|女士|老師|教授|助理|助教|組長|主任|同學|(?=[^\\u4e00-\\u9fff]|$))");

    public record Link(String text, String url) {}

    /** 頁面標題：先用 h1，沒有才用 title（title 常帶著網站名稱） */
    public static String title(String html) {
        String s = dropBlocks(html == null ? "" : html, false);
        for (String tag : new String[]{"h1", "title"}) {
            String inner = firstElement(s, tag);
            if (inner == null) continue;
            String t = plain(inner);
            if (!t.isBlank()) return cut(mask(t), 160);
        }
        return "";
    }

    /** 內文的純文字：去掉腳本、樣式、選單與標籤，一段一行，Email 與電話遮掉 */
    public static String text(String html) {
        String s = strip(dropBlocks(html == null ? "" : html, true), true);
        StringBuilder sb = new StringBuilder();
        for (String line : unescape(s).split("\n")) {
            String t = collapse(line);
            if (!t.isEmpty()) sb.append(t).append('\n');
        }
        return mask(sb.toString().strip());
    }

    /** 頁面上的連結（只留 http／https，去掉 # 之後；同一個網址只留第一次出現的文字） */
    public static List<Link> links(String html, URI base) {
        String s = dropBlocks(html == null ? "" : html, false);              // 腳本裡寫的不是連結；選單裡的連結照算，由來源的連結條件去篩
        Map<String, Link> out = new LinkedHashMap<>();
        int i = 0;
        while (out.size() < MAX_LINKS) {
            int at = indexOfTag(s, "a", i);
            if (at < 0) break;
            int gt = s.indexOf('>', at);
            if (gt < 0) break;
            i = gt + 1;
            if (gt - at > MAX_ATTRS) continue;                                // 屬性長得不合理：略過
            String attrs = s.substring(at + 2, gt);
            int close = closing(s, "a", gt + 1, gt + 1 + MAX_ANCHOR_TEXT);
            if (close < 0) continue;                                          // 沒有在合理範圍內關起來：略過
            Matcher h = HREF.matcher(attrs);
            if (!h.find()) continue;
            String href = unescape(first(h.group(1), h.group(2), h.group(3))).strip(), low = href.toLowerCase();
            if (href.isEmpty() || href.startsWith("#") || low.startsWith("javascript:") || low.startsWith("mailto:") || low.startsWith("tel:") || low.startsWith("data:")) continue;
            String text = plain(s.substring(gt + 1, close));
            if (text.isEmpty()) { Matcher t = TITLE_ATTR.matcher(attrs); if (t.find()) text = collapse(unescape(first(t.group(1), t.group(2), null))); }
            if (text.isEmpty()) continue;
            URI u;
            try { u = base.resolve(SafeFetcher.ascii(href.replace(" ", "%20"))); } catch (Exception e) { continue; }
            if (u.getScheme() == null || !(u.getScheme().equalsIgnoreCase("http") || u.getScheme().equalsIgnoreCase("https")) || u.getHost() == null) continue;
            String url = u.toString();
            int hash = url.indexOf('#');
            if (hash >= 0) url = url.substring(0, hash);
            out.putIfAbsent(url, new Link(cut(mask(text), 300), url));
        }
        return new ArrayList<>(out.values());
    }

    /** RSS 標題這類短文字：去掉夾在裡面的標籤與 HTML 符號 */
    public static String plain(String s) { return s == null ? "" : collapse(unescape(strip(s, false))); }

    // ---------- 掃描 ----------
    /**
     * 去掉註解與不是內文的元素。forText 是 true 時連 head 與選單這類元素一起丟（取內文用）；false 只丟註解、腳本與樣式（取標題與連結用）。
     * 每個位置最多看一次：找不到結尾標籤的元素名稱記下來，之後不再找。
     */
    private static String dropBlocks(String s, boolean forText) {
        StringBuilder out = new StringBuilder(s.length());
        Set<String> unclosed = new HashSet<>();
        int i = 0, n = s.length();
        while (i < n) {
            int lt = s.indexOf('<', i);
            if (lt < 0) { out.append(s, i, n); break; }
            out.append(s, i, lt);
            if (s.startsWith("<!--", lt)) {
                int end = s.indexOf("-->", lt + 4);
                out.append(' ');
                i = end < 0 ? n : end + 3;
                continue;
            }
            String name = tagName(s, lt + 1);
            boolean raw = RAW.contains(name), drop = raw || (forText && (NOT_CONTENT.contains(name) || name.equals("head")));
            int gt = drop ? s.indexOf('>', lt) : -1;
            if (!drop || gt < 0 || unclosed.contains(name)) { out.append('<'); i = lt + 1; continue; }
            if (s.charAt(gt - 1) == '/') { out.append(' '); i = gt + 1; continue; }             // <iframe />：沒有內容
            int close = closing(s, name, gt + 1, n);
            if (close < 0 && name.equals("head")) close = indexOfTag(s, "body", gt + 1);         // head 的結尾標籤可以省略：到 body 為止
            if (close < 0) {
                if (raw) { i = n; break; }                                                       // 腳本沒有關：後面都不是內文
                unclosed.add(name); out.append('<'); i = lt + 1; continue;                       // 其他元素沒有關：當成一般標籤
            }
            out.append('\n');
            if (name.equals("head") && !s.regionMatches(true, close, "</head", 0, 6)) { i = close; continue; }   // 停在 <body
            int end = s.indexOf('>', close);
            i = end < 0 ? n : end + 1;
        }
        return out.toString();
    }

    /** 標籤換成空白（夾在句子裡的粗體、span 這類直接拿掉）；breaks 是 true 時，段落類的標籤換成換行。標籤沒有關起來，後面的就不算內文 */
    private static String strip(String s, boolean breaks) {
        StringBuilder sb = new StringBuilder(s.length());
        int i = 0, n = s.length();
        while (i < n) {
            char c = s.charAt(i);
            char next = i + 1 < n ? s.charAt(i + 1) : ' ';
            if (c == '<' && (isLetter(next) || next == '/' || next == '!' || next == '?')) {
                int gt = s.indexOf('>', i + 1);
                if (gt < 0) break;
                String name = tagName(s, next == '/' ? i + 2 : i + 1);
                if (!INLINE.contains(name)) sb.append(breaks && BLOCKS.contains(name) ? '\n' : ' ');
                i = gt + 1;
            } else { sb.append(c); i++; }
        }
        return sb.toString();
    }

    /** 第一個這種元素的內容；沒有結尾標籤時最多取 300 個字 */
    private static String firstElement(String s, String name) {
        int at = indexOfTag(s, name, 0);
        if (at < 0) return null;
        int gt = s.indexOf('>', at);
        if (gt < 0) return null;
        int close = closing(s, name, gt + 1, gt + 1 + 2000);
        return s.substring(gt + 1, close < 0 ? Math.min(s.length(), gt + 1 + 300) : close);
    }

    private static boolean isLetter(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
    private static boolean isNameChar(char c) { return isLetter(c) || (c >= '0' && c <= '9') || c == '-' || c == ':'; }

    /** pos 開始的標籤名稱（小寫）；不是英文字母開頭就回傳空字串 */
    private static String tagName(String s, int pos) {
        int n = s.length(), i = pos;
        if (i >= n || !isLetter(s.charAt(i))) return "";
        while (i < n && i - pos < 16 && isNameChar(s.charAt(i))) i++;
        return s.substring(pos, i).toLowerCase();
    }

    /** from 之後第一個 &lt;name 起始標籤的位置 */
    private static int indexOfTag(String s, String name, int from) {
        int i = from, len = name.length();
        while (true) {
            int at = s.indexOf('<', i);
            if (at < 0) return -1;
            if (s.regionMatches(true, at + 1, name, 0, len) && (at + 1 + len >= s.length() || !isNameChar(s.charAt(at + 1 + len)))) return at;
            i = at + 1;
        }
    }

    /** from 到 limit 之間第一個 &lt;/name 結尾標籤的位置；只看這個範圍，不會一路找到文件結尾 */
    private static int closing(String s, String name, int from, int limit) {
        int len = name.length(), end = Math.min(limit, s.length());
        for (int i = from; i + 1 < end; i++) {
            if (s.charAt(i) != '<' || s.charAt(i + 1) != '/') continue;
            if (s.regionMatches(true, i + 2, name, 0, len) && (i + 2 + len >= s.length() || !isNameChar(s.charAt(i + 2 + len)))) return i;
        }
        return -1;
    }

    // ---------- 文字 ----------
    public static String unescape(String s) {
        if (s == null || s.indexOf('&') < 0) return s == null ? "" : s;
        Matcher m = ENTITY.matcher(s);
        StringBuilder sb = new StringBuilder();
        while (m.find()) {
            String e = m.group(1), r;
            try {
                if (e.startsWith("#x") || e.startsWith("#X")) r = cp(Integer.parseInt(e.substring(2), 16));
                else if (e.startsWith("#")) r = cp(Integer.parseInt(e.substring(1)));
                else r = NAMED.getOrDefault(e.toLowerCase(), m.group());
            } catch (Exception ex) { r = " "; }
            m.appendReplacement(sb, Matcher.quoteReplacement(r));
        }
        m.appendTail(sb);
        return sb.toString();
    }

    private static String cp(int code) { return Character.isValidCodePoint(code) && code >= 32 ? new String(Character.toChars(code)) : " "; }

    public static String mask(String s) {
        if (s == null) return "";
        return CONTACT.matcher(PHONE.matcher(maskEmails(s)).replaceAll("[電話]")).replaceAll("$1$2[姓名]");
    }

    private static boolean isLabel(char c) { return isLetter(c) || (c >= '0' && c <= '9') || c == '-'; }
    private static boolean isLocal(char c) { return isLabel(c) || c == '.' || c == '_' || c == '%' || c == '+'; }
    private static boolean isBlank(char c) { return c == ' ' || c == '\t' || c == '\u00A0' || c == '\u3000'; }

    /**
     * Email 換成 [Email]：從每個 @ 往兩邊看（帳號最多 64 個字、網域至少要有一個點），@ 兩邊容許一兩個空白（abc @ unit.example.org）。
     * 不用正規表示式：一長串英數字會讓它從每個位置重試一次。
     */
    static String maskEmails(String s) {
        int n = s.length(), copied = 0;
        StringBuilder sb = null;
        for (int at = 0; at < n; at++) {
            char c = s.charAt(at);
            if (c != '@' && c != '＠') continue;
            int l = at, blanks = 0;
            while (l > copied && blanks < 2 && isBlank(s.charAt(l - 1))) { l--; blanks++; }
            int from = l;
            while (from > copied && l - from < 64 && isLocal(s.charAt(from - 1))) from--;
            if (from == l) continue;                                          // @ 前面不是帳號
            int e = at + 1, dots = 0;
            for (blanks = 0; e < n && blanks < 2 && isBlank(s.charAt(e)); blanks++) e++;
            while (true) {
                int start = e;
                while (e < n && e - start < 63 && isLabel(s.charAt(e))) e++;
                if (e == start) break;
                if (dots < 8 && e + 1 < n && s.charAt(e) == '.' && isLabel(s.charAt(e + 1))) { e++; dots++; } else break;
            }
            if (dots == 0) continue;                                          // a@b 這種沒有網域的不算
            if (sb == null) sb = new StringBuilder(n);
            sb.append(s, copied, from).append("[Email]");
            copied = e; at = e - 1;
        }
        return sb == null ? s : sb.append(s, copied, n).toString();
    }

    public static String collapse(String s) { return s == null ? "" : s.replace('\u00A0', ' ').replace('\u3000', ' ').replaceAll("[\\s\\p{Cntrl}]+", " ").strip(); }

    public static String cut(String s, int n) { return s.length() > n ? s.substring(0, n) : s; }

    private static String first(String a, String b, String c) { return a != null ? a : b != null ? b : c == null ? "" : c; }
}
