import Charts
import SwiftUI

/// 總覽頁用到的數字，全部由目前狀態算出
struct Progress {
    let total: Int
    let goal: Int
    let fraction: Double
    let deadline: Date
    let projectedDate: Date?
    let monthsVersusDeadline: Int? // 負 = 比截止日早
    let requiredMonthly: Int
    let planAnchor: (date: Date, value: Double)
    let aheadBy: Int? // 正 = 超前目標路徑（金額）
    let nextMilestone: Milestone?
    let budget: Budget
    var stage: GrowthStage { GrowthStage(fraction: fraction) }

    init(state: HouseholdState, snapshots: [Snapshot], today: Date = .now) {
        let s = state.settings
        let budget = Budget(settings: s, plans: state.plans)
        self.budget = budget
        total = state.totals.total
        goal = s.goalAmount
        fraction = goal > 0 ? min(1, Double(total) / Double(goal)) : 0
        deadline = Planner.date(s.deadline) ?? today
        if let m = budget.monthsToReach(target: Double(goal), from: Double(total), today: today) {
            let date = Planner.calendar.date(byAdding: .month, value: m, to: today) ?? today
            projectedDate = date
            monthsVersusDeadline = Planner.calendar.dateComponents([.month], from: deadline, to: date).month ?? 0
        } else {
            projectedDate = nil
            monthsVersusDeadline = nil
        }
        let left = Planner.months(from: today, to: deadline)
        // 準時達標每月要存多少：基本所需，再把期間內的每年／一次性支出平均攤進去
        let extras = left > 0 ? (1...left).reduce(0) { $0 + budget.extraSpending(monthOffset: $1, from: today) } : 0
        let base = Planner.requiredMonthly(target: Double(goal), pv: Double(total), annualRate: s.returnRate, months: left)
        requiredMonthly = Int(max(0, base + Double(extras) / Double(max(left, 1))).rounded())

        if let first = snapshots.first, let d = Planner.date(first.date) {
            planAnchor = (d, Double(first.total))
            let plan = Planner.planValue(at: today, start: d, startValue: Double(first.total), target: Double(goal), deadline: deadline, annualRate: s.returnRate)
            aheadBy = Planner.months(from: d, to: today) >= 1 ? total - Int(plan.rounded()) : nil
        } else {
            planAnchor = (today, Double(total))
            aheadBy = nil
        }
        let todayIso = Planner.iso(today)
        nextMilestone = state.milestones.first { $0.date >= todayIso }
    }
}

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @State private var updating = false
    @AppStorage("lastSeenStage") private var lastSeenStage = -1
    @State private var celebrate: GrowthStage?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let state = model.state {
                    let p = Progress(state: state, snapshots: model.snapshots)
                    VStack(alignment: .leading, spacing: 16) {
                        header(state)
                        hero(p, state: state)
                        statusBanner(p)
                        NavigationLink { TrendsView() } label: {
                            BrandCard {
                                HStack {
                                    Text("我們的成長").font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                                    Spacer()
                                    Text("完整趨勢").font(.caption).foregroundStyle(Color.cocoaSoft)
                                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.cocoaSoft)
                                }
                                GrowthChart(snapshots: model.snapshots, progress: p, settings: state.settings,
                                            milestones: [], recentMonths: 6, height: 160)
                            }
                        }
                        .buttonStyle(.plain)
                        if let m = p.nextMilestone { milestoneCard(m, total: p.total) }
                        assets(state)
                        Button("每月資產更新") { updating = true }
                            .buttonStyle(PrimaryButtonStyle())
                            .padding(.top, 4)
                        lastUpdated(state)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                    .onAppear { checkStage(p.stage) }
                    .onChange(of: p.stage) { _, new in checkStage(new) }
                }
            }
            .refreshable { await model.refresh() }
            .brandScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $updating) { MonthlyUpdateSheet() }
            .sheet(item: $celebrate) { StageUpSheet(stage: $0) }
        }
    }

    /// 植物長到新階段時慶祝一下（第一次打開只記錄，不跳出來）
    private func checkStage(_ stage: GrowthStage) {
        if lastSeenStage >= 0, stage.rawValue > lastSeenStage { celebrate = stage }
        lastSeenStage = stage.rawValue
    }

    // MARK: 區塊

    private func header(_ state: HouseholdState) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Wordmark(size: 30)
                Spacer()
                MemberAvatars(members: state.members)
            }
            ScreenHeader(eyebrow: "Our Journey", title: "一起，慢慢實現未來。", subtitle: "每一點累積，都值得被記錄。")
        }
        .padding(.top, 8)
    }

    private func hero(_ p: Progress, state: HouseholdState) -> some View {
        BrandCard(fill: .sandSoft, padding: 20) {
            HStack {
                Text(goalTitle(state.settings)).font(.subheadline.weight(.medium)).foregroundStyle(Color.cocoa)
                Spacer()
                Text(p.stage.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.terracotta)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.surface.opacity(0.8), in: Capsule())
            }
            PlantView(stage: p.stage)
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .id(p.stage)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .animation(.spring(duration: 0.6), value: p.stage)
            VStack(spacing: 2) {
                Text(Format.percent(Double(p.total) / Double(max(p.goal, 1)), digits: 1))
                    .font(.figure(40)).foregroundStyle(Color.cocoa)
                Text(Format.money(p.total)).font(.figure(20)).foregroundStyle(Color.cocoa)
                Text(p.stage.line).font(.caption).foregroundStyle(Color.cocoaSoft).padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            StageBar(fraction: p.fraction)
            if let next = p.stage.next {
                let need = Int(Double(p.goal) * next.threshold) - p.total
                Text("再存 \(Format.wan(max(0, need))) 就會\(next == .bloom ? "開花" : "進入「\(next.name)」")")
                    .font(.caption).foregroundStyle(Color.cocoaSoft)
                    .frame(maxWidth: .infinity)
            }
            Rectangle().fill(Color.cocoa.opacity(0.12)).frame(height: 1)
            HStack(alignment: .top) {
                stat(title: "距離目標還差", value: p.total >= p.goal ? "已達成 🎉" : Format.money(p.goal - p.total))
                Spacer()
                stat(title: "預計達標", value: p.projectedDate.map(Format.yearDotMonth) ?? "—", alignment: .trailing)
            }
        }
    }

    private func stat(title: String, value: String, alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Color.cocoaSoft)
            Text(value).font(.figure(17)).foregroundStyle(Color.cocoa)
        }
    }

    private func goalTitle(_ s: Settings) -> String {
        let year = Planner.date(s.deadline).map { Planner.calendar.component(.year, from: $0) } ?? 0
        return "\(year) 年前的 \(Format.wan(s.goalAmount))"
    }

    @ViewBuilder
    private func statusBanner(_ p: Progress) -> some View {
        if let diff = p.monthsVersusDeadline {
            let early = diff <= 0
            HStack(spacing: 14) {
                Image(systemName: early ? "leaf.fill" : "drop.fill")
                    .font(.title3)
                    .foregroundStyle(early ? Color.sage : Color.late)
                    .frame(width: 40, height: 40)
                    .background(Color.surface.opacity(0.7), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(early ? (diff == 0 ? "我們正好照著計畫走" : "我們比計畫超前 \(-diff) 個月") : "照目前速度，會晚 \(diff) 個月")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.cocoa)
                    Text(early ? "一起累積，正在慢慢開花結果。"
                               : "每月多存 \(Format.wan(max(0, p.requiredMonthly - p.budget.monthlySaving))) 就能準時達標。")
                        .font(.caption)
                        .foregroundStyle(Color.cocoaSoft)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(early ? Color.sageSoft : Color.sandSoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func milestoneCard(_ m: Milestone, total: Int) -> some View {
        BrandCard {
            CardTitle(text: "下一個小目標", trailing: Format.day(m.date))
            HStack(alignment: .firstTextBaseline) {
                Text(m.label.isEmpty ? "存到 \(Format.wan(m.amount))" : m.label)
                    .font(.headline).foregroundStyle(Color.cocoa)
                Spacer()
                Text(total >= m.amount ? "已達成" : "還差 \(Format.wan(m.amount - total))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(total >= m.amount ? Color.sage : Color.terracotta)
            }
            BrandProgressBar(fraction: Double(total) / Double(max(m.amount, 1)))
        }
    }

    private func assets(_ state: HouseholdState) -> some View {
        let t = state.totals
        let tiles: [(AccountKind, Int, Color, Color)] = [
            (.cash, t.cash, .sandSoft, .terracotta), (.deposit, t.deposit, .sandSoft, .terracotta),
            (.tw_stock, t.twStock, .sageSoft, .sage), (.us_stock, t.usStock, .sageSoft, .sage),
        ].filter { kind, value, _, _ in value != 0 || state.accounts.contains { $0.kind == kind } }
        return VStack(alignment: .leading, spacing: 10) {
            Text("共同累積的資產").font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa).padding(.top, 4)
            LazyVGrid(columns: [GridItem(spacing: 12), GridItem(spacing: 12)], spacing: 12) {
                ForEach(tiles, id: \.0) { kind, value, fill, tint in
                    assetTile(icon: kind.icon, title: kind.shortLabel, value: value, fill: fill, tint: tint)
                }
            }
        }
    }

    private func assetTile(icon: String, title: String, value: Int, fill: Color, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint).frame(height: 22)
            Text(title).font(.caption).foregroundStyle(Color.cocoaSoft)
            Text(Format.money(value)).font(.figure(18)).foregroundStyle(Color.cocoa).minimumScaleFactor(0.7).lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func lastUpdated(_ state: HouseholdState) -> some View {
        if let last = state.lastUpdate {
            Text("上次更新：\(Format.monthDay(last.at))\(last.by.isEmpty ? "" : " · \(last.by)")")
                .font(.caption)
                .foregroundStyle(Color.cocoaSoft)
                .frame(maxWidth: .infinity)
        }
    }
}

/// 進度條上標出每個成長階段
struct StageBar: View {
    var fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.sand.opacity(0.6))
                Capsule().fill(Color.terracotta).frame(width: geo.size.width * max(0, min(1, fraction)))
                ForEach(GrowthStage.allCases.dropFirst().dropLast(), id: \.self) { s in
                    Circle()
                        .fill(fraction >= s.threshold ? Color.surface : Color.sand)
                        .frame(width: 6, height: 6)
                        .position(x: geo.size.width * s.threshold, y: geo.size.height / 2)
                }
            }
        }
        .frame(height: 10)
    }
}

extension GrowthStage: Identifiable { var id: Int { rawValue } }

/// 進入新階段的慶祝畫面
struct StageUpSheet: View {
    let stage: GrowthStage
    @Environment(\.dismiss) private var dismiss
    @State private var grown = false

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            PlantView(stage: stage)
                .frame(width: 220, height: 220)
                .scaleEffect(grown ? 1 : 0.6)
                .opacity(grown ? 1 : 0.3)
            Text(stage == .bloom ? "開花了！" : "長大了！").font(.brandSerif(32)).foregroundStyle(Color.cocoa)
            Text("我們的存錢小樹進入「\(stage.name)」").font(.headline).foregroundStyle(Color.cocoa)
            Text(stage.line).font(.subheadline).foregroundStyle(Color.cocoaSoft)
            Spacer()
            Button("繼續一起努力") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        }
        .padding(28)
        .background(Color.oat.ignoresSafeArea())
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.4)) { grown = true } }
    }
}

// MARK: - 共用圖表元件

/// 上半圓進度
struct HalfGauge: View {
    var fraction: Double
    var lineWidth: CGFloat = 18

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width / 2, geo.size.height) - lineWidth / 2
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height - 2)
            ZStack {
                arc(center: c, radius: r, to: 1).stroke(Color.sand.opacity(0.7), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                arc(center: c, radius: r, to: max(0.001, min(1, fraction)))
                    .stroke(Color.terracotta, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            }
        }
    }

    private func arc(center: CGPoint, radius: CGFloat, to t: Double) -> Path {
        Path { p in
            p.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * t), clockwise: false)
        }
    }
}

struct BrandProgressBar: View {
    var fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.sand.opacity(0.5))
                Capsule().fill(Color.terracotta).frame(width: geo.size.width * max(0, min(1, fraction)))
            }
        }
        .frame(height: 8)
    }
}

/// 實際資產（實線＋漸層）與目標路徑（虛線）
struct GrowthChart: View {
    let snapshots: [Snapshot]
    let progress: Progress
    let settings: Settings
    var milestones: [Milestone] = []
    var recentMonths: Int? = nil
    var height: CGFloat = 200

    private struct Pt: Identifiable { let date: Date; let wan: Double; var id: Date { date } }

    var body: some View {
        let start = windowStart
        let actual = snapshots.compactMap { s -> Pt? in
            guard let d = Planner.date(s.date), d >= start else { return nil }
            return Pt(date: d, wan: Double(s.total) / 10_000)
        }
        let end = recentMonths == nil ? progress.deadline : Date.now
        let plan = planPoints(from: start, to: end)
        let marks = milestones.compactMap { m -> Pt? in Planner.date(m.date).map { Pt(date: $0, wan: Double(m.amount) / 10_000) } }
        let domain = yDomain(actual.map(\.wan) + plan.map(\.wan) + marks.map(\.wan))

        VStack(alignment: .leading, spacing: 10) {
            if actual.isEmpty {
                Text("更新一次銀行餘額或持股後，這裡會開始畫出你們的成長。")
                    .font(.caption).foregroundStyle(Color.cocoaSoft)
            }
            Chart {
                ForEach(actual) { pt in
                    AreaMark(x: .value("日期", pt.date), yStart: .value("底", domain.lowerBound), yEnd: .value("萬", pt.wan))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [Color.terracotta.opacity(0.22), Color.terracotta.opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("日期", pt.date), y: .value("萬", pt.wan), series: .value("線", "實際"))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Color.terracotta)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                if let last = actual.last {
                    PointMark(x: .value("日期", last.date), y: .value("萬", last.wan))
                        .foregroundStyle(Color.terracotta)
                        .symbolSize(50)
                }
                ForEach(plan) { pt in
                    LineMark(x: .value("日期", pt.date), y: .value("萬", pt.wan), series: .value("線", "目標"))
                        .foregroundStyle(Color.sage)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
                ForEach(marks) { pt in
                    PointMark(x: .value("日期", pt.date), y: .value("萬", pt.wan))
                        .symbol(.diamond)
                        .foregroundStyle(Color.gold)
                }
            }
            .chartYScale(domain: domain)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine().foregroundStyle(Color.line)
                    AxisValueLabel { if let n = v.as(Double.self) { Text("\(Int(n))萬").font(.caption2).foregroundStyle(Color.cocoaSoft) } }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: recentMonths ?? 5)) { v in
                    AxisValueLabel {
                        if let d = v.as(Date.self) {
                            Text(recentMonths == nil ? "\(Planner.calendar.component(.year, from: d))" : "\(Planner.calendar.component(.month, from: d))月")
                                .font(.caption2).foregroundStyle(Color.cocoaSoft)
                        }
                    }
                }
            }
            .frame(height: height)

            HStack(spacing: 16) {
                legend(.terracotta, "實際資產")
                legend(.sage, "目標路徑", dashed: true)
                if !marks.isEmpty { legend(.gold, "小目標") }
            }
            .font(.caption2)
            .frame(maxWidth: .infinity)
        }
    }

    /// Y 軸只看資料範圍（上下留一點空間），曲線起伏才看得出來
    private func yDomain(_ values: [Double]) -> ClosedRange<Double> {
        guard let lo = values.min(), let hi = values.max() else { return 0...100 }
        let pad = max((hi - lo) * 0.15, 10)
        return max(0, lo - pad)...(hi + pad)
    }

    private var windowStart: Date {
        guard let n = recentMonths else { return progress.planAnchor.date }
        let cut = Planner.calendar.date(byAdding: .month, value: -n, to: .now) ?? .now
        return max(cut, progress.planAnchor.date)
    }

    private func planPoints(from start: Date, to end: Date) -> [Pt] {
        let months = Planner.months(from: start, to: end)
        let step = max(1, months / 40)
        var pts: [Pt] = []
        for m in stride(from: 0, through: months, by: step) {
            guard let d = Planner.calendar.date(byAdding: .month, value: m, to: start) else { continue }
            let v = Planner.planValue(at: d, start: progress.planAnchor.date, startValue: progress.planAnchor.value,
                                      target: Double(progress.goal), deadline: progress.deadline, annualRate: settings.returnRate)
            pts.append(Pt(date: d, wan: v / 10_000))
        }
        if recentMonths == nil { pts.append(Pt(date: progress.deadline, wan: Double(progress.goal) / 10_000)) }
        else if let last = pts.last, last.date < end {
            let v = Planner.planValue(at: end, start: progress.planAnchor.date, startValue: progress.planAnchor.value,
                                      target: Double(progress.goal), deadline: progress.deadline, annualRate: settings.returnRate)
            pts.append(Pt(date: end, wan: v / 10_000))
        }
        return pts
    }

    private func legend(_ color: Color, _ text: String, dashed: Bool = false) -> some View {
        HStack(spacing: 5) {
            if dashed {
                Capsule().strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).frame(width: 14, height: 4)
            } else {
                Circle().fill(color).frame(width: 7, height: 7)
            }
            Text(text).foregroundStyle(Color.cocoaSoft)
        }
    }
}
