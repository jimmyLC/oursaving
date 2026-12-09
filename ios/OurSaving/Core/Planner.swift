import Foundation

/// 存錢計算（純函式，方便測試）。月利率 = 年報酬率 / 12，每月月底存入。
enum Planner {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func date(_ iso: String) -> Date? { dayFormatter.date(from: iso) }
    static func iso(_ date: Date) -> String { dayFormatter.string(from: date) }

    /// 現值 pv、每月存 pmt、經過 months 個月後的金額
    static func futureValue(pv: Double, pmt: Double, annualRate: Double, months: Int) -> Double {
        guard months > 0 else { return pv }
        let r = annualRate / 12
        if abs(r) < 1e-12 { return pv + pmt * Double(months) }
        let g = pow(1 + r, Double(months))
        return pv * g + pmt * (g - 1) / r
    }

    /// 要在 months 個月後到 target，每月要存多少（可能為負＝不用再存也會到）
    static func requiredMonthly(target: Double, pv: Double, annualRate: Double, months: Int) -> Double {
        guard months > 0 else { return max(0, target - pv) }
        let r = annualRate / 12
        if abs(r) < 1e-12 { return (target - pv) / Double(months) }
        let g = pow(1 + r, Double(months))
        return (target - pv * g) * r / (g - 1)
    }

    /// 幾個月後會到 target；100 年內到不了回 nil
    static func monthsToReach(target: Double, pv: Double, pmt: Double, annualRate: Double) -> Int? {
        if pv >= target { return 0 }
        let r = annualRate / 12
        var value = pv
        for month in 1...1200 {
            value = value * (1 + r) + pmt
            if value >= target { return month }
        }
        return nil
    }

    /// from 到 to 之間經過的完整月數（to 早於 from 時為 0）
    static func months(from: Date, to: Date) -> Int {
        max(0, calendar.dateComponents([.month], from: from, to: to).month ?? 0)
    }

    /// 目標路徑：從起點 (start, startValue) 出發，照「準時達標所需的每月存款」走，在 date 時應有的金額。
    static func planValue(at date: Date, start: Date, startValue: Double, target: Double, deadline: Date, annualRate: Double) -> Double {
        let total = months(from: start, to: deadline)
        let pmt = requiredMonthly(target: target, pv: startValue, annualRate: annualRate, months: total)
        let elapsed = min(months(from: start, to: date), total)
        return futureValue(pv: startValue, pmt: pmt, annualRate: annualRate, months: elapsed)
    }

    /// 建議的每年底小目標：今天之後、截止日之前的每個 12/31，金額照目標路徑，取到萬元。
    static func suggestedMilestones(today: Date, current: Double, target: Double, deadline: Date, annualRate: Double) -> [(date: String, amount: Int)] {
        let year = calendar.component(.year, from: today)
        let deadlineYear = calendar.component(.year, from: deadline)
        guard year <= deadlineYear else { return [] }
        var result: [(String, Int)] = []
        for y in year...deadlineYear {
            guard let yearEnd = calendar.date(from: DateComponents(year: y, month: 12, day: 31)),
                  yearEnd > today, yearEnd < deadline else { continue }
            let v = planValue(at: yearEnd, start: today, startValue: current, target: target, deadline: deadline, annualRate: annualRate)
            result.append((iso(yearEnd), Int((v / 10_000).rounded()) * 10_000))
        }
        return result
    }
}
