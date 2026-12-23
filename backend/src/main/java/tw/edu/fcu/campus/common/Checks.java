package tw.edu.fcu.campus.common;

import java.util.Arrays;

/** 輸入檢查的小工具 */
public final class Checks {
    private Checks() {}

    /**
     * 值是不是清單裡的其中一個；沒給（null）算不是。
     * 不能直接寫 Set.of(…).contains(值)：值是 null 時它會丟出 NullPointerException，使用者看到的是「系統發生錯誤」，不是「請選學制」（缺陷報告 DEF-005）。
     */
    public static boolean oneOf(String value, String... allowed) { return value != null && Arrays.asList(allowed).contains(value); }
}
