package tw.edu.fcu.campus.growth;

import org.junit.jupiter.api.Test;

import java.util.List;

import static org.junit.jupiter.api.Assertions.*;

/** 成長建議「請 AI 回答」送出前的遮蔽：目標與問題是本人自己打的字，認得的姓名與聯絡方式要先換成代號（D32、D103） */
class GrowthAdviceMaskerTest {
    private static GrowthAdviceService.Masker masker() {
        return GrowthAdviceService.Masker.of("江筱涵", "D1300101", "student001@example.edu", List.of("林柏宇", "陳怡君", "陳怡"));
    }

    @Test
    void ownNameStudentNumberAndEmailAreReplaced() {
        var k = masker();
        assertEquals("我是[本人]（[已遮蔽]），信箱 [已遮蔽]", k.apply("我是江筱涵（d1300101），信箱 Student001@Example.edu"));
        assertEquals(3, k.count);
    }

    @Test
    void classmatesAreNumberedByFirstAppearanceAndKeepTheirAliasAcrossFields() {
        var k = masker();
        assertEquals("想和[同學1]再合作", k.apply("想和陳怡君再合作"));                 // 名單裡排第二，但先出現，所以是 1 號
        assertEquals("[同學2]和[同學1]誰適合當隊長？", k.apply("林柏宇和陳怡君誰適合當隊長？"));
        assertEquals(3, k.count);
    }

    @Test
    void longerNamesAreReplacedBeforeShorterOnes() {
        var k = masker();
        String out = k.apply("陳怡君和陳怡是不同的人");
        assertFalse(out.contains("君"), out);                                          // 「陳怡」不能把「陳怡君」切成「[同學]君」
        assertEquals("[同學1]和[同學2]是不同的人", out);
    }

    @Test
    void anyEmailPhoneOrStudentNumberShapedTextIsMasked() {
        var k = masker();
        assertEquals("聯絡 [已遮蔽] 或 [已遮蔽]、[已遮蔽]；學號 [已遮蔽]", k.apply("聯絡 someone@mail.example.org 或 0912-345-678、0987654321；學號 M12345678"));
        assertEquals(4, k.count);
    }

    @Test
    void ordinaryTextIsLeftAlone() {
        var k = masker();
        String text = "想在 2027 年前考到 TOEIC 850 分，並學會 Python 3 與 C++";
        assertEquals(text, k.apply(text));
        assertEquals(0, k.count);
    }

    @Test
    void emptyOrSingleCharacterNamesAreIgnored() {
        var k = GrowthAdviceService.Masker.of(" ", null, "", java.util.Arrays.asList("王", null, ""));
        assertEquals("王老師說可以", k.apply("王老師說可以"));
        assertEquals(0, k.count);
    }
}
