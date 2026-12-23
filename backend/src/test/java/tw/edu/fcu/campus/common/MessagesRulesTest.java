package tw.edu.fcu.campus.common;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import static org.junit.jupiter.api.Assertions.*;

/** 中文換英文的每一條規則（D114），用一份小字典看；真正的字典在 MessagesTest */
class MessagesRulesTest {
    private static final Messages M = new Messages("""
            {"中階":"Intermediate","初階":"Beginner","企劃":"Planning","設計":"Design","申請已收回":"Withdrawn","學士":"Bachelor",
             "「{0}」邀請你":"{0} invited you","還差 {0}":"Still need {0}","{0}在 {1} 之前":"{0} before {1}","{1}／{0} 名":"{0} of {1}","剩 {0} 天":"{0} {0|day|days} left","{0}，{1}":"太短的句型","# {0} 註解用":"不該用到",
             "技能：{0}":"Skills: {0}","回覆：{0}":"Reply: {0}"}""");

    @ParameterizedTest(name = "{0} → {1}")
    @CsvSource(delimiter = '；', value = {
            "申請已收回；Withdrawn", "「創業一號」邀請你；創業一號 invited you", "剩 1 天；1 day left", "剩 3 天；3 days left", "中階 1；Intermediate 1", "中階 企劃；Intermediate Planning", "中階 不認得；中階 不認得",
            "企劃、設計；Planning, Design", "企劃、不認得；企劃、不認得", "企劃、A、中階 2；Planning, A, Intermediate 2", "企劃 · 設計；Planning · Design", "企劃｜設計；Planning | Design", "企劃 · 2 人 · 不認得；Planning · 2 人 · 不認得",
            "不認得 · 也不認得；不認得 · 也不認得", "企劃、設計 · 中階 1；Planning, Design · Intermediate 1", "還差 企劃、設計；Still need Planning, Design", "還差 企劃、陌生；Still need Planning, 陌生", "還差 A、B；Still need A、B",
            "還差 小明（中階・學士）；Still need 小明 (Intermediate · Bachelor)", "還差 小明（陌生・也是）；Still need 小明（陌生・也是）", "還差 （甲；還差 （甲", "還差 甲）；還差 甲）", "還差 ；還差 ", "技能：還差 中階；Skills: Still need Intermediate"})
    void shows(String zh, String expected) {
        assertEquals(expected, M.show(zh));
    }

    @Test
    void linesAreTranslatedOneByOneAndSpacingIsKept() {
        assertEquals("Withdrawn\n\nHello\n陌生的一行\n  Planning", M.show("申請已收回\n\nHello\n陌生的一行\n  企劃"));
        assertEquals("  Withdrawn \n", M.show("  申請已收回 \n"));
        assertEquals("陌生\n也陌生", M.show("陌生\n也陌生"));
    }

    @Test
    void veryLongTextIsLeftAlone() {
        String s = "申請已收回" + " ".repeat(1195), t = s + " ";
        assertEquals("Withdrawn", M.show(s).strip()); assertEquals(t, M.show(t));                    // 1200 個字換，1201 個字不換
        String many = "企劃" + "、企劃".repeat(66), more = many + "、設計";                          // 200 個字以內才拆
        assertEquals(200, many.length()); assertTrue(M.show(many).startsWith("Planning, Planning")); assertEquals(more, M.show(more));
    }

    @Test
    void nestingStopsAtAFixedDepth() {
        String s = "企劃"; for (int i = 0; i < 6; i++) s = "回覆：" + s;
        assertEquals("Reply: Reply: Reply: Reply: 回覆: 回覆: Planning", M.show(s));                       // 句型最多套四層，再裡面的只換字典裡有的詞
    }

    @Test
    void parametersMayComeInAnyOrderAndMissingOnesAreBlank() {
        assertEquals("2 of 5", M.show("5／2 名"));
        assertEquals("A  left", Messages.fill("A {0} left")); assertEquals("x many", Messages.fill("x {0|one|many}", "不是數字")); assertEquals("$1", Messages.fill("{0}", "$1"));
        assertEquals("Skills: 3", M.fmt("技能：{0}", 3)); assertEquals("沒有這句 3", M.fmt("沒有這句 {0}", 3));
        assertTrue(M.json().startsWith("{")); assertEquals(15, M.size());
    }

    @Test
    void aBrokenDictionaryStopsTheStart() { assertThrows(java.io.UncheckedIOException.class, () -> new Messages("{壞")); }
}
