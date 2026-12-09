import XCTest
@testable import OurSaving

final class PlannerTests: XCTestCase {
    func testFutureValueMatchesEarlierPlan() {
        // 100 萬起、每月 10 萬、6%、60 個月 ≈ 832.6 萬（規劃時的試算）
        let v = Planner.futureValue(pv: 1_000_000, pmt: 100_000, annualRate: 0.06, months: 60)
        XCTAssertEqual(v / 10_000, 832.6, accuracy: 0.5)
        XCTAssertEqual(Planner.futureValue(pv: 100, pmt: 10, annualRate: 0, months: 5), 150)
    }

    func testRequiredMonthlyRoundTrips() {
        let pmt = Planner.requiredMonthly(target: 10_000_000, pv: 1_000_000, annualRate: 0.06, months: 60)
        XCTAssertEqual(pmt, 124_000, accuracy: 1_000) // 規劃時算的約 12.4 萬
        XCTAssertEqual(Planner.futureValue(pv: 1_000_000, pmt: pmt, annualRate: 0.06, months: 60), 10_000_000, accuracy: 1)
    }

    func testMonthsToReach() {
        XCTAssertEqual(Planner.monthsToReach(target: 100, pv: 100, pmt: 0, annualRate: 0.06), 0)
        XCTAssertEqual(Planner.monthsToReach(target: 1000, pv: 0, pmt: 100, annualRate: 0), 10)
        XCTAssertNil(Planner.monthsToReach(target: 1_000_000, pv: 0, pmt: 0, annualRate: 0))
        // 100 萬起、每月 10 萬、6%：約 72 個月（41 歲）達標
        let m = Planner.monthsToReach(target: 10_000_000, pv: 1_000_000, pmt: 100_000, annualRate: 0.06)!
        XCTAssertTrue((71...73).contains(m))
    }

    func testSuggestedMilestonesAreYearEndsBeforeDeadline() {
        let today = Planner.date("2026-12-09")!
        let deadline = Planner.date("2031-06-30")!
        let items = Planner.suggestedMilestones(today: today, current: 1_000_000, target: 10_000_000, deadline: deadline, annualRate: 0.06)
        XCTAssertEqual(items.map(\.date), ["2026-12-31", "2027-12-31", "2028-12-31", "2029-12-31", "2030-12-31"])
        XCTAssertTrue(items.allSatisfy { $0.amount % 10_000 == 0 })
        XCTAssertEqual(items.map(\.amount), items.map(\.amount).sorted())
        XCTAssertLessThan(items.last!.amount, 10_000_000)
    }

    func testWanFormatting() {
        XCTAssertEqual(Format.wan(6_123_000), "612.3 萬")
        XCTAssertEqual(Format.wan(10_000_000), "1000 萬")
        XCTAssertEqual(Format.wan(5_000), "5,000 元")
        XCTAssertEqual(Format.wan(-1_200_000), "-120 萬")
    }
}
