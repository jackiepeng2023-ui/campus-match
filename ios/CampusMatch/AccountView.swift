import SwiftUI

/// 個人管理中心：頭像進來。這一版先有基本資料與登出；我的隊伍、申請與邀請、帳號設定在下一個階段補上
struct AccountView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        PageScroll {
            if let me = app.me {
                HStack(alignment: .center, spacing: 14) {
                    AvatarView(name: me.name, avatar: me.profile?.avatar, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(me.name).font(.title2.weight(.black)).foregroundStyle(Fomo.ink)
                        Text(me.whoLine).font(.footnote).foregroundStyle(Fomo.muted)
                        Text(me.email).font(.footnote).foregroundStyle(Fomo.muted)
                    }
                    Spacer(minLength: 0)
                }
                .card()
                Text(me.hoursLine).font(.footnote).foregroundStyle(Fomo.muted).fixedSize(horizontal: false, vertical: true)
            }
            Button(L("登出")) { app.logout() }.buttonStyle(.fomo(.white, block: true))
        }
        .navigationTitle(L("個人管理中心")).navigationBarTitleDisplayMode(.inline)
    }
}
