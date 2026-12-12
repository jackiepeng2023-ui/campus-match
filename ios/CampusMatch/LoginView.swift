import SwiftUI

/// 最外層：啟動中、沒登入、學生的主畫面、管理員的說明，四選一；跳出來的提示訊息（.toast）也放在這裡
struct AppRoot: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        Group {
            if app.booting { ZStack { Fomo.bg.ignoresSafeArea(); Squirrel(pose: .stand, size: 150) } }
            else if let me = app.me { if me.isAdmin { AdminNoticeView() } else { RootTabView() } }
            else { SignedOutRoot() }
        }
        .overlay(alignment: .bottom) { if let t = app.toast { ToastView(toast: t).padding(.bottom, app.me == nil ? 28 : 84).onTapGesture { app.toast = nil } } }      // 網頁：登入後在底部選單上面（bottom 84），登入前 28
        .animation(.default, value: app.toast)
        .tint(Fomo.ink)
        .environment(\.openURL, OpenURLAction { url in                                                 // 文字裡的連結（LinkText）：App 裡的路徑自己處理，其餘交給系統開
            guard let link = AppLinks.link(url) else { return .systemAction }
            Task { await app.open(link: link) }
            return .handled
        })
    }
}

/// 管理後台只有網頁版
struct AdminNoticeView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        PageScroll {
            EmptyState(title: L("管理後台在網頁版"), note: L("App 是給同學用的：找比賽、找隊友、聊天、報名追蹤。管理比賽、老師資料與參數請用網頁。"), pose: .wink, inCard: true) {
                Button(L("登出")) { app.logout() }.buttonStyle(.fomo(.white, small: true)).mt(14)
            }
            .softCard()
        }
    }
}

/// 登入與註冊（Login.vue）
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
    /// 帳號被停權時帶回來的原因（FR-24）：顯示在錯誤訊息的位置一次
    private func showNotice() { if let n = app.loginNotice { error = n; app.loginNotice = nil } }

    /// 示範帳號（點一下帶入帳號；密碼是部署時設定的示範密碼，App 不內建）
    private let demos: [(account: String, label: String)] = [
        ("student001@example.edu", "企管三・江筱涵"), ("student038@example.edu", "外文四・張俊傑（隊長）"), ("student005@example.edu", "創設二・王子軒（隊長）"),
        ("student008@example.edu", "資工博三・蕭婉婷（隊長）"), ("student004@example.edu", "統計三・郭昱辰"), ("admin@example.edu", "管理員"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack { Spacer(minLength: 0); LangSwitch() }.mb(4)                                   // .login-lang
                HStack(alignment: .bottom, spacing: 12) {                                               // .login-brand
                    Squirrel(pose: .stand, size: 140).padding(.bottom, -9)                              // 松鼠往下多出 9，蓋在卡片的框上；這一塊的高度看右邊的字
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {                                       // 品牌名稱，不翻譯。分成兩段排：接在一起時英數和中文之間會多出一段空白
                            Text("FOMO").css(38, 900, lh: 1.15, tracking: -2)
                            Text("鬆").css(38, 900, lh: 1.15, color: Fomo.orange, tracking: -2)
                        }
                        .accessibilityElement(children: .ignore).accessibilityLabel(Text("FOMO鬆"))
                            .accessibilityLabel(Text("Fomo鬆"))
                        Para(L("找隊友打比賽"), 15, 800).mt(4)
                        Para(L("選比賽、開隊或找隊、聊一聊、成隊、報名。"), 13, color: Fomo.muted).mt(4)
                    }
                    .padding(.bottom, 22)
                }
                .padding(.horizontal, 4).zIndex(1)
                VStack(alignment: .leading, spacing: 0) {
                    Segment(options: [(value: Mode.login, label: L("登入")), (value: Mode.register, label: L("註冊"))], selection: $mode).mb(18)
                    if mode == .login { loginForm } else { RegisterFields(form: $form, meta: app.meta, busy: busy) { Task { await submit() } } }
                    if !error.isEmpty { Para(error, 13, 800, color: Fomo.orangeDark).mt(12) }
                }
                .card()
            }
            .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 60)
            // App 才有：要連哪一台伺服器。放在卡片下面原本就有的 60 留白裡（離卡片 18），頁面不會因為多這一行變長
            .overlay(alignment: .bottom) { Button(L("API 伺服器設定")) { showServer = true }.buttonStyle(LinkButtonStyle()).padding(.bottom, 14) }
            .frame(maxWidth: 470).frame(maxWidth: .infinity)
        }
        .background(Fomo.bg)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: mode) { _, _ in error = "" }
        .fomoModal(isPresented: $showServer, title: L("API 伺服器設定")) { ServerSettingsView { showServer = false } }
        .devOpen("server", $showServer)
        .onAppear { if DevShots.flag("register") { mode = .register }; showNotice() }
        .onChange(of: app.loginNotice) { _, _ in showNotice() }
    }

    private var loginForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            LabeledField(label: L("Email 或學號")) {
                TextField("", text: $account).textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled().textContentType(.username).fieldBox()
            }
            .mb(14)
            LabeledField(label: L("密碼")) {
                SecureField("", text: $password).textContentType(.password).accessibilityIdentifier("login-password").fieldBox().onSubmit { Task { await submit() } }
            }
            .mb(14)
            Button(action: { Task { await submit() } }) { T("登入") }.buttonStyle(.fomo(.primary, block: true)).disabled(busy)
            if app.meta?.demo == true {
                VStack(alignment: .leading, spacing: 0) {
                    Para(L("示範帳號（點一下帶入帳號，密碼是部署時設定的示範密碼）"), 13, 800).mb(8)
                    FlowLayout(spacing: 8) {
                        ForEach(demos, id: \.account) { d in FilterPill(text: L(d.label), on: false, fontSize: 13, padding: EdgeInsets(v: 6, h: 13)) { account = d.account } }
                    }
                    Hint(demoNote).mt(8).mb(10)                                                          // 最後這一段是 <p>：下面還有 p 的 margin-bottom 10
                }
                .mt(18)
            }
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

/// 註冊表單（Login.vue 的註冊那一半）：手機寬度時每一欄各佔一列
struct RegisterFields: View {
    @Binding var form: RegisterForm
    let meta: Meta?
    let busy: Bool
    let submit: () -> Void
    /// 英文介面時，同意內容改看中文原文
    @State private var zhTerms = false
    /// 註冊前看的條款
    @State private var legalDoc: LegalKind?

    private var colleges: [College] { College.group(meta?.departments ?? []) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                LabeledField(label: L("學號")) { TextField("", text: $form.studentNo).textInputAutocapitalization(.characters).autocorrectionDisabled().fieldBox() }
                LabeledField(label: L("姓名")) { TextField("", text: $form.name).textContentType(.name).fieldBox() }
                LabeledField(label: "Email") { TextField("", text: $form.email).textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled().textContentType(.username).fieldBox() }
                LabeledField(label: L("密碼")) { SecureField("", text: $form.password).textContentType(.newPassword).fieldBox() }
                LabeledField(label: L("學制")) {
                    SelectBox(options: ["BACHELOR", "MASTER", "PHD"].map { (value: $0, label: L(Labels.degree[$0] ?? $0)) }, selection: $form.degree, label: L("學制"))
                }
                LabeledField(label: L("年級")) { NumberField(value: $form.year, range: 1...7) }
                LabeledField(label: L("系所")) {
                    SelectBox(options: [], selection: $form.departmentId, groups: colleges.map { c in (name: S(c.name), options: c.departments.map { (value: $0.id, label: S($0.name)) }) }, label: L("系所"))
                }
                LabeledField(label: L("入學學年度"), hint: L("決定你的科目表")) {
                    InputField(Binding(get: { form.entryYear }, set: { form.entryYear = $0.filter { $0.isASCII && $0.isNumber }; form.entryTouched = true }), L("例如 115"))
                        .keyboardType(.numberPad).fieldBox()
                }
                LabeledField(label: L("預計畢業年月")) { DateField(date: Binding(get: { form.graduation }, set: { if let d = $0 { form.graduation = d } }), label: L("預計畢業年月"), optional: false) }
                LabeledField(label: L("每週可以投入幾小時")) { NumberField(value: $form.hoursPerWeek, range: 0...80) }
            }
            VStack(alignment: .leading, spacing: 0) {
                Para(L("要不要開放被邀請？（必選，之後可以在個人頁改）"), 13, 800).mb(6)
                HStack(alignment: .top, spacing: 9) {
                    ChoiceBox(text: L("開放：隊長找得到我、可以邀請我"), on: form.openToInvite == true, radio: true) { form.openToInvite = true }
                    ChoiceBox(text: L("先不要：我自己找隊伍申請"), on: form.openToInvite == false, radio: true) { form.openToInvite = false }
                }
                .fixedSize(horizontal: false, vertical: true)
                Hint(Terms.openToInvite).mt(4).mb(10)
            }
            .mt(14)
            VStack(alignment: .leading, spacing: 12) {                                               // #terms
                termsRow(on: $form.consent) { terms { Text(L("必要")).font(.px(13, 700)) + Text(P("｜") + Terms.required(mail: meta?.mailEnabled == true, version: meta?.termsVersion ?? "")) } }
                termsRow(on: $form.aiConsent) { terms { Text(L("選填")).font(.px(13, 700)) + Text(P("｜") + Terms.aiBefore) + Text(Terms.aiUnderlined).underline() + Text(Terms.aiAfter) } }
            }
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 14 + 5)                         // 下面多 5：每一列是 <label>，label 的 margin-bottom 是 5（兩列之間和 12 合併，最後一列的留在框裡）
            .block().background(Fomo.bg).clipShape(RoundedRectangle(cornerRadius: 14)).padding(.vertical, 14)
            if I18n.isEn {                                       // 英文是參考用的翻譯，以中文版為準：可以在同一個位置切回中文原文來看（D116）
                FlowLayout(spacing: 4, lineSpacing: 0) {                                             // 同一段字：換到下一行不另外加間距
                    Hint(L("這兩段同意內容的英文是參考用的翻譯，以繁體中文版為準。"))
                    Button(zhTerms ? "Show the English translation" : "查看中文原文") { zhTerms.toggle() }.buttonStyle(LinkButtonStyle(size: 12))      // 兩種寫法都固定，不經過字典
                }
                .mt(-4).mb(14)
            }
            FlowLayout(spacing: 0, lineSpacing: 0) {                                                 // 註冊前請先看：服務條款、隱私權政策
                Hint(L("註冊前請先看："))
                Button(L("服務條款")) { legalDoc = LegalKind(id: "terms") }.buttonStyle(LinkButtonStyle(size: 12))
                Hint(P("、"))
                Button(L("隱私權政策")) { legalDoc = LegalKind(id: "privacy") }.buttonStyle(LinkButtonStyle(size: 12))
            }
            .mb(14)
            Button(action: submit) { T("建立帳號") }.buttonStyle(.fomo(.primary, block: true)).disabled(busy)
        }
        .fomoModal(item: $legalDoc, head: { k in H2(k.title) }) { k in LegalView(kind: k.id) }
        .onAppear { if form.departmentId == 0 { form.departmentId = meta?.departments.first?.id ?? 1 }; syncEntryYear() }
        .onChange(of: form.year) { _, _ in syncEntryYear() }
        .onChange(of: meta?.currentAcademicYear) { _, _ in if form.departmentId == 0 { form.departmentId = meta?.departments.first?.id ?? 1 }; syncEntryYear() }
    }
    /// 同意內容的一列：左邊方框，右邊文字（13px，行高 1.6），整列都可以點
    private func termsRow(on: Binding<Bool>, label: () -> Text) -> some View {
        let text = label()
        return Button(action: { on.wrappedValue.toggle() }) {
            HStack(alignment: .top, spacing: 9) {
                CheckMark(on: on.wrappedValue)
                text.css(13).multilineTextAlignment(.leading).block()
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }
    /// 同意內容：按了「查看中文原文」就用中文原文組字
    private func terms(_ build: () -> Text) -> Text { zhTerms ? I18n.withChinese(build) : build() }
    /// 還沒自己改過入學學年度時，跟著年級推算
    private func syncEntryYear() {
        guard !form.entryTouched, let current = meta?.currentAcademicYear else { return }
        form.entryYear = String(current - (form.year - 1))
    }
}

/// API 伺服器的網址（App 才有）：模擬器用 http://localhost:8080；實機用 Mac 的區網 IP 或部署的網址
struct ServerSettingsView: View {
    @EnvironmentObject var app: AppState
    let close: () -> Void
    @State private var base = APIClient.shared.baseURL
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LabeledField(label: L("API 伺服器的網址"), hint: L("模擬器用 http://localhost:8080；實機用 Mac 的區網 IP 或部署的網址。")) {
                InputField($base, APIClient.defaultBase).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).fieldBox()
            }
            .mb(14)
            HStack(spacing: 10) {
                Button(L("儲存")) {
                    APIClient.shared.baseURL = base
                    Task { app.meta = try? await app.api.get("/meta", as: Meta.self) }
                    close()
                }
                .buttonStyle(.fomo)
                Button(L("取消"), action: close).buttonStyle(.fomo(.white))
            }
        }
    }
}
