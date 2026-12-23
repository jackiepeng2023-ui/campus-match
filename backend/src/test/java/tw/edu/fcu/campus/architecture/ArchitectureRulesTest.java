package tw.edu.fcu.campus.architecture;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.regex.Pattern;
import java.util.stream.Stream;

import static org.junit.jupiter.api.Assertions.*;

/** 架構文件第 5.3 節的相依規則，直接掃描原始碼。規則 5 靠程式檢視；規則 2、6 目前不完全成立，列在測試總結報告的技術債。 */
@DisplayName("架構規則")
class ArchitectureRulesTest {
    private static final Path MAIN = Path.of("src/main/java/tw/edu/fcu/campus");
    private static final Pattern CHAT_TABLES = Pattern.compile("\\b(conversations|conversation_members|message_reports)\\b|\\b(FROM|JOIN|INTO|UPDATE)\\s+messages\\b");

    @Test
    @DisplayName("規則 1：common 不相依任何業務模組")
    void commonDependsOnNothing() {
        assertEquals(List.of(), linesMatching("common", Pattern.compile("^import (static )?tw\\.edu\\.fcu\\.campus\\.(?!common\\.)")));
    }

    @ParameterizedTest(name = "規則 3：{0} 不相依對話模組，也不直接讀對話的資料表")
    @ValueSource(strings = {"assistant", "llm", "growth", "agent"})
    void aiNeverReadsConversations(String module) {
        assertEquals(List.of(), linesMatching(module, Pattern.compile("^import (static )?tw\\.edu\\.fcu\\.campus\\.chat\\.")));
        assertEquals(List.of(), linesMatching(module, CHAT_TABLES));
    }

    @Test
    @DisplayName("規則 4：排序引擎是純 Java，不相依 Spring 與資料庫")
    void rankingEngineIsPlainJava() throws IOException {
        List<String> imports = Files.readAllLines(MAIN.resolve("ranking/RankingEngine.java")).stream().filter(l -> l.startsWith("import ")).toList();
        assertFalse(imports.isEmpty());
        assertTrue(imports.stream().allMatch(l -> l.startsWith("import java.")), imports.toString());
    }

    @Test
    @DisplayName("對照組：對話模組自己一定會被掃到（證明掃描的規則有效）")
    void scannerActuallyFindsThings() {
        assertFalse(linesMatching("chat", CHAT_TABLES).isEmpty());
    }

    private static List<String> linesMatching(String module, Pattern p) {
        try (Stream<Path> files = Files.walk(MAIN.resolve(module))) {
            return files.filter(f -> f.toString().endsWith(".java")).flatMap(f -> read(f).stream().filter(l -> p.matcher(l).find()).map(l -> f.getFileName() + "：" + l.strip())).toList();
        } catch (IOException e) { throw new java.io.UncheckedIOException(e); }
    }

    private static List<String> read(Path f) {
        try { return Files.readAllLines(f); } catch (IOException e) { throw new java.io.UncheckedIOException(e); }
    }
}
