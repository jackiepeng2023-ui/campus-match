import SwiftUI

/// 個人頁：我的個人履歷。「履歷總覽」是別人看到的樣子、「編輯履歷」分七段、「成長方向」看缺口與 AI 成長建議；成績與分數只有自己看得到
struct ProfileView: View {
    @EnvironmentObject var app: AppState
    @State private var resume: Resume?

    var body: some View {
        PageScroll {
            PageHeader(title: L("我的個人履歷"), lead: L("「履歷總覽」是別人看到的樣子。成績與分數只有你自己看得到。")) { Squirrel(pose: .head, size: 76) }
            SegmentBar(options: [(ProfileTab.view, L("履歷總覽")), (ProfileTab.edit, L("編輯履歷")), (ProfileTab.growth, L("成長方向"))], selection: $app.profileTab)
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

/// 看別人的履歷：資料來自不含分數的端點
struct ResumeView: View {
    @EnvironmentObject var app: AppState
    let userId: Int
    @State private var resume: Resume?

    var body: some View {
        PageScroll {
            if let r = resume { ResumeSheet(r: r) } else { LoadingRow() }
        }
        .navigationTitle(resume?.name ?? L("看履歷")).navigationBarTitleDisplayMode(.inline)
        .task { await app.run { resume = try await app.api.get("/users/\(userId)/resume", as: Resume.self) } }
    }
}

/// 履歷（別人看到的樣子）：個人頁的「履歷總覽」和「看履歷」共用。
/// 只放技能階級與可信狀態、合作偏好、合作標籤、參賽紀錄；沒有成績與分數。
struct ResumeSheet: View {
    let r: Resume

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                AvatarView(name: r.name, avatar: r.avatar, size: 84)
                VStack(alignment: .leading, spacing: 6) {
                    Text(r.name).font(.title.weight(.black)).foregroundStyle(Fomo.ink)
                    Text(r.subtitle).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
                    FlowLayout(spacing: 8) {
                        ResumePill(text: r.inviteText, off: !r.openToInvite)
                        if let h = r.hoursText { ResumePill(text: h, off: false) }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading).background(Fomo.bg)
            Rectangle().fill(Fomo.line).frame(height: 1)

            VStack(alignment: .leading, spacing: 26) {
                section(L("關於我")) {
                    if let intro = r.intro, !intro.isEmpty { Text(intro).font(.subheadline).foregroundStyle(Fomo.ink).lineSpacing(5).fixedSize(horizontal: false, vertical: true) }
                    else { note(r.introEmpty) }
                }
                section(L("專業技能")) {
                    ForEach(r.skills) { s in entry(S(s.name), s.line, s.note) }
                    if r.skills.isEmpty { note(r.skillsEmpty) }
                }
                section(L("合作偏好")) {
                    ForEach(r.preferences, id: \.key) { p in
                        HStack(alignment: .top, spacing: 10) {
                            Text(p.key).font(.footnote).foregroundStyle(Fomo.muted).frame(width: 96, alignment: .leading)
                            Text(p.value).font(.footnote.weight(.bold)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
                section(L("合作互評")) {
                    if !r.tags.isEmpty { FlowLayout(spacing: 6) { ForEach(r.tags) { t in PeerTag(text: t.text) } } }
                    note(r.reviewNote)
                }
                section(L("參賽紀錄")) {
                    ForEach(r.teams) { t in entry(t.competition ?? t.title, t.line, nil) }
                    if r.teams.isEmpty { note(L("還沒有紀錄。在平台上成隊、完成報名的比賽結束後，會出現在這裡。")) }
                }
                if r.showRecords || r.isMe {
                    section(L("證照、作品與得獎")) {
                        if r.isMe { Hintbar(text: r.recordsHint) }
                        ForEach(r.credentials) { c in entry(c.title, c.line, c.skillsLine) }
                        if r.credentials.isEmpty { note(L("還沒有證照或作品集。")) }
                        ForEach(r.awards) { a in entry(a.competition, a.line, a.skillsLine) }
                        if r.awards.isEmpty { note(L("還沒有得獎紀錄。")) }
                    }
                }
            }
            .padding(20)
            HStack(spacing: 0) { Rectangle().fill(Fomo.orange).frame(width: 110, height: 8); Rectangle().fill(Fomo.yellow).frame(height: 8) }
        }
        .background(Fomo.card)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(Fomo.lineStrong, lineWidth: 1) }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { SectionTitle(text: title); content() }
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
    }
    /// 一筆紀錄：粗體的名稱、一行小字、可以再加一行說明
    private func entry(_ title: String, _ small: String, _ more: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline.weight(.heavy)).foregroundStyle(Fomo.ink).fixedSize(horizontal: false, vertical: true)
            Text(small).font(.caption).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            if let m = more, !m.isEmpty { Text(m).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true) }
            Rectangle().fill(Fomo.line.opacity(0.6)).frame(height: 1).padding(.top, 6)
        }
    }
}

/// 履歷上方的膠囊：開放被邀請、每週可投入幾小時
struct ResumePill: View {
    let text: String
    let off: Bool
    var body: some View {
        Text(text).font(.footnote.weight(.heavy)).foregroundStyle(off ? Fomo.greyText : Fomo.ink)
            .padding(.horizontal, 13).padding(.vertical, 6)
            .background(off ? Fomo.greyBg : Fomo.peach).clipShape(Capsule())
    }
}
/// 合作互評的標籤：準時可靠 ×2
struct PeerTag: View {
    let text: String
    var body: some View {
        Text(text).font(.caption.weight(.heavy)).foregroundStyle(Fomo.ink)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Fomo.cream).clipShape(RoundedRectangle(cornerRadius: 9))
    }
}
