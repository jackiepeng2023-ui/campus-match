import SwiftUI

/// 從正式科目表點選科目、填入分數（編輯履歷的「修課成績」裡）：系所（預設本系）× 學制 × 入學學年度 → 必修／選修／校共同・通識／搜尋全校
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
    @State private var pickedSkill: [Int: Int] = [:]        // courseId → 自填技能
    @State private var loading = false
    @State private var saving = false

    /// 填了分數、而且和原本不一樣（或補了技能）的科目
    private var changed: [Course] {
        courses.filter { c in
            guard let t = scores[c.id], let v = Int(t), (0...100).contains(v) else { return false }
            return v != c.myScore || pickedSkill[c.id] != nil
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
        VStack(alignment: .leading, spacing: 10) {
            Picker(L("系所"), selection: $departmentId) {
                ForEach(College.group(app.meta?.departments ?? [])) { c in Section(S(c.name)) { ForEach(c.departments) { d in Text(S(d.name)).tag(d.id) } } }
            }
            .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
            HStack(spacing: 10) {
                Picker(L("學制"), selection: $degree) { ForEach(["BACHELOR", "MASTER", "PHD"], id: \.self) { k in Text(L(Labels.degree[k] ?? k)).tag(k) } }
                    .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: options?.years.isEmpty == false ? 96 : .infinity, alignment: .leading).fieldBox()
                if let o = options, !o.years.isEmpty {
                    Picker(L("入學學年度"), selection: $entryYear) { ForEach(o.years, id: \.self) { y in Text(F("{0} 學年度入學", y)).tag(y) } }
                        .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
                }
            }
            FlowLayout(spacing: 8) {                         // 四個類別放不進一列的分段控制（字會被截掉），改成會換行的按鈕
                ForEach(CourseTabs.all, id: \.key) { t in FilterPill(text: L(t.name), on: tab == t.key) { tab = t.key } }
            }
            if !hint.isEmpty { Text(hint).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
            if tab == "SEARCH" {
                HStack(spacing: 8) {
                    TextField(L("輸入科目名稱或課程編碼，搜尋全校四個年度的科目表（外系選修）"), text: $query).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).fieldBox()
                        .onSubmit { Task { await reload() } }
                    Button(L("搜尋")) { Task { await reload() } }.buttonStyle(.fomo(.white, small: true))
                }
            }
            if loading { LoadingRow() }
            else if courses.isEmpty {
                Text(L(tab == "SEARCH" ? "輸入關鍵字後按搜尋" : "此年度沒有這類科目（校共同必修與通識自 115 學年度起為全校共用清單；之前年度列在各系科目表內）"))
                    .font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(courses) { c in
                Rectangle().fill(Fomo.line).frame(height: 1)
                row(c)
            }
            if !courses.isEmpty {
                Text(summary).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                Button(saving ? L("儲存中…") : F("儲存 {0} 筆分數", changed.count)) { Task { await save() } }
                    .buttonStyle(.fomo(.primary, small: true)).disabled(changed.isEmpty || saving)
            }
        }
        .padding(12).background(Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 14))
        .onChange(of: departmentId) { _, _ in Task { await reloadOptions() } }
        .onChange(of: degree) { _, _ in Task { await reloadOptions() } }
        .onChange(of: entryYear) { _, _ in Task { await reload() } }
        .onChange(of: tab) { _, _ in Task { await reload() } }
        .task {
            if app.meta == nil { app.meta = try? await app.api.get("/meta", as: Meta.self) }
            if departmentId == 0 { degree = me.degree; departmentId = me.departmentId }      // 改了系所會觸發載入
        }
    }

    @ViewBuilder private func row(_ c: Course) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(S(c.name)).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                    Tag(text: L(Labels.requirement[c.requirement] ?? c.requirement), tone: c.requirement == "REQUIRED" ? .blue : c.requirement == "GENERAL" ? .purple : .cream)
                }
                Text(detail(c)).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                if let s = c.skills { Text("→ " + S(s)).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
                if let p = c.pendingSkills { Text(F("（待核准：{0}）", S(p))).font(.caption).foregroundStyle(Fomo.faint) }
                if c.skills == nil {
                    Menu {
                        Picker(L("這門課對應的技能"), selection: Binding(get: { pickedSkill[c.id] ?? 0 }, set: { pickedSkill[c.id] = $0 == 0 ? nil : $0 })) {
                            Text(L("尚無對照，自填技能…")).tag(0)
                            ForEach(SkillGroups.of(app.meta?.skills ?? []), id: \.category) { g in
                                Section(S(g.category)) { ForEach(g.items) { s in Text(S(s.name)).tag(s.id) } }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(pickedName(c) ?? L("尚無對照，自填技能…")).multilineTextAlignment(.leading)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold))
                        }
                        .font(.caption.weight(.heavy)).foregroundStyle(Fomo.orangeDark).padding(.vertical, 3)
                    }
                }
            }
            Spacer(minLength: 4)
            TextField(L("分數"), text: Binding(get: { scores[c.id] ?? c.myScore.map { String($0) } ?? "" }, set: { scores[c.id] = $0 }))
                .keyboardType(.numberPad).multilineTextAlignment(.center).frame(width: 64).fieldBox()
        }
    }

    /// 這門課自己選的技能（還沒選是 nil）
    private func pickedName(_ c: Course) -> String? {
        guard let id = pickedSkill[c.id], let s = app.meta?.skills.first(where: { $0.id == id }) else { return nil }
        return F("自填技能：{0}", S(s.name))
    }

    private func detail(_ c: Course) -> String {
        var parts: [String] = []
        if let gy = c.gradeYear { parts.append(F("{0} 年級", gy) + (c.term.map { F(" 第 {0} 學期", $0) } ?? "")) }
        if let cr = c.credits { parts.append(F("{0} 學分", cr.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(cr)) : String(cr))) }
        if let code = c.code { parts.append(code) }
        if tab == "SEARCH" { parts.append(joined([c.department.map { S($0) } ?? L("校共同／通識"), F("{0} 學年度", c.entryYear ?? 0), Labels.degree[c.degree ?? ""].map { L($0) }], " · ")) }
        if let g = c.groupCode { parts.append(F("（{0}）", g)) }
        return parts.joined(separator: " · ")
    }

    private func reloadOptions() async {
        guard departmentId > 0 else { return }
        options = try? await app.api.get("/courses/options?departmentId=\(departmentId)&degree=\(degree)", as: CourseOptions.self)
        let year = options?.nearestYear ?? 0
        if year != entryYear { entryYear = year } else { await reload() }       // 換了年度會觸發載入
    }

    private func reload() async {
        loading = true; defer { loading = false }
        scores = [:]; pickedSkill = [:]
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
        let body = changed.map { c in GradeBody(courseId: c.id, score: Int(scores[c.id] ?? "") ?? 0, semester: nil, skillIds: pickedSkill[c.id].map { [$0] } ?? []) }
        let ok = await app.run { let me = try await app.api.put("/me/grades", body, as: Me.self); app.me = me }
        if ok { app.notify(F("已儲存 {0} 筆成績，技能已重新整理", n), .success); saved(); await reload() }
    }
}

/// 科目清單的四個類別
enum CourseTabs { static let all: [(key: String, name: String)] = [("REQUIRED", "必修"), ("ELECTIVE", "選修"), ("GENERAL", "校共同・通識"), ("SEARCH", "搜尋全校")] }
