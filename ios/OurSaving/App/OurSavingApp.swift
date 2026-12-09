import SwiftUI

@main
struct OurSavingApp: App {
    @State private var model = AppModel()

    init() {
        // 未選取的分頁圖示用可可棕，不用系統黑
        UITabBar.appearance().unselectedItemTintColor = UIColor(red: 0x51 / 255, green: 0x45 / 255, blue: 0x3D / 255, alpha: 0.55)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
                .onOpenURL { model.handle(url: $0) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { model.handle(url: url) }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.phase {
            case .loading:
                VStack(spacing: 16) {
                    BrandMark().frame(width: 96)
                    Wordmark(size: 34)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.oat.ignoresSafeArea())
            case .failed:
                ContentUnavailableView {
                    Label("連不上伺服器", systemImage: "wifi.exclamationmark")
                } actions: {
                    Button("再試一次") { Task { await model.refresh() } }.buttonStyle(PrimaryButtonStyle()).frame(width: 200)
                }
                .foregroundStyle(Color.cocoa)
                .background(Color.oat.ignoresSafeArea())
            case .signedOut:
                SignInView()
            case .noHousehold:
                OnboardingView()
            case .ready:
                MainTabView()
            }
        }
        .tint(.terracotta)
        .alert("發生錯誤", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("好") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert("完成", isPresented: Binding(get: { model.noticeMessage != nil }, set: { if !$0 { model.noticeMessage = nil } })) {
            Button("好") {}
        } message: {
            Text(model.noticeMessage ?? "")
        }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            Tab("總覽", systemImage: "house") { OverviewView() }
            Tab("帳戶", systemImage: "wallet.bifold") { AccountsView() }
            Tab("規劃", systemImage: "chart.pie") { PlanView() }
            Tab("目標", systemImage: "flag") { GoalsView() }
            Tab("設定", systemImage: "gearshape") { SettingsView() }
        }
        .tint(.terracotta)
    }
}
