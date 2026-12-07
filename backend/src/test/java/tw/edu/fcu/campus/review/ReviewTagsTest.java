package tw.edu.fcu.campus.review;

import org.junit.jupiter.api.Test;

import java.util.Arrays;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/** 互評標籤的規則（FR-17）：最多 3 個、只收固定的六個選項、舊制評分的換算、排序用的分數 */
class ReviewTagsTest {
    @Test
    void normalizeRemovesDuplicatesAndKeepsFixedOrder() {
        assertEquals(List.of("PROACTIVE", "RELIABLE"), ReviewTags.normalize(List.of("RELIABLE", "PROACTIVE", "RELIABLE")));
        assertEquals(List.of(), ReviewTags.normalize(null));
        assertEquals(List.of(), ReviewTags.normalize(List.of()));                                   // 一個都不選也可以
    }

    @Test
    void normalizeRejectsUnknownOrTooMany() {
        assertThrows(IllegalArgumentException.class, () -> ReviewTags.normalize(List.of("GENIUS")));
        assertThrows(IllegalArgumentException.class, () -> ReviewTags.normalize(Arrays.asList("RELIABLE", null)));
        assertThrows(IllegalArgumentException.class, () -> ReviewTags.normalize(List.of("HELPFUL", "PROACTIVE", "COMMUNICATIVE", "RELIABLE")));
    }

    @Test
    void legacyRatingsMapToTagsWithTheMigrationRule() {
        assertEquals(List.of("COMMUNICATIVE", "RELIABLE", "TEAMWORK"), ReviewTags.fromRatings(5, 4, 4));
        assertEquals(List.of("RELIABLE"), ReviewTags.fromRatings(3, 5, 3));
        assertEquals(List.of(), ReviewTags.fromRatings(3, 3, 3));
    }

    @Test
    void viewSortsByCountThenFixedOrder() {
        var v = ReviewTags.view(Map.of("TEAMWORK", 2, "HELPFUL", 2, "RELIABLE", 5, "UNKNOWN", 9));
        assertEquals(List.of("準時可靠", "熱心助人", "團隊合作"), v.stream().map(m -> m.get("label")).toList());
        assertEquals(5, v.get(0).get("count"));
    }

    @Test
    void peerScoreIsAverageTagsOverThree() {
        assertEquals(0.0, ReviewTags.peerScore(0));
        assertEquals(0.5, ReviewTags.peerScore(1.5));
        assertEquals(1.0, ReviewTags.peerScore(3));
        assertEquals(1.0, ReviewTags.peerScore(4));                                                  // 不會超過 1
    }
}
