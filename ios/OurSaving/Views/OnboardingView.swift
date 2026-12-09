import SwiftUI

/// 登入後還沒有家庭：建立新的，或用另一半的邀請連結加入
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var deadline = Planner.calendar.date(byAdding: .year, value: 5, to: .now) ?? .now
    @State private var goalWan = 1000
    @State private var inviteText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Wordmark(size: 30)
                    Spacer()
                    BrandMark().frame(width: 44)
                }
                .padding(.top, 8)

                ScreenHeader(eyebrow: "Welcome", title: "歡迎\(model.user.map { $0.name.isEmpty ? "" : "，\($0.name)" } ?? "")",
                             subtitle: "先決定你們要一起去的地方。")

                BrandCard(fill: .sandSoft, padding: 20) {
                    Text("我們的目標").font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                    Stepper(value: $goalWan, in: 100...100_000, step: 100) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("目標金額").font(.caption).foregroundStyle(Color.cocoaSoft)
                            Text("\(goalWan) 萬").font(.figure(26)).foregroundStyle(Color.cocoa)
                        }
                    }
                    Divider().overlay(Color.cocoa.opacity(0.12))
                    DatePicker(selection: $deadline, in: Date.now..., displayedComponents: .date) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("截止日").font(.caption).foregroundStyle(Color.cocoaSoft)
                            Text("例如你滿 40 歲那天").font(.caption2).foregroundStyle(Color.cocoaSoft)
                        }
                    }
                    .environment(\.locale, Locale(identifier: "zh_Hant_TW"))
                    Button("建立我們的家庭") {
                        Task { await model.createHousehold(deadline: deadline, goal: goalWan * 10_000) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.busy)
                    .padding(.top, 4)
                }

                BrandCard(fill: .sageSoft, padding: 20) {
                    Text("另一半已經建立了？").font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                    Text("請對方在「設定 › 邀請另一半」傳連結給你。點開後按「打開 gather. 加入」，或把整段連結貼在這裡。")
                        .font(.caption).foregroundStyle(Color.cocoaSoft)
                    TextField("貼上邀請連結", text: $inviteText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .brandField()
                    Button("用邀請連結加入") { model.joinWithInvite(inviteText) }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(inviteText.trimmingCharacters(in: .whitespaces).isEmpty || model.busy)
                }

                Button("登出") { Task { await model.signOut() } }
                    .font(.footnote)
                    .foregroundStyle(Color.cocoaSoft)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .brandScreen()
    }
}
