package tw.edu.fcu.campus.agent;

import org.springframework.stereotype.Service;
import tw.edu.fcu.campus.agent.AgentModels.Need;
import tw.edu.fcu.campus.agent.AgentModels.NeedIn;
import tw.edu.fcu.campus.agent.CatalogService.Comp;
import tw.edu.fcu.campus.agent.CatalogService.Teacher;
import tw.edu.fcu.campus.common.ApiException;
import tw.edu.fcu.campus.common.Db;

import java.util.*;

import static tw.edu.fcu.campus.agent.AgentModels.round1;
import static tw.edu.fcu.campus.agent.AgentModels.round3;

/**
 * 教師 Agent（專長媒合）：學生需求 × 教師專長 × 研究方向 × 指導經驗 → 推薦教師、專長契合原因、待確認條件。
 *
 * 契合度 = 100 × (0.55 × E 專長 + 0.20 × G 指導經驗 + 0.15 × D 系所 + 0.10 × K 研究方向)
 *   E 專長     = Σ 權重 × 教師該技能的信心 ÷ Σ 權重（核心技能權重 2、輔助 1；教師技能由系所公開的專長文字對到 Skill ID）
 *   G 指導經驗 = 指導經歷提到這個競賽 1.0｜提到同類競賽 0.7｜有其他競賽指導經歷 0.4｜沒有紀錄 0
 *   D 系所     = 與學生同系 1.0｜同學院 0.6｜其他 0.3（跨系指導可行，但要另外確認）
 *   K 研究方向 = 專長與研究方向文字中，提到幾項需求技能（名稱或別名）
 * 至少一項需求技能相符（E > 0）才會推薦。教師不是平台使用者：平台只給建議與待確認清單，由學生自己聯絡。
 *
 * 「找老師」頁（{@link #ranking}）用同一個公式，但不丟掉專長不相符的老師：全部老師排成完整的優先順序。
 *   有比賽：先排專長相符（E > 0）的，依契合度由高到低；再排其他老師，依剩下三項（G、D、K）由高到低。
 *           同分時依 同系 → 同學院 → 其他學院，再依系所名稱、姓名，順序固定。
 *   沒有比賽：同系 → 同學院 → 其他學院；同一層裡有競賽指導經歷的在前，再依系所名稱、姓名。
 *   這個清單不回傳分數與名次：順序代表「和這場比賽需要的技能相符的程度」，不是對老師的評價。
 */
@Service
public class TeacherAgent {
    private final Db db;
    private final CatalogService catalog;

    public TeacherAgent(Db db, CatalogService catalog) { this.db = db; this.catalog = catalog; }

    public record Req(Integer competitionId, Integer caseId, List<NeedIn> skills, String topic, Integer limit) {}

    // i18n:off 用關鍵字判斷比賽類別：比對用的字
    private static final Map<String, List<String>> CATEGORY_WORDS = Map.ofEntries(
            Map.entry("資訊應用", List.of("資訊", "軟體", "App", "系統", "應用", "創新")), Map.entry("AI 與資料", List.of("AI", "人工智慧", "資料", "機器學習", "深度學習", "數據")),
            Map.entry("程式設計", List.of("程式", "ICPC", "演算法", "CPE")), Map.entry("資安", List.of("資安", "資訊安全", "CTF", "金盾")),
            Map.entry("創新創業", List.of("創新", "創業", "創意")), Map.entry("商管企劃", List.of("企劃", "行銷", "商業", "個案", "管理")),
            Map.entry("設計", List.of("設計")), Map.entry("工程實作", List.of("專題", "實作", "機器人", "創客", "自走車", "工程")),
            Map.entry("土木建築", List.of("土木", "建築", "結構", "橋", "營建")), Map.entry("語文", List.of("英語", "英文", "日語", "演講", "寫作")),
            Map.entry("跨域", List.of("跨域", "跨領域", "永續", "創新")));
    // i18n:on

    public record Score(double fit, double e, double g, double d, double k, List<Need> matched, List<Need> missing, String coachingHit) {}

    /**
     * 純函式：一位教師對一組需求的契合度。
     * aliases：skillId → 名稱與別名（用來在研究方向文字裡找關鍵字）；compNames：競賽名稱與簡稱；category：競賽分類。
     */
    public static Score score(Teacher t, List<Need> needs, Map<Integer, List<String>> aliases, String studentDept, String studentCollege,
                              List<String> compNames, String category, List<String> topicWords) {
        double wsum = 0, esum = 0;
        List<Need> matched = new ArrayList<>(), missing = new ArrayList<>();
        String text = (nz(t.expertise()) + " " + nz(t.research())).toLowerCase();
        int kHits = 0, kTotal = 0;
        for (Need n : needs) {
            Double conf = t.skills().get(n.skillId());
            wsum += n.weight();
            if (conf != null) { esum += n.weight() * conf; matched.add(n); } else missing.add(n);
            kTotal++;
            for (String a : aliases.getOrDefault(n.skillId(), List.of(n.name())))
                if (a.length() >= 2 && text.contains(a.toLowerCase())) { kHits++; break; }
        }
        for (String wd : topicWords) { kTotal++; if (wd.length() >= 2 && text.contains(wd.toLowerCase())) kHits++; }
        double e = wsum == 0 ? 0 : esum / wsum;
        double k = kTotal == 0 ? 0 : (double) kHits / kTotal;

        String coaching = nz(t.coaching());
        double g = 0; String hit = null;
        if (!coaching.isBlank()) {
            g = 0.4; hit = "有競賽指導經歷";
            for (String wd : CATEGORY_WORDS.getOrDefault(nz(category), List.of()))
                if (coaching.toLowerCase().contains(wd.toLowerCase())) { g = 0.7; hit = "指導過同類競賽（" + wd + "）"; break; }
            for (String name : compNames)
                if (name != null && name.length() >= 3 && coaching.toLowerCase().contains(name.toLowerCase())) { g = 1.0; hit = "指導過這個競賽（" + name + "）"; break; }
        }
        double d = t.department() != null && t.department().equals(studentDept) ? 1.0 : t.college() != null && t.college().equals(studentCollege) ? 0.6 : 0.3;
        double fit = 100 * (0.55 * e + 0.20 * g + 0.15 * d + 0.10 * k);
        return new Score(round1(fit), round3(e), round3(g), round3(d), round3(k), matched, missing, hit);
    }

    private static String nz(String s) { return s == null ? "" : s; }
    private static String excerpt(String s, int n) { s = nz(s).trim(); return s.length() <= n ? s : s.substring(0, n) + "…"; }

    public Map<String, Object> recommend(int uid, Req req) {
        var me = db.required("""
                SELECT d.name dept, c.name college FROM users u JOIN departments d ON d.id = u.department_id JOIN colleges c ON c.id = d.college_id WHERE u.id = :u""", "找不到使用者", "u", uid);
        Comp comp = null;
        List<Need> needs;
        String title;
        if (req.competitionId() != null) { comp = catalog.competition(req.competitionId()); needs = comp.needs(); title = comp.display(); }
        else if (req.caseId() != null) {
            var c = db.required("SELECT title, competition_id FROM cases WHERE id = :c", "找不到案件", "c", req.caseId());
            needs = catalog.needsOfCase(req.caseId()); title = (String) c.get("title");
            if (c.get("competition_id") != null) comp = catalog.competition(Db.i(c.get("competition_id")));
        } else { needs = catalog.needs(req.skills()); title = req.topic() == null || req.topic().isBlank() ? "自訂需求" : req.topic().trim(); }
        List<String> topicWords = req.topic() == null ? List.of() : Arrays.stream(req.topic().split("[\\s,，、;；]+")).filter(x -> x.length() >= 2).limit(8).toList();
        if (needs.isEmpty() && topicWords.isEmpty()) throw ApiException.badRequest("請指定競賽（competitionId）、案件（caseId）、需求技能（skills）或主題關鍵字（topic）");

        Map<Integer, List<String>> aliases = aliases();
        Map<Integer, Integer> load = new HashMap<>();
        for (var r : db.list("SELECT advisor_teacher_id t, count(*) n FROM cases WHERE advisor_teacher_id IS NOT NULL AND status IN ('OPEN','FORMED','IN_PROGRESS','CLOSING') GROUP BY 1"))
            load.put(Db.i(r.get("t")), Db.i(r.get("n")));
        List<String> compNames = comp == null ? List.of() : Arrays.asList(comp.name(), comp.shortName());
        List<Teacher> all = catalog.teachers(true);
        List<Map<String, Object>> out = new ArrayList<>();
        for (Teacher t : all) {
            Score s = score(t, needs, aliases, (String) me.get("dept"), (String) me.get("college"), compNames, comp == null ? null : comp.category(), topicWords);
            if (needs.isEmpty() ? s.k() == 0 : s.e() == 0) continue;            // 沒有任何專長相符：不推薦
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("teacherId", t.id()); m.put("name", t.name()); m.put("title", t.title()); m.put("department", t.department()); m.put("college", t.college());
            m.put("fit", s.fit()); m.put("breakdown", Map.of("E", s.e(), "G", s.g(), "D", s.d(), "K", s.k()));
            m.put("matchedSkills", s.matched().stream().map(n -> Map.of("skillId", n.skillId(), "name", n.name(), "importance", n.importance(), "confidence", t.skills().get(n.skillId()))).toList());
            m.put("missingSkills", s.missing().stream().map(Need::name).toList());
            m.put("expertise", excerpt(t.expertise(), 160)); m.put("research", excerpt(t.research(), 200)); m.put("coaching", excerpt(t.coaching(), 200));
            m.put("profileUrl", t.profileUrl()); m.put("sourceUrl", t.sourceUrl()); m.put("crawledAt", t.crawledAt());
            int teams = load.getOrDefault(t.id(), 0);
            m.put("platformTeams", teams);

            List<String> why = new ArrayList<>();
            if (!s.matched().isEmpty()) why.add("專長涵蓋需求技能 " + s.matched().size() + "／" + needs.size() + "：" + String.join("、", s.matched().stream().map(n -> n.name() + (n.core() ? "［核心］" : "")).toList()));
            if (!nz(t.expertise()).isBlank()) why.add("系所網頁列出的專長：" + excerpt(t.expertise(), 60));
            if (s.coachingHit() != null) why.add(s.coachingHit() + "：" + excerpt(t.coaching(), 60));
            why.add(s.d() == 1.0 ? "與你同系（" + t.department() + "）" : s.d() == 0.6 ? "與你同學院（" + t.department() + "）" : "跨學院（" + nz(t.college()) + "・" + nz(t.department()) + "）");
            m.put("reasons", why);

            List<String> confirm = new ArrayList<>();
            confirm.add("老師本學期是否還能指導隊伍（平台沒有教師的時間與名額資料）");
            if (comp != null && Boolean.TRUE.equals(comp.advisorRequired())) confirm.add("這個競賽必須有指導老師，報名前要先取得老師同意" + (comp.deadline() == null ? "" : "（報名截止 " + comp.deadline() + "）"));
            if (s.d() < 1.0) confirm.add("跨系指導：確認老師是否願意指導外系學生，以及系上是否有相關規定");
            if (nz(t.coaching()).isBlank()) confirm.add("系所網頁沒有列出競賽指導經歷，需當面確認");
            if (!s.missing().isEmpty()) confirm.add("需求中的 " + String.join("、", s.missing().stream().map(Need::name).limit(3).toList()) + " 不在老師公開的專長內，可能需要第二位老師或自行補強");
            if (teams > 0) confirm.add("平台上已有 " + teams + " 個進行中的隊伍填這位老師為指導老師");
            confirm.add("資料來自系所公開網頁" + (t.crawledAt() == null ? "" : "（擷取日 " + t.crawledAt() + "）") + "，請以老師本人說明為準");
            m.put("toConfirm", confirm);
            out.add(m);
        }
        out.sort(Comparator.<Map<String, Object>>comparingDouble(m -> -(double) m.get("fit")).thenComparingInt(m -> (int) m.get("platformTeams")));
        int limit = req.limit() == null ? 5 : Math.max(1, Math.min(req.limit(), 30));
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("agent", "TEACHER");
        Map<String, Object> ctx = new LinkedHashMap<>();
        ctx.put("title", title); ctx.put("competitionId", comp == null ? null : comp.id()); ctx.put("advisorRequired", comp == null ? null : comp.advisorRequired());
        res.put("context", ctx);
        res.put("needs", needs.stream().map(n -> Map.of("skillId", n.skillId(), "name", n.name(), "importance", n.importance())).toList());
        res.put("teachers", out.subList(0, Math.min(limit, out.size())));
        res.put("totalMatched", out.size());
        res.put("trace", List.of(
                "學生需求：「" + title + "」" + needs.size() + " 項技能" + (topicWords.isEmpty() ? "" : "＋關鍵字 " + String.join("、", topicWords)),
                "教師資料庫 " + all.size() + " 位（系所公開網頁）→ 至少一項專長相符 " + out.size() + " 位",
                "契合度 = 55% 專長 + 20% 指導經驗 + 15% 系所 + 10% 研究方向",
                "回傳前 " + Math.min(limit, out.size()) + " 位，各附專長契合原因與待確認條件"));
        return res;
    }

    /** skillId → 名稱與別名（在專長與研究方向的文字裡找關鍵字用） */
    private Map<Integer, List<String>> aliases() {
        Map<Integer, List<String>> aliases = new HashMap<>();
        for (var r : db.list("SELECT id, name, aliases FROM skills")) {
            List<String> a = new ArrayList<>(List.of((String) r.get("name")));
            for (String x : nz((String) r.get("aliases")).split(",")) if (!x.isBlank()) a.add(x.trim());
            aliases.put(Db.i(r.get("id")), a);
        }
        return aliases;
    }

    // ---------------------------------------------------------------------------------------------------------------
    // 找老師頁：全部老師的完整優先順序
    // ---------------------------------------------------------------------------------------------------------------

    /** 排好順序的一位老師與他的各項分數（分數只在伺服器內用來排序，不回傳給畫面） */
    public record Ranked(Teacher t, Score s) {
        public boolean matched() { return s.e() > 0; }
    }

    /**
     * 純函式：把全部老師排成完整的優先順序。needs 為空表示沒有比賽脈絡，改用「我的系所優先」。
     * 每一層的同分都有固定的下一個依據，最後用教師編號收尾，所以同一組輸入的順序永遠一樣（分頁才不會漏人或重複）。
     */
    public static List<Ranked> rankAll(List<Teacher> all, List<Need> needs, Map<Integer, List<String>> aliases, String studentDept, String studentCollege,
                                       List<String> compNames, String category) {
        List<Ranked> out = new ArrayList<>(all.size());
        for (Teacher t : all) out.add(new Ranked(t, score(t, needs, aliases, studentDept, studentCollege, compNames, category, List.of())));
        Comparator<Ranked> byName = Comparator.<Ranked, String>comparing(r -> nz(r.t().department())).thenComparing(r -> nz(r.t().name())).thenComparingInt(r -> r.t().id());
        Comparator<Ranked> nearFirst = Comparator.comparingDouble(r -> -r.s().d());            // 同系 1.0 → 同學院 0.6 → 其他 0.3
        if (needs.isEmpty())
            out.sort(nearFirst.thenComparingInt(r -> nz(r.t().coaching()).isBlank() ? 1 : 0).thenComparing(byName));
        else
            out.sort(Comparator.<Ranked>comparingInt(r -> r.matched() ? 0 : 1).thenComparingDouble(r -> -r.s().fit()).thenComparing(nearFirst).thenComparing(byName));
        return out;
    }

    /**
     * 找老師頁：全部（未下架的）老師依優先順序完整排列，可用關鍵字與系所篩選，分頁回傳。
     * comp 為空時用「我的系所優先」。回傳的每一筆沒有分數也沒有名次。
     */
    public Map<String, Object> ranking(int uid, Comp comp, String q, Integer departmentId, Integer page, Integer size) {
        var me = db.required("SELECT d.name dept, c.name college FROM users u JOIN departments d ON d.id = u.department_id JOIN colleges c ON c.id = d.college_id WHERE u.id = :u",
                "找不到使用者", "u", uid);
        List<Need> needs = comp == null ? List.<Need>of() : comp.needs();
        List<Teacher> all = catalog.teachers(true);
        List<Ranked> ranked = rankAll(all, needs, needs.isEmpty() ? Map.of() : aliases(), (String) me.get("dept"), (String) me.get("college"),
                comp == null ? List.of() : Arrays.asList(comp.name(), comp.shortName()), comp == null ? null : comp.category());

        String kw = q == null || q.isBlank() ? null : q.trim().toLowerCase();
        List<Ranked> hit = ranked.stream()
                .filter(r -> departmentId == null || departmentId.equals(r.t().departmentId()))
                .filter(r -> kw == null || (nz(r.t().name()) + " " + nz(r.t().department()) + " " + nz(r.t().college()) + " " + nz(r.t().expertise()) + " " + nz(r.t().research())
                        + " " + String.join(" ", r.t().skillNames().values())).toLowerCase().contains(kw))
                .toList();
        int sz = size == null ? 20 : Math.max(1, Math.min(size, 50)), pages = Math.max(1, (hit.size() + sz - 1) / sz);
        int pg = page == null ? 1 : Math.max(1, Math.min(page, pages)), from = Math.min((pg - 1) * sz, hit.size()), to = Math.min(from + sz, hit.size());

        List<Map<String, Object>> items = new ArrayList<>();
        for (Ranked r : hit.subList(from, to)) {
            Teacher t = r.t(); Score s = r.s();
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("teacherId", t.id()); m.put("name", t.name()); m.put("title", t.title()); m.put("departmentId", t.departmentId()); m.put("department", t.department()); m.put("college", t.college());
            m.put("expertise", excerpt(t.expertise(), 120));
            m.put("matched", s.matched().stream().map(n -> Map.of("skillId", n.skillId(), "name", n.name(), "core", n.core())).toList());
            m.put("relation", s.d() == 1.0 ? "SAME_DEPT" : s.d() == 0.6 ? "SAME_COLLEGE" : "OTHER");
            m.put("coachingHit", s.coachingHit());                                  // 例：「指導過同類競賽（創新）」；沒有指導經歷的紀錄時是 null
            m.put("coaching", nz(t.coaching()).isBlank() ? null : excerpt(t.coaching(), 90));
            m.put("profileUrl", t.profileUrl() == null || t.profileUrl().isBlank() ? t.sourceUrl() : t.profileUrl());
            m.put("section", needs.isEmpty() ? "ALL" : r.matched() ? "MATCHED" : "OTHER");
            items.add(m);
        }

        Map<String, int[]> perDept = new TreeMap<>();                                // 系所名稱 → [系所編號, 人數]
        for (Teacher t : all) if (t.departmentId() != null) perDept.computeIfAbsent(nz(t.department()), k -> new int[]{t.departmentId(), 0})[1]++;
        Map<String, Object> basis = new LinkedHashMap<>();
        basis.put("type", comp == null ? "DEPARTMENT" : "COMPETITION");
        basis.put("competitionId", comp == null ? null : comp.id()); basis.put("competitionName", comp == null ? null : comp.display());
        basis.put("department", me.get("dept")); basis.put("college", me.get("college"));

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("basis", basis);
        res.put("needs", needs.stream().map(n -> Map.of("skillId", n.skillId(), "name", n.name(), "core", n.core())).toList());
        res.put("total", all.size());                                                // 全部老師
        res.put("matchedTotal", (int) ranked.stream().filter(Ranked::matched).count());          // 其中專長相符的（沒有比賽時是 0）
        res.put("filtered", hit.size());                                             // 套用搜尋與系所之後
        res.put("matchedFiltered", (int) hit.stream().filter(Ranked::matched).count());
        res.put("page", pg); res.put("size", sz); res.put("pages", pages); res.put("from", hit.isEmpty() ? 0 : from + 1); res.put("to", to);
        res.put("items", items);
        res.put("departments", perDept.entrySet().stream().map(e -> Map.of("id", e.getValue()[0], "name", e.getKey(), "count", e.getValue()[1])).toList());
        res.put("crawledAt", all.stream().map(Teacher::crawledAt).filter(Objects::nonNull).max(Comparator.naturalOrder()).orElse(null));
        return res;
    }
}
