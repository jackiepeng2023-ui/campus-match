import SwiftUI

/// 個人頁（Profile.vue）：我的個人履歷。「履歷總覽」是別人看到的樣子、「編輯履歷」分七段、「成長方向」看缺口與 AI 成長建議；成績與分數只有自己看得到
struct ProfileView: View {
    @EnvironmentObject var app: AppState
    @State private var resume: Resume?

    var body: some View {
        PageScroll {
            PageHeader(title: L("我的個人履歷"), lead: L("「履歷總覽」是別人看到的樣子。成績與分數只有你自己看得到。")) { Squirrel(pose: .head, size: 96) }.mb(-8)      // 這一頁的 .head 下面只留 14
            SubTabs(options: [(value: ProfileTab.view, label: L("履歷總覽")), (value: ProfileTab.edit, label: L("編輯履歷")), (value: ProfileTab.growth, label: L("成長方向"))], selection: $app.profileTab).mb(22)
            switch app.profileTab {
            case .view: if let r = resume { ResumeSheet(r: r) } else { LoadingRow() }
            case .edit: ProfileEditView { resume = nil }
            case .growth: GrowthView()
            }
        }
        .task(id: app.profileTab) { if app.profileTab == .view && resume == nil { await load() } }
        .refreshable { if app.profileTab == .view { await load() } }
    }

    private func load() async {
        guard let me = app.me else { return }
        await app.run { resume = try await app.api.get("/users/\(me.id)/resume", as: Resume.self) }
    }
}

/// 看履歷（PublicProfile.vue）：別人的履歷。資料來自不含分數的端點
struct ResumeView: View {
    @EnvironmentObject var app: AppState
    let userId: Int
    @State private var resume: Resume?
    @State private var missing = false

    var body: some View {
        PageScroll {
            if let r = resume {
                Crumb(parent: L("‹ 回上一頁")) { app.back() }
                VStack(alignment: .leading, spacing: 18) {                                                // .head
                    VStack(alignment: .leading, spacing: 0) {
                        H1(r.isMe ? L("我的個人履歷") : F("{0} 的履歷", r.name)).mb(6)
                        Lead(L(r.isMe ? "這是別人看到的樣子。" : "列出技能階級、合作偏好、合作互評，以及本人公開的證照、作品與得獎名稱；成績、分數與證明連結只有本人看得到。"))
                    }
                    if r.isMe { Button(L("編輯履歷")) { Task { await app.open(link: "/profile?tab=edit") } }.buttonStyle(.fomo) }
                    else if r.openToInvite { Button(L("到「找同學」邀請")) { Task { await app.open(link: "/teams?tab=people") } }.buttonStyle(.fomo(.white)) }
                }
                .mb(10)
                ResumeSheet(r: r)
            } else {
                Para(L(missing ? "找不到這位同學，可能已經刪除帳號。" : "載入中…"), 15, color: Fomo.muted).multilineTextAlignment(.center).block(.center).padding(.vertical, 30).padding(.horizontal, 12)
            }
        }
        .task {
            do { resume = try await app.api.get("/users/\(userId)/resume", as: Resume.self) }
            catch {
                if error.isCancellation { return }
                missing = true
                if (error as? APIClient.RequestError)?.status != 404 { app.fail(error) }
            }
        }
    }
}

/// 履歷（ResumeSheet.vue，別人看到的樣子）：個人頁的「履歷總覽」和「看履歷」共用。白底、細框，像一張可以給人看的履歷。
/// 只放技能階級與可信狀態、合作偏好、合作標籤、參賽紀錄；沒有成績與分數。
struct ResumeSheet: View {
    let r: Resume
    private static let brown = Color(hex: 0x7D5A43)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {                                                     // .cv-header
                AvatarView(name: r.name, avatar: r.avatar, size: 104)
                VStack(alignment: .leading, spacing: 0) {
                    Text(r.name).css(28, 900, lh: 1.2, tracking: -1.2).mb(8)
                    Para(r.subtitle, 15, color: Color(hex: 0x5C4D41))
                    FlowLayout(spacing: 8) {
                        ResumePill(text: r.inviteText, off: !r.openToInvite)
                        if let h = r.hoursText { ResumePill(text: h, off: false) }
                    }
                    .mt(13)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 24).block().background(Color(hex: 0xFFF8EC))
            .ruleBottom(Color(hex: 0xE7D9C8), 1)

            VStack(alignment: .leading, spacing: 28) {                                                    // .cv-body
                section(L("關於我")) {
                    if let intro = r.intro, !intro.isEmpty { Para(intro, 16, lh: 1.9, color: Color(hex: 0x514338)) }
                    else { note(r.introEmpty) }
                }
                section(L("專業技能")) {
                    entries(r.skills.map { (S($0.name), $0.line, $0.note) })
                    if r.skills.isEmpty { note(r.skillsEmpty) }
                }
                section(L("合作偏好")) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(r.preferences, id: \.key) { p in
                            HStack(alignment: .top, spacing: 10) {                                        // .cv-detail
                                Para(p.key, 13.5, color: ResumeSheet.brown).frame(width: 105, alignment: .leading)
                                Para(p.value, 13.5, 700).block()
                            }
                        }
                    }
                }
                section(L("合作互評")) {
                    if !r.tags.isEmpty { FlowLayout(spacing: 6) { ForEach(r.tags) { t in PeerTag(text: t.text) } }.mb(10) }
                    note(r.reviewNote)
                }
                section(L("參賽紀錄")) {
                    entries(r.teams.map { ($0.competition ?? $0.title, $0.line, nil) })
                    if r.teams.isEmpty { note(L("還沒有紀錄。在平台上成隊、完成報名的比賽結束後，會出現在這裡。")) }
                }
                if r.showRecords || r.isMe {
                    section(L("證照、作品與得獎")) {
                        if r.isMe { Hintbar(text: r.recordsHint).mb(14) }
                        entries(r.credentials.map { ($0.title, $0.line, $0.skillsLine) })
                        if r.credentials.isEmpty { note(L("還沒有證照或作品集。")) }
                        entries(r.awards.map { ($0.competition, $0.line, $0.skillsLine) })
                        if r.awards.isEmpty { note(L("還沒有得獎紀錄。")) }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 24).block()
            GeometryReader { g in                                                                         // .cv-endline：橘色 35%、其餘黃色
                HStack(spacing: 0) { Rectangle().fill(Fomo.orange).frame(width: g.size.width * 0.35); Rectangle().fill(Fomo.yellow) }
            }
            .frame(height: 8)
        }
        .background(Fomo.card)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .padding(1)
        .background { RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xD9D0C5)) }
        .compositingGroup()                                   // 先合成一張再加陰影：不然框和內容各有一份陰影疊在一起，比網頁深一倍（量過）
        .shadow(color: Color(hex: 0x3E2E17, alpha: Double(0x18) / 255), radius: 24, x: 0, y: 18)
        .padding(.bottom, 40)                                 // .cv-sheet 上面的 6 會和前一塊下面的外距（子分頁 22、回上一頁那一行 14）合併，所以不另外加
    }

    /// .cv-section：小節標題下面是內容
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { SectionTitle(text: title); content() }.block()
    }
    private func note(_ text: String) -> some View { Para(text, 13, color: Fomo.muted) }
    /// .cv-entry：一筆一筆的紀錄——粗體的名稱、一行小字、可以再加一行說明；中間用淡線隔開
    @ViewBuilder private func entries(_ list: [(String, String, String?)]) -> some View {
        ForEach(Array(list.enumerated()), id: \.offset) { i, e in
            VStack(alignment: .leading, spacing: 0) {
                Para(e.0, 15, 700, lh: 1.7)
                Para(e.1, 12, lh: 1.7, color: ResumeSheet.brown)
                if let more = e.2, !more.isEmpty { Para(more, 13, lh: 1.7, color: Color(hex: 0x645348)).mt(4) }
            }
            .block().padding(.top, 7).padding(.bottom, 13)
            .ruleBottom(Color(hex: 0xF0E7DD), i == list.count - 1 ? 0 : 1)
            .mb(i == list.count - 1 ? 0 : 8)
        }
    }
}

/// .cv-pill：履歷上方的膠囊（開放被邀請、每週可投入幾小時）
struct ResumePill: View {
    let text: String
    let off: Bool
    var body: some View {
        Para(text, 13, 800, color: off ? Fomo.greyText : Color(hex: 0x5C3B17))
            .padding(.horizontal, 13).padding(.vertical, 6)
            .background(off ? Fomo.greyBg : Color(hex: 0xFFE8C8)).clipShape(Capsule())
    }
}
