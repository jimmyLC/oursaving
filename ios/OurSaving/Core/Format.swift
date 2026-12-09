import SwiftUI

enum Format {
    /// 612.3 萬；一萬以下顯示元
    static func wan(_ value: Int) -> String {
        let sign = value < 0 ? "-" : ""
        let v = abs(value)
        if v < 10_000 { return "\(sign)\(grouped(v)) 元" }
        let w = Double(v) / 10_000
        let text = w >= 1000 ? String(format: "%.0f", w) : String(format: "%.1f", w)
        return "\(sign)\(text.hasSuffix(".0") ? String(text.dropLast(2)) : text) 萬"
    }

    static func grouped(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic).locale(Locale(identifier: "zh_Hant_TW")))
    }

    static func money(_ value: Int) -> String { "$\(grouped(value))" }

    /// 帶幣別符號的金額：US$1,234.56、¥120,000
    static func amount(_ value: Double, _ currency: Currency) -> String {
        let n = value.formatted(.number.precision(.fractionLength(0...currency.fractionDigits)).locale(Locale(identifier: "zh_Hant_TW")))
        return "\(currency.symbol)\(n)"
    }

    /// 股數：台股整數，美股可到小數 4 位
    static func shares(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...4)).locale(Locale(identifier: "zh_Hant_TW")))
    }

    static func price(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "zh_Hant_TW")))
    }

    static func percent(_ value: Double, digits: Int = 0) -> String {
        value.formatted(.percent.precision(.fractionLength(digits)))
    }

    /// 2031 年 6 月
    static func yearMonth(_ date: Date) -> String {
        let c = Planner.calendar.dateComponents([.year, .month], from: date)
        return "\(c.year ?? 0) 年 \(c.month ?? 0) 月"
    }

    /// 2029.08
    static func yearDotMonth(_ date: Date) -> String {
        let c = Planner.calendar.dateComponents([.year, .month], from: date)
        return String(format: "%d.%02d", c.year ?? 0, c.month ?? 0)
    }

    /// 毫秒時間 → 12 月 1 日
    static func monthDay(_ ms: Double) -> String {
        let c = Planner.calendar.dateComponents([.month, .day], from: Date(timeIntervalSince1970: ms / 1000))
        return "\(c.month ?? 0) 月 \(c.day ?? 0) 日"
    }

    /// "2027-12-31" → 2027/12/31
    static func day(_ iso: String) -> String { iso.replacingOccurrences(of: "-", with: "/") }

    static func relative(_ ms: Double) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        return date.formatted(.relative(presentation: .named).locale(Locale(identifier: "zh_Hant_TW")))
    }
}
