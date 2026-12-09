import SwiftUI

/// 趨勢：完整的成長曲線與每月紀錄
struct TrendsView: View {
    @Environment(AppModel.self) private var model
    @State private var range: Range = .sixMonths

    enum Range: String, CaseIterable, Identifiable {
        case sixMonths = "6 個月", year = "1 年", all = "到目標"
        var id: String { rawValue }
        var months: Int? { switch self { case .sixMonths: 6; case .year: 12; case .all: nil } }
    }

    var body: some View {
        ScrollView {
                if let state = model.state {
                    let p = Progress(state: state, snapshots: model.snapshots)
                    VStack(alignment: .leading, spacing: 16) {
                        ScreenHeader(eyebrow: "Growth", title: "我們的成長", subtitle: "實線是實際累積，虛線是準時達標要走的路。")
                            .padding(.top, 8)

                        Picker("期間", selection: $range) {
                            ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)

                        BrandCard {
                            GrowthChart(snapshots: model.snapshots, progress: p, settings: state.settings,
                                        milestones: range == .all ? state.milestones : [], recentMonths: range.months, height: 240)
                        }

                        HStack(spacing: 12) {
                            statTile("比目標路徑", value: p.aheadBy.map { ($0 >= 0 ? "超前 " : "落後 ") + Format.wan(abs($0)) } ?? "累積中",
                                     fill: (p.aheadBy ?? 0) >= 0 ? .sageSoft : .sandSoft)
                            statTile("準時達標每月需存", value: Format.wan(p.requiredMonthly), fill: .sandSoft)
                        }

                        monthlyHistory
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
        .refreshable { await model.refresh() }
        .brandScreen()
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statTile(_ title: String, value: String, fill: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(Color.cocoaSoft)
            Text(value).font(.figure(18)).foregroundStyle(Color.cocoa).minimumScaleFactor(0.7).lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// 每個月取最後一筆快照
    private var monthEnds: [Snapshot] {
        var byMonth: [String: Snapshot] = [:]
        for s in model.snapshots { byMonth[String(s.date.prefix(7))] = s }
        return byMonth.keys.sorted(by: >).compactMap { byMonth[$0] }
    }

    @ViewBuilder
    private var monthlyHistory: some View {
        let rows = monthEnds
        if !rows.isEmpty {
            BrandCard {
                CardTitle(text: "每月紀錄")
                ForEach(Array(rows.enumerated()), id: \.element.date) { i, s in
                    let prev = i + 1 < rows.count ? rows[i + 1].total : nil
                    HStack {
                        Text(monthLabel(s.date)).font(.subheadline).foregroundStyle(Color.cocoa)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Format.money(s.total)).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Color.cocoa)
                            if let prev {
                                let d = s.total - prev
                                Text("\(d >= 0 ? "+" : "")\(Format.wan(d))").font(.caption.monospacedDigit()).foregroundStyle(Color.gain(d))
                            }
                        }
                    }
                    if i < rows.count - 1 { Divider().overlay(Color.line) }
                }
            }
        }
    }

    private func monthLabel(_ iso: String) -> String {
        let parts = iso.split(separator: "-")
        guard parts.count >= 2, let m = Int(parts[1]) else { return iso }
        return "\(parts[0]) 年 \(m) 月"
    }
}
