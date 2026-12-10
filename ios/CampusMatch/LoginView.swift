import SwiftUI

/// 最外層：啟動中、沒登入、學生的主畫面、管理員的說明，四選一；畫面上方的連線提示與跳出訊息也放在這裡
struct AppRoot: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        Group {
            if app.booting { ZStack { Fomo.bg.ignoresSafeArea(); Squirrel(pose: .stand, size: 150) } }
            else if let me = app.me { if me.isAdmin { AdminNoticeView() } else { RootTabView() } }
            else { LoginView() }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if app.me != nil && app.online == .polling { OfflineBar() } }
        .overlay(alignment: .top) { if let t = app.toast { ToastView(toast: t).padding(.top, 6).onTapGesture { app.toast = nil } } }
        .animation(.default, value: app.toast)
    }
}

/// 管理後台只有網頁版
struct AdminNoticeView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        PageScroll {
            EmptyState(title: L("管理後台在網頁版"), note: L("App 是給同學用的：找比賽、找隊友、聊天、報名追蹤。管理比賽、老師資料與參數請用網頁。"), pose: .wink) {
                Button(L("登出")) { app.logout() }.buttonStyle(.fomo(.white, small: true))
            }
            .softCard()
        }
    }
}

struct LoginView: View {
    enum Mode: Hashable { case login, register }
    @EnvironmentObject var app: AppState
    @State private var mode: Mode = .login
    @State private var account = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error = ""
    @State private var showServer = false
    @State private var form = RegisterForm()

    /// 示範帳號（點一下帶入帳號；密碼是部署時設定的示範密碼，App 不內建）
    private let demos: [(account: String, label: String)] = [
        ("student001@example.edu", "企管三・江筱涵"), ("student038@example.edu", "外文四・張俊傑（隊長）"), ("student005@example.edu", "創設二・王子軒（隊長）"),
        ("student008@example.edu", "資工博三・蕭婉婷（隊長）"), ("student004@example.edu", "統計三・郭昱辰"),
    ]

    var body: some View {
        PageScroll {
            HStack { Spacer(minLength: 0); LangSwitch().frame(maxWidth: 240) }
            HStack(alignment: .bottom, spacing: 12) {
                Squirrel(pose: .stand, size: 132)
                VStack(alignment: .leading, spacing: 4) {
                    (Text("FOMO").foregroundStyle(Fomo.ink) + Text("鬆").foregroundStyle(Fomo.orange)).font(.system(size: 38, weight: .black))      // 品牌名稱，不翻譯
                    T("找隊友打比賽").font(.headline.weight(.heavy)).foregroundStyle(Fomo.ink)
                    T("選比賽、開隊或找隊、聊一聊、成隊、報名。").font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 10)
            }
            VStack(alignment: .leading, spacing: 16) {
                SegmentBar(options: [(Mode.login, L("登入")), (Mode.register, L("註冊"))], selection: $mode)
                if mode == .login { loginForm } else { RegisterFields(form: $form, meta: app.meta) }
                if !error.isEmpty { Text(error).font(.footnote.weight(.heavy)).foregroundStyle(Fomo.orangeDark).fixedSize(horizontal: false, vertical: true) }
                Button(action: { Task { await submit() } }) { Text(busy ? L("處理中…") : mode == .login ? L("登入") : L("建立帳號")) }
                    .buttonStyle(.fomo(.primary, block: true)).disabled(busy)
                if mode == .login, app.meta?.demo == true { demoAccounts }
            }
            .card()
            Button(action: { showServer = true }) { T("API 伺服器設定").font(.footnote.weight(.heavy)).underline() }
                .buttonStyle(.fomo(.ghost, small: true)).frame(maxWidth: .infinity)
        }
        .onChange(of: mode) { _, _ in error = "" }
        .sheet(isPresented: $showServer) { ServerSettingsView() }
        .devOpen("server", $showServer)
        .onAppear { if DevShots.flag("register") { mode = .register } }
    }

    private var loginForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledField(label: L("Email 或學號")) {
                TextField("", text: $account).textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled().textContentType(.username).fieldBox()
            }
            LabeledField(label: L("密碼")) {
                SecureField("", text: $password).textContentType(.password).fieldBox().onSubmit { Task { await submit() } }
            }
        }
    }

    private var demoAccounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            T("示範帳號（點一下帶入帳號，密碼是部署時設定的示範密碼）").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: 8) {
                ForEach(demos, id: \.account) { d in FilterPill(text: L(d.label), on: account == d.account) { account = d.account } }
            }
            Text(demoNote).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
    /// 示範模式：系統日期從基準日起算（伺服器開著跨了日、或管理員快轉之後會往後走），所以顯示伺服器現在的日期
    private var demoNote: String {
        var s = L("示範資料裡的人名、隊名都是虛構的。")
        if let base = app.meta?.demoDate?.replacingOccurrences(of: "-", with: "/") {
            let today = Fmt.taipeiDate(app.meta?.now) ?? base
            s += F("示範模式的系統日期是 {0}{1}，不一定是真實的今天。", today, today == base ? L("（示範資料的基準日）") : F("（從基準日 {0} 起算）", base))
        }
        return s
    }

    private func submit() async {
        error = ""
        if mode == .register, let problem = form.problem { error = problem; return }
        busy = true; defer { busy = false }
        do {
            let auth: AuthResponse
            if mode == .login { auth = try await app.api.post("/auth/login", LoginBody(account: account.trimmingCharacters(in: .whitespaces), password: password), as: AuthResponse.self) }
            else { auth = try await app.api.post("/auth/register", form.body, as: AuthResponse.self) }
            password = ""
            if app.meta == nil { app.meta = try? await app.api.get("/meta", as: Meta.self) }
            app.signedIn(auth)
            if mode == .register { app.tab = .profile }                 // 註冊完先到個人頁補技能
        } catch { if !error.isCancellation { self.error = error.localizedDescription } }
    }
}

/// 註冊表單填的內容
struct RegisterForm {
    var studentNo = "", name = "", email = "", password = ""
    var degree = "BACHELOR"
    var year = 1
    var departmentId = 0
    var entryYear = ""
    var entryTouched = false
    var graduation = RegisterForm.defaultGraduation
    var hoursPerWeek = 8
    var openToInvite: Bool? = nil
    var consent = false
    var aiConsent = false

    static var defaultGraduation: Date { Calendar(identifier: .gregorian).date(from: DateComponents(year: 2030, month: 6, day: 30)) ?? Date() }
    private static let day: DateFormatter = { let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()

    /// 還缺什麼（送出前在 App 這一邊先擋；其餘規則由伺服器檢查）
    var problem: String? {
        if studentNo.isEmpty || name.isEmpty || email.isEmpty || password.isEmpty { return L("學號、姓名、Email、密碼都要填") }
        if openToInvite == nil { return L("請選擇要不要開放被邀請") }
        return nil
    }
    var body: RegisterBody {
        RegisterBody(studentNo: studentNo.trimmingCharacters(in: .whitespaces), name: name.trimmingCharacters(in: .whitespaces), email: email.trimmingCharacters(in: .whitespaces), password: password,
                     degree: degree, year: year, departmentId: departmentId, entryYear: Int(entryYear), expectedGraduation: RegisterForm.day.string(from: graduation),
                     hoursPerWeek: hoursPerWeek, consent: consent, aiConsent: aiConsent, openToInvite: openToInvite ?? true)
    }
}

struct RegisterFields: View {
    @Binding var form: RegisterForm
    let meta: Meta?
    /// 英文介面時，同意內容改看中文原文
    @State private var zhTerms = false

    private var colleges: [College] { College.group(meta?.departments ?? []) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                LabeledField(label: L("學號")) { TextField("", text: $form.studentNo).textInputAutocapitalization(.characters).autocorrectionDisabled().fieldBox() }
                LabeledField(label: L("姓名")) { TextField("", text: $form.name).textContentType(.name).fieldBox() }
            }
            LabeledField(label: "Email") { TextField("", text: $form.email).textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled().textContentType(.username).fieldBox() }
            LabeledField(label: L("密碼")) { SecureField("", text: $form.password).textContentType(.newPassword).fieldBox() }
            HStack(alignment: .top, spacing: 12) {
                LabeledField(label: L("學制")) {
                    Picker(L("學制"), selection: $form.degree) { ForEach(["BACHELOR", "MASTER", "PHD"], id: \.self) { Text(L(Labels.degree[$0] ?? $0)).tag($0) } }
                        .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
                }
                LabeledField(label: L("年級")) {
                    Stepper(value: $form.year, in: 1...7) { Text(String(form.year)).font(.body.weight(.heavy)) }.fieldBox()
                }
            }
            LabeledField(label: L("系所")) {
                Picker(L("系所"), selection: $form.departmentId) {
                    ForEach(colleges) { c in
                        Section(S(c.name)) { ForEach(c.departments) { d in Text(S(d.name)).tag(d.id) } }
                    }
                }
                .pickerStyle(.menu).tint(Fomo.ink).frame(maxWidth: .infinity, alignment: .leading).fieldBox()
            }
            HStack(alignment: .top, spacing: 12) {
                LabeledField(label: L("入學學年度"), hint: L("決定你的科目表")) {
                    TextField(L("例如 115"), text: Binding(get: { form.entryYear }, set: { form.entryYear = $0; form.entryTouched = true })).keyboardType(.numberPad).fieldBox()
                }
                LabeledField(label: L("預計畢業年月")) {
                    DatePicker("", selection: $form.graduation, displayedComponents: .date).labelsHidden().frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
                }
            }
            LabeledField(label: L("每週可以投入幾小時")) {
                Stepper(value: $form.hoursPerWeek, in: 0...80) { Text(F("{0} 小時", form.hoursPerWeek)).font(.body.weight(.heavy)) }.fieldBox()
            }
            VStack(alignment: .leading, spacing: 8) {
                T("要不要開放被邀請？（必選，之後可以在個人頁改）").font(.footnote.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                ChoiceRow(text: L("開放：隊長找得到我、可以邀請我"), on: form.openToInvite == true) { form.openToInvite = true }
                ChoiceRow(text: L("先不要：我自己找隊伍申請"), on: form.openToInvite == false) { form.openToInvite = false }
                Text(Terms.openToInvite).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                CheckRow(on: $form.consent) {
                    terms { Text(L("必要")).fontWeight(.heavy) + Text(P("｜") + Terms.required(mail: meta?.mailEnabled == true, version: meta?.termsVersion ?? "")) }
                }
                CheckRow(on: $form.aiConsent) {
                    terms { Text(L("選填")).fontWeight(.heavy) + Text(P("｜") + Terms.aiBefore) + Text(Terms.aiUnderlined).underline() + Text(Terms.aiAfter) }
                }
            }
            .padding(14).background(Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 14))
            if I18n.isEn {                                       // 英文是參考用的翻譯，以中文版為準：可以在同一個位置切回中文原文來看（D116）
                VStack(alignment: .leading, spacing: 4) {
                    T("這兩段同意內容的英文是參考用的翻譯，以繁體中文版為準。").font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                    Button(zhTerms ? "Show the English translation" : "查看中文原文") { zhTerms.toggle() }.buttonStyle(.fomo(.ghost, small: true))      // 兩種寫法都固定，不經過字典
                }
            }
        }
        .onAppear { if form.departmentId == 0 { form.departmentId = meta?.departments.first?.id ?? 1 }; syncEntryYear() }
        .onChange(of: form.year) { _, _ in syncEntryYear() }
        .onChange(of: meta?.currentAcademicYear) { _, _ in if form.departmentId == 0 { form.departmentId = meta?.departments.first?.id ?? 1 }; syncEntryYear() }
    }
    /// 同意內容：按了「查看中文原文」就用中文原文組字
    private func terms(_ build: () -> Text) -> Text { zhTerms ? I18n.withChinese(build) : build() }
    /// 還沒自己改過入學學年度時，跟著年級推算
    private func syncEntryYear() {
        guard !form.entryTouched, let current = meta?.currentAcademicYear else { return }
        form.entryYear = String(current - (form.year - 1))
    }
}

/// 二選一的一列（開放被邀請）
struct ChoiceRow: View {
    let text: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Fomo.orangeDark : Fomo.muted)
                Text(text).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 11).frame(minHeight: 44)
            .background(on ? Fomo.cream : Fomo.card).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(on ? Fomo.ink : Fomo.line, lineWidth: 1.5) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 打勾的一列（同意內容）：整列都可以點
struct CheckRow: View {
    @Binding var on: Bool
    let label: () -> Text
    var body: some View {
        Button(action: { on.toggle() }) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(on ? Fomo.orangeDark : Fomo.muted)
                label().font(.footnote).foregroundStyle(Fomo.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// API 伺服器的網址：模擬器用 http://localhost:8080；實機用 Mac 的區網 IP 或部署的網址
struct ServerSettingsView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var base = APIClient.shared.baseURL
    var body: some View {
        NavigationStack {
            PageScroll {
                VStack(alignment: .leading, spacing: 12) {
                    LabeledField(label: L("API 伺服器的網址"), hint: L("模擬器用 http://localhost:8080；實機用 Mac 的區網 IP 或部署的網址。")) {
                        TextField("http://localhost:8080", text: $base).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).fieldBox()
                    }
                    Button(L("儲存")) {
                        APIClient.shared.baseURL = base
                        Task { app.meta = try? await app.api.get("/meta", as: Meta.self) }
                        dismiss()
                    }
                    .buttonStyle(.fomo(.primary, block: true))
                }
                .card()
            }
            .navigationTitle(L("API 伺服器設定")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } } }
        }
    }
}
