import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var inviteURL: URL?
    @State private var reminderOn = UserDefaults.standard.bool(forKey: Reminder.defaultsKey)
    @State private var editingName = false
    @State private var nameText = ""
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let state = model.state {
                    VStack(alignment: .leading, spacing: 16) {
                        ScreenHeader(eyebrow: "Settings", title: "設定").padding(.top, 8)

                        section("一起存錢的人") {
                            ForEach(Array(state.members.enumerated()), id: \.element.id) { i, m in
                                HStack(spacing: 12) {
                                    MemberAvatar(name: m.name, color: i == 0 ? .terracotta : .sage, size: 36)
                                    Text(m.name.isEmpty ? "（未命名）" : m.name).foregroundStyle(Color.cocoa)
                                    if m.id == model.user?.id {
                                        Text("你").font(.caption).foregroundStyle(Color.cocoaSoft)
                                    }
                                    Spacer()
                                }
                            }
                            if state.members.count < 2 {
                                if let inviteURL {
                                    ShareLink(item: inviteURL, message: Text("一起用 gather. 存錢吧！點連結後按「打開 gather. 加入」（24 小時內有效）")) {
                                        Label("傳送邀請連結", systemImage: "square.and.arrow.up")
                                    }
                                    .buttonStyle(SecondaryButtonStyle())
                                } else {
                                    Button { Task { inviteURL = await model.createInvite() } } label: {
                                        Label("邀請另一半", systemImage: "person.badge.plus")
                                    }
                                    .buttonStyle(SecondaryButtonStyle())
                                }
                                Text("邀請連結 24 小時內有效、只能用一次。對方登入後就會看到同一份資料。")
                                    .font(.caption).foregroundStyle(Color.cocoaSoft)
                            }
                        }

                        section("提醒") {
                            Toggle(isOn: $reminderOn) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("每月 1 號提醒更新").foregroundStyle(Color.cocoa)
                                    Text("早上 9 點提醒你們更新餘額和持股").font(.caption).foregroundStyle(Color.cocoaSoft)
                                }
                            }
                            .tint(.terracotta)
                            .onChange(of: reminderOn) { _, on in
                                Task {
                                    if on {
                                        if !(await Reminder.enable()) {
                                            reminderOn = false
                                            model.errorMessage = "沒有通知權限，請到 iPhone 設定 › 通知 › gather 開啟"
                                        }
                                    } else {
                                        Reminder.disable()
                                    }
                                    UserDefaults.standard.set(reminderOn, forKey: Reminder.defaultsKey)
                                }
                            }
                        }

                        section("帳號") {
                            Button {
                                nameText = model.user?.name ?? ""
                                editingName = true
                            } label: {
                                HStack {
                                    Text("我的名字").foregroundStyle(Color.cocoa)
                                    Spacer()
                                    Text(model.user?.name.isEmpty == false ? model.user!.name : "未設定").foregroundStyle(Color.cocoaSoft)
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.cocoaSoft)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(Color.line)
                            Button("登出") { confirmSignOut = true }
                                .foregroundStyle(Color.terracotta)
                        }

                        VStack(spacing: 8) {
                            BrandMark().frame(width: 44)
                            Text("gather.  一點一滴，共築未來。").font(.caption).foregroundStyle(Color.cocoaSoft)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
            .brandScreen()
            .toolbar(.hidden, for: .navigationBar)
            .alert("我的名字", isPresented: $editingName) {
                TextField("名字", text: $nameText)
                Button("取消", role: .cancel) {}
                Button("儲存") { Task { await model.updateName(nameText) } }
            } message: {
                Text("另一半會看到是誰更新了資料")
            }
            .confirmationDialog("要登出嗎？", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("登出", role: .destructive) { Task { await model.signOut() } }
            } message: {
                Text("資料會留在雲端，重新用同一個 Email 登入就能看到。")
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
            VStack(alignment: .leading, spacing: 12) { content() }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}
