import XCTest
@testable import OurSaving

final class BudgetTests: XCTestCase {
    let settings = Settings(goalAmount: 10_000_000, deadline: "2031-06-30", returnRate: 0.06, monthlyIncome: 150_000,
                            monthlyExpense: 50_000, reserveMonths: 6, liquidMonths: 1)
    let today = Planner.date("2026-12-10")!

    func plans() -> [ExpensePlan] {
        [ExpensePlan(id: "1", name: "房租", amount: 25_000, frequency: .monthly, month: nil, date: nil),
         ExpensePlan(id: "2", name: "生活費", amount: 30_000, frequency: .monthly, month: nil, date: nil),
         ExpensePlan(id: "3", name: "出國", amount: 150_000, frequency: .yearly, month: 7, date: nil),
         ExpensePlan(id: "4", name: "買車", amount: 800_000, frequency: .once, month: nil, date: "2027-06-15"),
         ExpensePlan(id: "5", name: "很久以後", amount: 1_000_000, frequency: .once, month: nil, date: "2029-01-01")]
    }

    func testMonthlyFixedAndSaving() {
        let b = Budget(settings: settings, plans: plans())
        XCTAssertEqual(b.monthlyFixed, 55_000)
        XCTAssertEqual(b.monthlySaving, 95_000)
        // 沒有每月計畫時用設定的生活費
        XCTAssertEqual(Budget(settings: settings, plans: []).monthlyFixed, 50_000)
    }

    func testExtraSpendingByMonth() {
        let b = Budget(settings: settings, plans: plans())
        XCTAssertEqual(b.extraSpending(monthOffset: 6, from: today), 800_000) // 2027-06
        XCTAssertEqual(b.extraSpending(monthOffset: 7, from: today), 150_000) // 2027-07
        XCTAssertEqual(b.extraSpending(monthOffset: 1, from: today), 0)
        XCTAssertEqual(b.upcoming12(from: today), 950_000) // 不含 2029 的
        XCTAssertEqual(b.upcomingItems(from: today).map(\.plan.name), ["買車", "出國"])
    }

    func testOneOffSpendingDelaysTheGoal() {
        let none = Budget(settings: settings, plans: [plans()[0], plans()[1]]).monthsToReach(target: 10_000_000, from: 1_000_000, today: today)!
        let withCar = Budget(settings: settings, plans: plans()).monthsToReach(target: 10_000_000, from: 1_000_000, today: today)!
        XCTAssertGreaterThan(withCar, none)
    }

    func testAllocation() {
        let b = Budget(settings: settings, plans: plans())
        let totals = Totals(total: 5_000_000, cash: 2_000_000, deposit: 300_000, twStock: 2_000_000, usStock: 700_000, byOwner: [:])
        let a = Allocation(totals: totals, budget: b, today: today)
        XCTAssertEqual(a.liquid.target, 55_000 + 950_000)
        XCTAssertEqual(a.liquid.actual, 1_005_000)
        XCTAssertEqual(a.emergency.target, 330_000)
        XCTAssertEqual(a.emergency.actual, 2_000_000 - 1_005_000 + 300_000)
        XCTAssertEqual(a.invest.actual, 2_700_000)
        XCTAssertEqual(a.movable, 2_300_000 - 1_335_000)
    }

    func testGrowthStages() {
        XCTAssertEqual(GrowthStage(fraction: 0), .seed)
        XCTAssertEqual(GrowthStage(fraction: 0.1), .sprout)
        XCTAssertEqual(GrowthStage(fraction: 0.537), .seedling)
        XCTAssertEqual(GrowthStage(fraction: 0.6), .growing)
        XCTAssertEqual(GrowthStage(fraction: 0.95), .bud)
        XCTAssertEqual(GrowthStage(fraction: 1), .bloom)
    }
}
