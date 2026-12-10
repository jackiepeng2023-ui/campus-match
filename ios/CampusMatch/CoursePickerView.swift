import SwiftUI

/// 科目清單（CoursePicker.vue）：從正式科目表點選科目、填入分數（編輯履歷的「修課成績」裡）：系所（預設本系）× 學制 × 入學學年度 → 必修／選修／校共同・通識／搜尋全校
struct CoursePickerView: View {
    @EnvironmentObject var app: AppState
    let me: Me
    let saved: () -> Void
    @State private var departmentId = 0
    @State private var degree = "BACHELOR"
    @State private var entryYear = 0
    @State private var options: CourseOptions?
    @State private var tab = "REQUIRED"
    @State private var query = ""
    @State private var courses: [Course] = []
    @State private var scores: [Int: String] = [:]          // courseId → 輸入中的分數
    @State private var semesters: [Int: String] = [:]       // courseId → 學期（留空就照科目表的年級學期自動帶）
    @State private var pickedSkill: [Int: Int] = [:]        // courseId → 自填技能
    @State private var loading = false
    @State private var saving = false

    /// 填了分數、而且和原本不一樣（或補了技能）的科目
    private var changed: [Course] {
        courses.filter { c in
            guard let v = Int(score(c)), (0...100).contains(v) else { return false }
            return v != c.myScore || semester(c) != (c.mySemester ?? "") || pickedSkill[c.id] != nil
        }
    }
    private var hint: String {
        guard let o = options else { return "" }
        if o.years.isEmpty { return L("這個系所／學制尚無科目表，可用「搜尋全校」找科目，或請管理員補登") }
        if let mine = me.entryYear, !o.years.contains(mine), departmentId == me.departmentId {
            return F("你的入學學年度 {0} 尚無科目表，顯示最接近的 {1} 學年度；可切換其他年度", mine, o.nearestYear ?? 0)
        }
        return ""
    }
    private var summary: String {
        let names = changed.prefix(4).map { S($0.name) }.joined(separator: P("、")) + (changed.count > 4 ? "…" : "")
        return F("已填 {0} 筆未儲存{1}；分數只有你本人可見，自填的技能對照須經管理員核准後才計入排序", changed.count, changed.isEmpty ? "" : P("：") + names)
    }

    var body: some View {
        TableWrap { w in                                                                                  // .picker 整塊是 overflow-x: auto：表格比外框寬，連上面的選單一起左右捲
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 8) {                                                                      // .row：系所、學制、入學學年度、四個類別
                SelectBox(options: [], selection: $departmentId, groups: College.group(app.meta?.departments ?? []).map { c in (name: S(c.name), options: c.departments.map { (value: $0.id, label: S($0.name)) }) }, label: L("系所"))
                    .frame(width: 300)
                SelectBox(options: ["BACHELOR", "MASTER", "PHD"].map { (value: $0, label: L(Labels.degree[$0] ?? $0)) }, selection: $degree, label: L("學制")).frame(width: 110)
                SelectBox(options: (options?.years ?? []).map { (value: $0, label: F("{0} 學年度入學", $0)) }, selection: $entryYear, label: L("入學學年度")).frame(width: 150)
                Segment(options: CourseTabs.all.map { (value: $0.key, label: L($0.name)) }, selection: $tab, wraps: true)
            }
            if !hint.isEmpty { SubSmall(hint).mt(8) }
            if tab == "SEARCH" {
                HStack(spacing: 10) {
                    TextField("", text: $query, prompt: Placeholder(L("輸入科目名稱或課程編碼，搜尋全校四個年度的科目表（外系選修）"))).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).fieldBox()
                        .onSubmit { Task { await reload() } }
                    Button(L("搜尋")) { Task { await reload() } }.buttonStyle(.fomo(.white, small: true))
                }
                .mt(10)
            }
            if !loading && courses.isEmpty {
                SubSmall(L(tab == "SEARCH" ? "輸入關鍵字後按搜尋" : "此年度沒有這類科目（校共同必修與通識自 115 學年度起為全校共用清單；之前年度列在各系科目表內）")).mt(12).mb(10)
            }
            }
            .frame(width: w > 0 ? w : nil, alignment: .leading)
            if !courses.isEmpty {
                // 表頭寫的寬度：年級／學期 84（不換行）、學分 48、對應技能至少 120、學期 96、分數 84；手機上全部擠到最窄還是比外框寬
                CSSTable(columns: [.fixed(84), .auto, .fixed(48), .atLeast(120), .fixed(96), .fixed(84)], available: w) {
                    Th(L("年級／學期"), nowrap: true); Th(L("科目")); Th(L("學分")); Th(L("對應技能")); Th(L("學期")); Th(L("分數"))
                    TableRule(strong: true)
                    ForEach(courses) { c in
                        row(c)
                        TableRule()
                    }
                }
                .mt(10)
                FlowLayout(spacing: 10, between: true) {
                    SubSmall(summary)
                    Button(F("儲存 {0} 筆分數", changed.count)) { Task { await save() } }.buttonStyle(.fomo(.primary, small: true)).disabled(changed.isEmpty || saving)
                }
                .frame(width: w > 0 ? w : nil, alignment: .leading)
                .mt(10)
            }
        }
        }
        .block()
        .onChange(of: departmentId) { _, _ in Task { await reloadOptions() } }
        .onChange(of: degree) { _, _ in Task { await reloadOptions() } }
        .onChange(of: entryYear) { _, _ in Task { await reload() } }
        .onChange(of: tab) { _, _ in Task { await reload() } }
        .task {
            if app.meta == nil { app.meta = try? await app.api.get("/meta", as: Meta.self) }
            if departmentId == 0 { degree = me.degree; departmentId = me.departmentId }      // 改了系所會觸發載入
        }
    }

    /// 表格的一列（六格）：年級學期、科目（課程編碼、必修選修）、學分、對應技能（沒有對照的可以自己選）、學期、分數。填了分數的那一列是淺藍底
    @ViewBuilder private func row(_ c: Course) -> some View {
        let fill: Color = score(c).isEmpty ? .clear : Color(hex: 0xF3F9FF)
        FlowLayout(spacing: 0, lineSpacing: 0) {
            InlineText(c.gradeYear.map { F("{0}年", $0) + (c.term.map { " " + F("{0}學期", $0) } ?? "") } ?? "—", size: 13, color: Fomo.muted)
        }
        .td().tdFill(fill)
        VStack(alignment: .leading, spacing: 0) {
            FlowLayout(spacing: 0, lineSpacing: 0) {                                                      // 名稱、課程編碼、必修／選修的標籤（左邊留 6）、分組代號：都排在同一行，放不下換行
                InlineText(S(c.name) + " ")
                if let code = c.code, !code.isEmpty { InlineText(code, size: 13, color: Fomo.muted, line: 22.4) }
                Tag(text: L(Labels.requirement[c.requirement] ?? c.requirement), tone: c.requirement == "REQUIRED" ? .blue : c.requirement == "GENERAL" ? .purple : .cream).padding(.leading, 6)
                if let g = c.groupCode { InlineText(" " + F("（{0}）", g), size: 13, color: Fomo.muted, line: 22.4) }
            }
            if tab == "SEARCH" {
                FlowLayout(spacing: 0, lineSpacing: 0) {
                    InlineText(joined([c.department.map { S($0) } ?? L("校共同／通識"), F("{0} 學年度", c.entryYear ?? 0), Labels.degree[c.degree ?? ""].map { L($0) }], " · "), size: 13, color: Fomo.muted)
                }
            }
        }
        .td().tdFill(fill)
        Text(c.credits.map { $0.truncatingRemainder(dividingBy: 1) == 0 ? String(Int($0)) : String($0) } ?? "—").css(13, color: Fomo.muted).nowrap().td().tdFill(fill)
        VStack(alignment: .leading, spacing: 4) {
            if let s = c.skills { FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(S(s), size: 14, color: Fomo.muted) } }
            if let p = c.pendingSkills { FlowLayout(spacing: 0, lineSpacing: 0) { InlineText(F("（待核准：{0}）", S(p)), size: 14, color: Fomo.muted) } }
            if c.skills == nil {
                Menu {
                    Picker(L("這門課對應的技能"), selection: Binding(get: { pickedSkill[c.id] ?? 0 }, set: { pickedSkill[c.id] = $0 == 0 ? nil : $0 })) {
                        Text(L("尚無對照，自填技能…")).tag(0)
                        ForEach(app.meta?.skills ?? []) { s in Text(S(s.category) + P("｜") + S(s.name)).tag(s.id) }
                    }
                } label: {                                                                                // select：寬度跟著格子（width: 100%），字放不下就截掉
                    HStack(spacing: 4) {
                        Text(pickedName(c) ?? L("尚無對照，自填技能…")).font(.px(12)).foregroundStyle(Fomo.ink).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()                 // 放不下從右邊截掉，不加「…」（和瀏覽器的 select 一樣）
                        Ico(name: "down", size: 12).foregroundStyle(Fomo.ink)
                    }
                    .padding(.horizontal, 8 + Fomo.thin).frame(minWidth: 0, maxWidth: 170).frame(height: 44)
                    .background(Fomo.card).clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Fomo.lineStrong, lineWidth: Fomo.thin) }
                }
            }
        }
        .td().tdFill(fill)
        small(Binding(get: { semester(c) }, set: { semesters[c.id] = $0 }), placeholder: L("自動")).frame(minWidth: 76).td().tdFill(fill)
        small(Binding(get: { score(c) }, set: { scores[c.id] = $0.filter { $0.isASCII && $0.isNumber } }), placeholder: "—", number: true).frame(minWidth: 64).td().tdFill(fill)
    }
    /// 表格裡的小輸入框（padding 6 8、13px）
    private func small(_ text: Binding<String>, placeholder: String, number: Bool = false) -> some View {
        TextField("", text: text, prompt: Text(placeholder).font(.px(13)).foregroundColor(Fomo.hint))
            .font(.px(13)).foregroundStyle(Fomo.ink).tint(Fomo.orange).multilineTextAlignment(number ? .center : .leading)
            .keyboardType(number ? .numberPad : .numbersAndPunctuation).autocorrectionDisabled()
            .padding(.horizontal, 8 + Fomo.thin).frame(height: 44)
            .background(Fomo.card).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Fomo.lineStrong, lineWidth: Fomo.thin) }
    }
    private func score(_ c: Course) -> String { scores[c.id] ?? c.myScore.map { String($0) } ?? "" }
    /// 學期：填過的照填過的；沒填過就照科目表的年級學期推算（入學學年度＋年級－1，再接學期）
    private func semester(_ c: Course) -> String {
        if let s = semesters[c.id] { return s }
        if let s = c.mySemester, !s.isEmpty { return s }
        guard let gy = c.gradeYear else { return "" }
        return "\((me.entryYear ?? app.meta?.currentAcademicYear ?? 115) + gy - 1)-\(c.term ?? 1)"
    }

    /// 這門課自己選的技能（還沒選是 nil）
    private func pickedName(_ c: Course) -> String? {
        guard let id = pickedSkill[c.id], let s = app.meta?.skills.first(where: { $0.id == id }) else { return nil }
        return S(s.category) + P("｜") + S(s.name)
    }

    private func reloadOptions() async {
        guard departmentId > 0 else { return }
        options = try? await app.api.get("/courses/options?departmentId=\(departmentId)&degree=\(degree)", as: CourseOptions.self)
        let year = options?.nearestYear ?? 0
        if year != entryYear { entryYear = year } else { await reload() }       // 換了年度會觸發載入
    }

    private func reload() async {
        loading = true; defer { loading = false }
        scores = [:]; semesters = [:]; pickedSkill = [:]
        do {
            if tab == "SEARCH" {
                let q = query.trimmingCharacters(in: .whitespaces)
                courses = q.isEmpty ? [] : try await app.api.get("/courses" + APIClient.query(["q": q]), as: [Course].self)
            } else if entryYear > 0 {
                courses = try await app.api.get("/courses?departmentId=\(departmentId)&degree=\(degree)&entryYear=\(entryYear)&requirement=\(tab)", as: [Course].self)
            } else { courses = [] }
        } catch { app.fail(error); courses = [] }
    }

    private func save() async {
        saving = true; defer { saving = false }
        let n = changed.count
        let body = changed.map { c in GradeBody(courseId: c.id, score: Int(score(c)) ?? 0, semester: semester(c).isEmpty ? nil : semester(c), skillIds: pickedSkill[c.id].map { [$0] } ?? []) }
        let ok = await app.run { let me = try await app.api.put("/me/grades", body, as: Me.self); app.me = me }
        if ok { app.notify(F("已儲存 {0} 筆成績，技能已重新整理", n), .success); saved(); await reload() }
    }
}

/// 科目清單的四個類別
enum CourseTabs { static let all: [(key: String, name: String)] = [("REQUIRED", "必修"), ("ELECTIVE", "選修"), ("GENERAL", "校共同・通識"), ("SEARCH", "搜尋全校")] }
