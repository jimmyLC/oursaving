import SwiftUI

// gather. 品牌：陶土橘、燕麥白、鼠尾草綠、暖沙色、可可棕。
// 標題用系統襯線字（New York），最接近品牌字 Fraunces；中文用系統字（蘋方）。

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    static let terracotta = Color(hex: 0xBC7C60) // 品牌主色、進度、主要按鈕
    static let oat = Color(hex: 0xF7F2E9)        // 全站背景
    static let sage = Color(hex: 0x929F87)       // 成長、輔助
    static let sand = Color(hex: 0xE6CEB3)       // 次要背景、插畫
    static let cocoa = Color(hex: 0x51453D)      // 標題、文字、Logo
    static let gold = Color(hex: 0xD9A54E)       // 星星點綴

    static let surface = Color(hex: 0xFCFAF6)    // 一般卡片
    static let sandSoft = Color(hex: 0xEFE2D2)   // 主卡片（進度、銀行）
    static let sageSoft = Color(hex: 0xDFE4D8)   // 成長提示、證券
    static let cocoaSoft = Color(hex: 0x8A7C72)  // 次要文字
    static let line = Color(hex: 0xE7DED2)       // 分隔線
    static let late = Color(hex: 0xC48A3A)       // 落後（暖色，不用刺眼的紅）

    /// 台股慣例漲紅跌綠，改用品牌色：漲＝陶土、跌＝鼠尾草
    static func gain(_ value: Int) -> Color { value > 0 ? .terracotta : value < 0 ? .sage : .cocoaSoft }
}

extension Font {
    static func brandSerif(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
    /// 大數字：襯線、等寬數字
    static func figure(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .serif).monospacedDigit()
    }
}
