package tw.edu.fcu.campus.common;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;

import java.io.InputStream;
import java.util.regex.Pattern;

import static org.junit.jupiter.api.Assertions.*;

/**
 * 隱私權政策、服務條款、開源授權（resources/legal/legal.json）：網頁與 App 都讀這一份。
 * 中文與英文的段落要一一對得上；營運者與聯絡方式要在；英文版不能留中文（「Fomo鬆」與畫面上的原文名稱除外）。
 */
class LegalTextTest {
    private static final Pattern HAN = Pattern.compile("[\\u3400-\\u9fff]");

    private JsonNode legal() throws Exception {
        try (InputStream in = getClass().getResourceAsStream("/legal/legal.json")) {
            assertNotNull(in, "找不到 legal/legal.json");
            return new ObjectMapper().readTree(in);
        }
    }

    @Test
    void operatorAndContactAreThere() throws Exception {
        JsonNode j = legal();
        assertEquals("Jack Peng", j.path("operator").path("name").asText());
        String email = j.path("operator").path("email").asText();
        assertTrue(email.contains("@"));
        assertTrue(j.path("docs").path("privacy").path("zh").toString().contains(email), "隱私權政策要寫聯絡 Email");
        assertTrue(j.path("docs").path("terms").path("zh").toString().contains(email), "服務條款要寫聯絡 Email");
    }

    @Test
    void chineseAndEnglishHaveTheSameShape() throws Exception {
        JsonNode docs = legal().path("docs");
        for (String doc : new String[]{"privacy", "terms", "licenses"}) {
            JsonNode zh = docs.path(doc).path("zh"), en = docs.path(doc).path("en");
            assertFalse(zh.path("title").asText().isBlank(), doc);
            assertEquals(zh.path("intro").size(), en.path("intro").size(), doc + " 的前言段數");
            assertEquals(zh.path("sections").size(), en.path("sections").size(), doc + " 的節數");
            for (int i = 0; i < zh.path("sections").size(); i++) {
                JsonNode a = zh.path("sections").get(i).path("body"), b = en.path("sections").get(i).path("body");
                assertEquals(a.size(), b.size(), doc + " 第 " + (i + 1) + " 節的段數");
                for (int k = 0; k < a.size(); k++)
                    assertEquals(a.get(k).path("list").size(), b.get(k).path("list").size(), doc + " 第 " + (i + 1) + " 節第 " + (k + 1) + " 段的項目數");
            }
        }
    }

    @Test
    void englishHasNoLeftoverChinese() throws Exception {
        JsonNode docs = legal().path("docs");
        for (String doc : new String[]{"privacy", "terms", "licenses"}) {
            String en = docs.path(doc).path("en").toString().replace("Fomo鬆", "").replace("已離開的成員", "");
            assertFalse(HAN.matcher(en).find(), doc + " 的英文版還有中文：" + en.replaceAll("^.*?([\\u3400-\\u9fff].{0,20}).*$", "$1"));
        }
    }

    @Test
    void everyComponentHasALicenseText() throws Exception {
        JsonNode j = legal();
        assertTrue(j.path("components").size() > 0);
        for (JsonNode c : j.path("components")) {
            assertFalse(c.path("copyright").asText().isBlank(), c.path("name").asText());
            assertTrue(j.path("licenseTexts").has(c.path("license").asText()), c.path("name").asText() + " 的授權全文");
        }
    }
}
