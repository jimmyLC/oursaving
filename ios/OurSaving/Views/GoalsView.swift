import SwiftUI

/// 目標：大目標設定 + 小目標清單
struct GoalsView: View {
    @Environment(AppModel.self) private var model
    @State private var editingGoal = false
    @State private var editing: Milestone?
    @State private var adding = false
    @State private var confirmSuggest = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let state = model.state {
                    let s = state.settings
                    let total = state.totals.total
                    VStack(alignment: .leading, spacing: 16) {
                        ScreenHeader(eyebrow: "Our Goal", title: "我們要去的地方", subtitle: "大目標之外，再放幾個小小的里程碑。")
                            .padding(.top, 8)

                        BrandCard(fill: .sandSoft, padding: 20) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("大目標").font(.caption).foregroundStyle(Color.cocoaSoft)
                                    Text(Format.wan(s.goalAmount)).font(.figure(30)).foregroundStyle(Color.cocoa)
                                    Text("\(Format.day(s.deadline)) 前").font(.subheadline).foregroundStyle(Color.cocoaSoft)
                                }
                                Spacer()
                                BrandMark(showStar: true).frame(width: 64)
                            }
                            BrandProgressBar(fraction: Double(total) / Double(max(s.goalAmount, 1)))
                            HStack {
                                detail("每月可存", Format.wan(Budget(settings: s, plans: state.plans).monthlySaving))
                                Spacer()
                                detail("預期年報酬", Format.percent(s.returnRate, digits: 1), trailing: true)
                            }
                            Button("調整目標") { editingGoal = true }
                                .buttonStyle(SecondaryButtonStyle(fill: .surface))
                        }

                        HStack {
                            Text("小目標").font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                            Spacer()
                            Button { adding = true } label: { Label("新增", systemImage: "plus") }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.terracotta)
                        }
                        .padding(.top, 4)

                        if state.milestones.isEmpty {
                            BrandCard {
                                Text("還沒有小目標。可以讓 gather 依你們的大目標，建議每年年底該存到多少。")
                                    .font(.subheadline).foregroundStyle(Color.cocoaSoft)
                            }
                        } else {
                            VStack(spacing: 10) {
                                ForEach(state.milestones) { m in milestoneRow(m, total: total) }
                            }
                        }

                        Button { confirmSuggest = true } label: { Label("依大目標建議每年底的小目標", systemImage: "sparkles") }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
            .brandScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $editingGoal) { if let s = model.state?.settings { GoalEditor(settings: s) } }
            .sheet(item: $editing) { MilestoneEditor(existing: $0) }
            .sheet(isPresented: $adding) { MilestoneEditor(existing: nil) }
            .confirmationDialog("新增建議的小目標？", isPresented: $confirmSuggest, titleVisibility: .visible) {
                Button("新增") { Task { await addSuggestions() } }
            } message: {
                Text(suggestionPreview())
            }
        }
    }

    private func detail(_ title: String, _ value: String, trailing: Bool = false) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Color.cocoaSoft)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
        }
    }

    private func milestoneRow(_ m: Milestone, total: Int) -> some View {
        let done = total >= m.amount
        return Button { editing = m } label: {
            HStack(spacing: 14) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(done ? Color.sage : Color.sand)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(m.label.isEmpty ? Format.day(m.date) : m.label).font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                        Spacer()
                        Text(Format.wan(m.amount)).font(.subheadline.monospacedDigit()).foregroundStyle(Color.cocoa)
                    }
                    BrandProgressBar(fraction: Double(total) / Double(max(m.amount, 1)))
                    Text(done ? "已達成" : "\(Format.day(m.date)) 前・還差 \(Format.wan(m.amount - total))")
                        .font(.caption).foregroundStyle(Color.cocoaSoft)
                }
            }
            .padding(16)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("刪除", role: .destructive) { Task { await model.deleteMilestone(m.id) } }
        }
    }

    private func suggestions() -> [(date: String, amount: Int)] {
        guard let state = model.state, let deadline = Planner.date(state.settings.deadline) else { return [] }
        let existing = Set(state.milestones.map(\.date))
        return Planner.suggestedMilestones(today: .now, current: Double(state.totals.total), target: Double(state.settings.goalAmount),
                                           deadline: deadline, annualRate: state.settings.returnRate)
            .filter { !existing.contains($0.date) }
    }

    private func suggestionPreview() -> String {
        let items = suggestions()
        if items.isEmpty { return "沒有可以新增的年底小目標" }
        return items.map { "\(Format.day($0.date))：\(Format.wan($0.amount))" }.joined(separator: "\n")
    }

    private func addSuggestions() async {
        let items = suggestions().map { (date: $0.date, amount: $0.amount, label: "\($0.date.prefix(4)) 年底") }
        if !items.isEmpty { _ = await model.addMilestones(items) }
    }
}

struct GoalEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let settings: Settings

    @State private var goalWan = 1000
    @State private var deadline = Date.now
    @State private var ratePercent = 6.0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $goalWan, in: 100...100_000, step: 50) {
                        LabeledContent("目標金額", value: "\(goalWan) 萬")
                    }
                    DatePicker("截止日", selection: $deadline, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "zh_Hant_TW"))
                }
                Section {
                    Stepper(value: $ratePercent, in: 0...15, step: 0.5) {
                        LabeledContent("預期年報酬率", value: "\(Format.price(ratePercent))%")
                    }
                } footer: {
                    Text("只用來估算預計達標日。報酬率不是保證的，抓保守一點比較安全。每月收入在「規劃」調整。")
                }
            }
            .foregroundStyle(Color.cocoa)
            .brandScreen()
            .navigationTitle("調整目標")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        Task {
                            let ok = await model.updateSettings([
                                "goalAmount": goalWan * 10_000,
                                "deadline": Planner.iso(deadline),
                                "returnRate": (ratePercent / 100 * 1000).rounded() / 1000,
                            ])
                            if ok { dismiss() }
                        }
                    }
                    .disabled(model.busy)
                }
            }
            .onAppear {
                goalWan = settings.goalAmount / 10_000
                deadline = Planner.date(settings.deadline) ?? .now
                ratePercent = settings.returnRate * 100
            }
        }
    }
}

struct MilestoneEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let existing: Milestone?
    @State private var date = Date.now
    @State private var amountWan = ""
    @State private var label = ""
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("日期", selection: $date, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "zh_Hant_TW"))
                TextField("金額（萬）", text: $amountWan).keyboardType(.decimalPad)
                TextField("名稱（可不填）", text: $label)
                if existing != nil {
                    Button("刪除這個小目標", role: .destructive) { confirmDelete = true }
                }
            }
            .brandScreen()
            .navigationTitle(existing == nil ? "新增小目標" : "編輯小目標")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        guard let w = Double(amountWan), w > 0 else { return }
                        let amount = Int((w * 10_000).rounded())
                        Task {
                            let iso = Planner.iso(date)
                            let ok = if let existing {
                                await model.updateMilestone(id: existing.id, date: iso, amount: amount, label: label)
                            } else {
                                await model.addMilestones([(date: iso, amount: amount, label: label)])
                            }
                            if ok { dismiss() }
                        }
                    }
                    .disabled((Double(amountWan) ?? 0) <= 0 || model.busy)
                }
            }
            .confirmationDialog("刪除這個小目標？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("刪除", role: .destructive) {
                    Task {
                        if let existing { await model.deleteMilestone(existing.id) }
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let existing {
                    date = Planner.date(existing.date) ?? .now
                    amountWan = Format.price(Double(existing.amount) / 10_000).replacingOccurrences(of: ",", with: "")
                    label = existing.label
                }
            }
        }
        .presentationDetents([.medium])
    }
}
