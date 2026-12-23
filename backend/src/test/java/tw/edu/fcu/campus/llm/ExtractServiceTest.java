package tw.edu.fcu.campus.llm;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.mockito.ArgumentCaptor;
import tw.edu.fcu.campus.common.Db;
import tw.edu.fcu.campus.config.DemoClock;
import tw.edu.fcu.campus.notify.NotificationService;
import tw.edu.fcu.campus.profile.SkillProfileService;

import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.stream.Collectors;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.contains;
import static org.mockito.Mockito.*;

/** 課綱對照技能：向學校網站取回課綱的那條路（端到端測試不連學校網站，走不到），以及要查哪幾個學期 */
class ExtractServiceTest {
    private static final ZoneId TAIPEI = ZoneId.of("Asia/Taipei");
    private final Db db = mock(Db.class);
    private final DemoClock clock = mock(DemoClock.class);
    private final ClaudeClient claude = mock(ClaudeClient.class);
    private final SyllabusClient syllabus = mock(SyllabusClient.class);
    private final SkillProfileService profile = mock(SkillProfileService.class);
    private final NotificationService notify = mock(NotificationService.class);
    private final ExtractService service = new ExtractService(db, clock, claude, syllabus, profile, null, notify);

    private static Map<String, Object> skill(int id, String name, String aliases) { return Map.of("id", id, "name", name, "description", "說明", "aliases", aliases); }
    private void today(String day) { when(clock.getZone()).thenReturn(TAIPEI); when(clock.instant()).thenReturn(LocalDate.parse(day).atTime(12, 0).atZone(TAIPEI).toInstant()); }

    @BeforeEach void base() {
        today("2026-12-01");
        Map<String, Object> course = new HashMap<>(); course.put("id", 9); course.put("name", "資料處理"); course.put("code", "ICE205"); course.put("dept", "資訊工程學系");
        when(db.required(anyString(), anyString(), any(Object[].class))).thenReturn(course);
        when(db.list(contains("FROM skills"))).thenReturn(List.of(skill(1, "Python", "py, "), skill(2, "資料庫設計", "SQL"), skill(3, "簡報設計", ""), skill(4, "R", "R")));
        when(profile.param(anyString(), anyInt())).thenAnswer(i -> i.getArgument(1));
        when(db.one(anyString(), any(Object[].class))).thenReturn(null);          // 還沒有存過這門課的課綱
        when(syllabus.enabled()).thenReturn(true);
    }
    private void fetched(String text) { when(syllabus.fetch(any(), any(), any())).thenReturn(Optional.of(new SyllabusClient.Syllabus("資料處理", "ICE205", "資訊二甲", 115, 1, "https://syllabus.example/1", text))); }

    /** 某一種 INSERT 的參數（名稱 → 值） */
    private List<Map<String, Object>> inserts(String table) {
        ArgumentCaptor<Object[]> kv = ArgumentCaptor.forClass(Object[].class);
        verify(db, atLeast(0)).exec(contains("INSERT INTO " + table), kv.capture());
        return kv.getAllValues().stream().map(a -> { Map<String, Object> m = new HashMap<>(); for (int i = 0; i < a.length; i += 2) m.put((String) a[i], a[i + 1]); return m; }).toList();
    }

    @Test
    @SuppressWarnings("unchecked")
    void aFetchedSyllabusIsKeptWithItsSourceAndUsedForTheMapping() {
        fetched("【課程描述】用 Python 處理資料，Python 語法。SQL 一次。\n【核心能力】簡報設計 簡報設計 簡報設計");
        Map<String, Object> out = service.mapCourse(9, 7);
        assertEquals("FETCHED", ((Map<String, Object>) out.get("syllabus")).get("origin")); assertEquals("https://syllabus.example/1", ((Map<String, Object>) out.get("syllabus")).get("sourceUrl"));
        Map<String, Object> row = inserts("course_syllabus").get(0);
        assertEquals("資料處理", row.get("n")); assertEquals("資訊工程學系", row.get("d")); assertEquals(115, row.get("y")); assertEquals("https://syllabus.example/1", row.get("u"));
        List<Map<String, Object>> maps = inserts("course_skill_map");
        assertEquals(1, maps.size(), "只提到一次的 SQL、制式的核心能力都不算");
        assertEquals(1, maps.get(0).get("s")); assertEquals(0.5, maps.get(0).get("cf")); assertEquals(false, maps.get(0).get("a"));      // 出現兩次：0.4 + 0.05 × 2；關鍵字的結果一律待核准
        verify(notify).notify(eqInt(7), anyString(), anyString(), contains("依課綱對照；待管理員核准：Python"), anyString());
        verify(profile, never()).rebuildForCourse(anyInt());
    }
    private static int eqInt(int v) { return org.mockito.ArgumentMatchers.eq(v); }

    @Test
    @SuppressWarnings("unchecked")
    void whenTheSchoolSiteHasNothingOnlyTheNameIsUsed() {
        when(syllabus.fetch(any(), any(), any())).thenReturn(Optional.empty());
        Map<String, Object> out = service.mapCourse(9, null);
        assertEquals(Map.of("origin", "NONE", "sourceUrl", "", "length", 0), out.get("syllabus")); assertEquals(List.of(), out.get("added"));
        assertTrue(inserts("course_syllabus").isEmpty()); verify(notify, never()).notify(anyInt(), anyString(), anyString(), anyString(), anyString());
    }

    @Test
    void theSchoolSiteIsNotAskedWhenFetchingIsOffOrTheSyllabusIsAlreadyHere() {
        when(syllabus.enabled()).thenReturn(false); service.mapCourse(9, null);
        when(syllabus.enabled()).thenReturn(true); when(db.one(contains("FROM course_syllabus"), any(Object[].class))).thenReturn(Map.of("text", "課綱", "source_url", "https://syllabus.example/2")); service.mapCourse(9, null);
        verify(syllabus, never()).fetch(any(), any(), any());
    }

    @Test
    void aFailingModelFallsBackToKeywords() {
        fetched("Python Python Python"); when(claude.enabled()).thenReturn(true); when(claude.structured(any(), any(), any(), any(), any(), any(), anyInt())).thenThrow(new ClaudeClient.LlmException(529, "overloaded_error", "忙"));
        Map<String, Object> out = service.mapCourse(9, null);
        assertEquals("overloaded_error", out.get("llmError")); assertEquals("RULE", out.get("mode")); assertEquals(1, inserts("course_skill_map").size());
    }

    @ParameterizedTest(name = "{0} → {1}")
    @CsvSource({"2027-01-31,115-1 114-2 114-1", "2027-02-01,115-2 115-1 114-2", "2027-07-31,115-2 115-1 114-2", "2027-08-01,116-1 115-2 115-1", "2026-12-31,115-1 114-2 114-1"})
    void termsToTry(String day, String expected) {
        today(day);
        assertEquals(expected, service.terms().stream().map(t -> Arrays.stream(t).mapToObj(String::valueOf).collect(Collectors.joining("-"))).collect(Collectors.joining(" ")));
    }
}
