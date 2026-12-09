import Foundation

/// 收支與資金分配的計算（純函式，方便測試）
/// 規則（2026-12-10 與使用者確認）：
/// - 每月可存 = 每月收入 − 每月固定支出
/// - 每年／一次性支出：在發生的那個月從存款扣掉，影響預計達標日
/// - 隨時可動用 = liquidMonths 個月生活費 + 未來 12 個月的每年／一次性支出
/// - 緊急預備金 = reserveMonths 個月生活費
/// - 投資 = 其餘全部
/// 這些數字照使用者自己設定的規則算出，不是投資建議。
struct Budget {
    let settings: Settings
    let plans: [ExpensePlan]

    /// 每月固定支出（沒有建任何每月計畫時，用設定裡的每月生活費）
    var monthlyFixed: Int {
        let monthly = plans.filter { $0.frequency == .monthly }
        return monthly.isEmpty ? settings.monthlyExpense : monthly.reduce(0) { $0 + $1.amount }
    }

    var hasMonthlyPlans: Bool { plans.contains { $0.frequency == .monthly } }

    /// 每月可存
    var monthlySaving: Int { settings.monthlyIncome - monthlyFixed }

    /// 從 today 起第 m 個月（m = 1 是下個月）要付的每年／一次性支出
    func extraSpending(monthOffset m: Int, from today: Date) -> Int {
        guard let d = Planner.calendar.date(byAdding: .month, value: m, to: today) else { return 0 }
        let c = Planner.calendar.dateComponents([.year, .month], from: d)
        var sum = 0
        for p in plans {
            switch p.frequency {
            case .monthly:
                continue
            case .yearly:
                if p.month == c.month { sum += p.amount }
            case .once:
                if let date = p.date.flatMap(Planner.date) {
                    let pc = Planner.calendar.dateComponents([.year, .month], from: date)
                    if pc.year == c.year && pc.month == c.month { sum += p.amount }
                }
            }
        }
        return sum
    }

    /// 未來 12 個月（含本月剩下的）每年／一次性支出合計
    func upcoming12(from today: Date) -> Int {
        (0..<12).reduce(0) { $0 + extraSpending(monthOffset: $1, from: today) }
    }

    /// 未來 12 個月要付的項目（依時間排序）
    func upcomingItems(from today: Date) -> [(date: Date, plan: ExpensePlan)] {
        var items: [(Date, ExpensePlan)] = []
        for m in 0..<12 {
            guard let d = Planner.calendar.date(byAdding: .month, value: m, to: today) else { continue }
            let c = Planner.calendar.dateComponents([.year, .month], from: d)
            for p in plans {
                switch p.frequency {
                case .monthly: continue
                case .yearly:
                    if p.month == c.month, let first = Planner.calendar.date(from: DateComponents(year: c.year, month: c.month, day: 1)) {
                        items.append((first, p))
                    }
                case .once:
                    if let date = p.date.flatMap(Planner.date) {
                        let pc = Planner.calendar.dateComponents([.year, .month], from: date)
                        if pc.year == c.year && pc.month == c.month { items.append((date, p)) }
                    }
                }
            }
        }
        return items.sorted { $0.0 < $1.0 }
    }

    /// 照每月存款與支出計畫逐月模擬，幾個月後到 target（100 年內到不了回 nil）
    func monthsToReach(target: Double, from pv: Double, today: Date = .now) -> Int? {
        if pv >= target { return 0 }
        let r = settings.returnRate / 12
        var value = pv
        for m in 1...1200 {
            value = value * (1 + r) + Double(monthlySaving) - Double(extraSpending(monthOffset: m, from: today))
            if value >= target { return m }
        }
        return nil
    }
}

/// 資金分配：隨時可動用／緊急預備金／投資
struct Allocation {
    struct Bucket: Identifiable {
        let id: String
        let title: String
        let note: String
        let target: Int
        let actual: Int
        var gap: Int { actual - target }
    }

    let total: Int
    let liquid: Bucket
    let emergency: Bucket
    let invest: Bucket
    /// 現金類（活存＋定存）比建議多出來、可以考慮拿去投資的錢；負數＝現金類不足
    let movable: Int

    init(totals: Totals, budget: Budget, today: Date = .now) {
        total = totals.total
        let fixed = budget.monthlyFixed
        let liquidTarget = budget.settings.liquidMonths * fixed + budget.upcoming12(from: today)
        let emergencyTarget = budget.settings.reserveMonths * fixed
        let investTarget = max(0, totals.total - liquidTarget - emergencyTarget)

        // 現金先放「隨時可動用」，剩下的和定存算「緊急預備金」
        let liquidActual = min(totals.cash, liquidTarget)
        let emergencyActual = totals.cash - liquidActual + totals.deposit
        let investActual = totals.twStock + totals.usStock

        liquid = Bucket(id: "liquid", title: "隨時可動用", note: "\(budget.settings.liquidMonths) 個月生活費＋未來 12 個月的大額支出",
                        target: liquidTarget, actual: liquidActual)
        emergency = Bucket(id: "emergency", title: "緊急預備金", note: "\(budget.settings.reserveMonths) 個月生活費",
                           target: emergencyTarget, actual: emergencyActual)
        invest = Bucket(id: "invest", title: "投資", note: "其餘全部", target: investTarget, actual: investActual)
        movable = (totals.cash + totals.deposit) - (liquidTarget + emergencyTarget)
    }

    var buckets: [Bucket] { [liquid, emergency, invest] }
}

/// 種子成長階段
enum GrowthStage: Int, CaseIterable {
    case seed, sprout, seedling, growing, bud, bloom

    init(fraction: Double) {
        switch fraction {
        case ..<0.10: self = .seed
        case ..<0.30: self = .sprout
        case ..<0.60: self = .seedling
        case ..<0.90: self = .growing
        case ..<1.0: self = .bud
        default: self = .bloom
        }
    }

    var name: String {
        switch self {
        case .seed: "種子"
        case .sprout: "冒芽"
        case .seedling: "幼苗"
        case .growing: "茁壯"
        case .bud: "結花苞"
        case .bloom: "開花"
        }
    }

    var line: String {
        switch self {
        case .seed: "種子已經埋下，開始澆水吧。"
        case .sprout: "冒出第一個小芽了。"
        case .seedling: "一起累積，正在慢慢長大。"
        case .growing: "枝葉越來越茂盛了。"
        case .bud: "花苞出現了，就差最後一段。"
        case .bloom: "開花了！我們做到了。"
        }
    }

    /// 進入這個階段的百分比
    var threshold: Double { [0, 0.10, 0.30, 0.60, 0.90, 1.0][rawValue] }
    var next: GrowthStage? { GrowthStage(rawValue: rawValue + 1) }
}
