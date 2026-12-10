package tw.edu.fcu.campus.common;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;

import java.io.InputStream;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/**
 * 伺服器文字換成英文的規則（D114）。案例檔 i18n-cases.json 和網頁那一邊共用（web/tools/i18n_parity.mjs），
 * 兩邊對同一句中文要得到同一句英文；用的是真正的字典 i18n/messages_en.json。
 */
class MessagesTest {
    private final Messages en = new Messages();

    @Test
    void sameAnswersAsTheWebPage() throws Exception {
        List<Map<String, String>> cases;
        try (InputStream in = getClass().getResourceAsStream("/i18n-cases.json")) { cases = new ObjectMapper().readValue(in, new TypeReference<>() {}); }
        assertTrue(cases.size() >= 20, "案例檔讀到了");
        for (var c : cases) assertEquals(c.get("en"), en.show(c.get("zh")), c.get("zh"));
    }

    @Test
    void whatIsNotInTheDictionaryStaysAsItIs() {
        assertEquals("全國大專校院智慧創新暨跨域整合創作競賽", en.show("全國大專校院智慧創新暨跨域整合創作競賽"), "比賽名稱是資料，不翻");
        assertEquals("今晚八點圖書館見", en.show("今晚八點圖書館見"));
        assertNull(en.show(null));
        assertEquals("", en.show(""));
        assertEquals("Hello 123", en.show("Hello 123"), "沒有中文的字不用查");
    }

    @Test
    void sentencesWithNamesKeepTheNames() {
        assertEquals("“創業一號” invited you to join. You can chat first before deciding whether to accept", en.show("「創業一號」邀請你加入。可以先聊聊，再決定要不要接受"));
        assertEquals("王小明 joined “創業一號”", en.show("王小明 加入了「創業一號」"));
    }

    @Test
    void pluralFollowsTheNumber() {
        assertTrue(en.show("「甲」距離報名截止還有 1 天，記得到比賽官網報名").contains("1 day until"));
        assertTrue(en.show("「甲」距離報名截止還有 3 天，記得到比賽官網報名").contains("3 days until"));
        assertEquals("1 day left", Messages.fill("{0} {0|day|days} left", 1));
        assertEquals("2 days left", Messages.fill("{0} {0|day|days} left", 2));
    }

    @Test
    void bracketsKeepListItemsTogether() {
        // 「甲（補 A、B）、乙（補 C）」是兩項：括號裡的頓號不能切
        assertEquals("Suggested team: 王小明 (covers Data Analysis, Statistics), 李小華 (covers Presentation Design) → With this, every required skill is covered.",
                en.show("建議組合：王小明（補 資料分析、統計）、李小華（補 簡報設計） → 這樣需要的技能就都有人會了。"));
    }

    @Test
    void templatesFallBackToChineseWhenMissing() {
        assertEquals("Hi 林小安,", en.fmt("{0} 你好：", "林小安"));
        assertEquals("這一句字典裡沒有 7", en.fmt("這一句字典裡沒有 {0}", 7), "沒有英文就用中文的句型");
        assertTrue(Messages.english("en"));
        assertFalse(Messages.english("zh-TW"));
        assertFalse(Messages.english(null), "沒選過語言的帳號算中文");
    }

    @Test
    void everyEnglishSentenceOnlyUsesTheParametersOfItsChineseOne() throws Exception {
        Map<String, String> all;
        try (InputStream in = getClass().getResourceAsStream("/i18n/messages_en.json")) { all = new ObjectMapper().readValue(in, new TypeReference<>() {}); }
        assertEquals(all.size(), en.size());
        var slot = java.util.regex.Pattern.compile("\\{(\\d+)");
        for (var e : all.entrySet()) {
            var zh = new java.util.HashSet<String>(); var m = slot.matcher(e.getKey()); while (m.find()) zh.add(m.group(1));
            m = slot.matcher(e.getValue());
            while (m.find()) assertTrue(zh.contains(m.group(1)), "英文用了中文那一句沒有的參數：" + e.getKey());
        }
    }
}
