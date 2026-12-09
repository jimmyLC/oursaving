import SwiftUI

// MARK: - 元件

/// 頁面最上方：小字標籤 + 大標題 + 副標
struct ScreenHeader<Trailing: View>: View {
    var eyebrow: String
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(eyebrow.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(1.5)
                    .foregroundStyle(Color.cocoaSoft)
                Text(title)
                    .font(.brandSerif(28))
                    .foregroundStyle(Color.cocoa)
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(Color.cocoaSoft)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(eyebrow: String, title: String, subtitle: String? = nil) {
        self.init(eyebrow: eyebrow, title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// 圓角卡片
struct BrandCard<Content: View>: View {
    var fill: Color = .surface
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// 卡片小標題
struct CardTitle: View {
    var text: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
            Spacer()
            if let trailing { Text(trailing).font(.caption).foregroundStyle(Color.cocoaSoft) }
        }
    }
}

/// 主要按鈕：陶土色膠囊
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.terracotta.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// 次要按鈕：暖沙底
struct SecondaryButtonStyle: ButtonStyle {
    var fill: Color = .sandSoft

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.cocoa)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(fill.opacity(configuration.isPressed ? 0.7 : 1),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// 輸入框外觀
struct BrandFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .foregroundStyle(Color.cocoa)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.line, lineWidth: 1))
    }
}

extension View {
    func brandField() -> some View { modifier(BrandFieldStyle()) }

    /// 每個主畫面的共同底色與捲動外觀
    func brandScreen() -> some View {
        self
            .background(Color.oat.ignoresSafeArea())
            .scrollContentBackground(.hidden)
            .tint(.terracotta)
    }
}

/// 成員頭像：名字第一個字
struct MemberAvatar: View {
    var name: String
    var color: Color
    var size: CGFloat = 32

    var body: some View {
        Text(String(name.isEmpty ? "?" : name.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .overlay(Circle().stroke(Color.oat, lineWidth: 2))
    }
}

struct MemberAvatars: View {
    var members: [User]
    var body: some View {
        HStack(spacing: -8) {
            ForEach(Array(members.enumerated()), id: \.element.id) { i, m in
                MemberAvatar(name: m.name, color: i == 0 ? .terracotta : .sage)
            }
        }
    }
}
