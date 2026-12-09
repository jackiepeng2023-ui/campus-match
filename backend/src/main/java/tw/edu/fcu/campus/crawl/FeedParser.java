package tw.edu.fcu.campus.crawl;

import org.w3c.dom.Document;
import org.w3c.dom.Element;
import org.w3c.dom.Node;
import org.w3c.dom.NodeList;
import org.xml.sax.InputSource;

import javax.xml.XMLConstants;
import javax.xml.parsers.DocumentBuilderFactory;
import java.io.StringReader;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;

/**
 * RSS 2.0 與 Atom 的最小解析：每一則只取標題、連結、日期。內文不讀、不存。
 * 來源是外部網站，XML 當成不可信的輸入：不允許 DOCTYPE、不展開外部實體。
 */
public final class FeedParser {
    private FeedParser() {}

    public record Item(String title, String link, LocalDate date) {}

    private static final ZoneId TAIPEI = ZoneId.of("Asia/Taipei");

    public static List<Item> parse(String xml) {
        String s = xml == null ? "" : xml.strip();
        if (s.startsWith("\uFEFF")) s = s.substring(1).strip();            // 有些網站的 feed 開頭帶 BOM
        Document doc;
        try {
            DocumentBuilderFactory f = DocumentBuilderFactory.newInstance();
            f.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
            f.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
            f.setFeature("http://xml.org/sax/features/external-general-entities", false);
            f.setFeature("http://xml.org/sax/features/external-parameter-entities", false);
            f.setFeature("http://apache.org/xml/features/nonvalidating/load-external-dtd", false);
            f.setXIncludeAware(false);
            f.setExpandEntityReferences(false);
            f.setNamespaceAware(false);
            var b = f.newDocumentBuilder();
            b.setErrorHandler(null);                                           // 解析失敗丟例外就好，不要印到標準錯誤
            doc = b.parse(new InputSource(new StringReader(s)));
        } catch (Exception e) {
            throw new SafeFetcher.FetchException("FEED_FORMAT", "這個網址的內容不是讀得懂的 RSS／Atom");
        }
        List<Item> out = new ArrayList<>();
        NodeList items = doc.getElementsByTagName("item");                     // RSS
        for (int i = 0; i < items.getLength(); i++) {
            Element e = (Element) items.item(i);
            add(out, child(e, "title"), child(e, "link"), date(first(child(e, "pubDate"), child(e, "dc:date"))));
        }
        NodeList entries = doc.getElementsByTagName("entry");                  // Atom
        for (int i = 0; i < entries.getLength(); i++) {
            Element e = (Element) entries.item(i);
            String link = null;
            for (Node n = e.getFirstChild(); n != null; n = n.getNextSibling())
                if (n instanceof Element l && l.getTagName().equals("link") && (link == null || "alternate".equals(l.getAttribute("rel")))) link = l.getAttribute("href");
            add(out, child(e, "title"), link, date(first(child(e, "published"), child(e, "updated"))));
        }
        if (out.isEmpty() && items.getLength() == 0 && entries.getLength() == 0 && doc.getElementsByTagName("channel").getLength() == 0 && doc.getElementsByTagName("feed").getLength() == 0)
            throw new SafeFetcher.FetchException("FEED_FORMAT", "這個網址的內容不是 RSS／Atom");
        return out;
    }

    private static void add(List<Item> out, String title, String link, LocalDate date) {
        if (title == null || title.isBlank() || link == null || link.isBlank()) return;
        String t = HtmlTool.plain(title);
        if (!t.isEmpty()) out.add(new Item(t, link.strip(), date));
    }

    /** 直接子元素的文字（不往下找，避免拿到別層同名的元素） */
    private static String child(Element parent, String tag) {
        for (Node n = parent.getFirstChild(); n != null; n = n.getNextSibling())
            if (n instanceof Element e && e.getTagName().equals(tag)) return e.getTextContent();
        return null;
    }

    private static String first(String a, String b) { return a != null && !a.isBlank() ? a : b; }

    static LocalDate date(String s) {
        if (s == null || s.isBlank()) return null;
        String v = s.strip();
        try { return ZonedDateTime.parse(v, DateTimeFormatter.RFC_1123_DATE_TIME).withZoneSameInstant(TAIPEI).toLocalDate(); } catch (Exception ignored) { /* 換下一種格式 */ }
        try { return OffsetDateTime.parse(v).atZoneSameInstant(TAIPEI).toLocalDate(); } catch (Exception ignored) { /* 換下一種格式 */ }
        try { return LocalDate.parse(v.length() >= 10 ? v.substring(0, 10) : v); } catch (Exception ignored) { return null; }
    }
}
