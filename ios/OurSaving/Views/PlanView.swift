import SwiftUI

/// 規劃：收支、資金分配、支出計畫
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @State private var editingBudget = false
    @State private var editingPlan: ExpensePlan?
    @State private var addingPlan = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let state = model.state {
                    let budget = Budget(settings: state.settings, plans: state.plans)
                    let alloc = Allocation(totals: state.totals, budget: budget)
                    VStack(alignment: .leading, spacing: 16) {
                        ScreenHeader(eyebrow: "Plan", title: "我們的規劃", subtitle: "錢放對地方，存錢才走得穩。")
                            .padding(.top, 8)
                        cashflowCard(budget)
                        allocationCard(alloc)
                        upcomingCard(budget)
                        plansSection(state.plans)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
            .refreshable { await model.refresh() }
            .brandScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $editingBudget) { if let s = model.state?.settings { BudgetEditor(settings: s) } }
            .sheet(item: $editingPlan) { PlanEditor(existing: $0) }
            .sheet(isPresented: $addingPlan) { PlanEditor(existing: nil) }
        }
    }

    // MARK: 收支

    private func cashflowCard(_ b: Budget) -> some View {
        BrandCard(fill: .sandSoft, padding: 20) {
            CardTitle(text: "每月收支")
            HStack {
                flow("收入", Format.wan(b.settings.monthlyIncome))
                Text("−").foregroundStyle(Color.cocoaSoft)
                flow("固定支出", Format.wan(b.monthlyFixed))
                Text("=").foregroundStyle(Color.cocoaSoft)
                flow("每月可存", Format.wan(b.monthlySaving), strong: true)
            }
            if !b.hasMonthlyPlans {
                Text("還沒有「每月固定」支出，暫用每月生活費 \(Format.wan(b.settings.monthlyExpense)) 計算。在下面新增房租等固定支出會更準。")
                    .font(.caption).foregroundStyle(Color.cocoaSoft)
            }
            if b.monthlySaving < 0 {
                Text("固定支出比收入多，每月會減少存款。").font(.caption.weight(.semibold)).foregroundStyle(Color.late)
            }
            Button("調整收入與預備金") { editingBudget = true }
                .buttonStyle(SecondaryButtonStyle(fill: .surface))
        }
    }

    private func flow(_ title: String, _ value: String, strong: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Color.cocoaSoft)
            Text(value).font(strong ? .figure(18) : .subheadline.weight(.semibold))
                .foregroundStyle(strong ? Color.terracotta : Color.cocoa)
                .minimumScaleFactor(0.7).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 資金分配

    private func allocationCard(_ a: Allocation) -> some View {
        BrandCard {
            CardTitle(text: "資金分配", trailing: "總資產 \(Format.wan(a.total))")
            ForEach(a.buckets) { b in bucketRow(b, total: a.total) }
            Divider().overlay(Color.line)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: a.movable >= 0 ? "arrow.right.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(a.movable >= 0 ? Color.sage : Color.late)
                Text(suggestion(a)).font(.subheadline).foregroundStyle(Color.cocoa)
            }
            Text("依你們設定的規則計算：現金先放「隨時可動用」，其餘現金與定存算「緊急預備金」，證券算「投資」。這是試算，不是投資建議。")
                .font(.caption2).foregroundStyle(Color.cocoaSoft)
        }
    }

    private func bucketRow(_ b: Allocation.Bucket, total: Int) -> some View {
        let pct = total > 0 ? Double(b.actual) / Double(total) : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(b.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                Text(Format.percent(pct)).font(.caption).foregroundStyle(Color.cocoaSoft)
                Spacer()
                Text(Format.wan(b.actual)).font(.subheadline.monospacedDigit()).foregroundStyle(Color.cocoa)
            }
            BrandProgressBar(fraction: b.target > 0 ? Double(b.actual) / Double(b.target) : (b.actual > 0 ? 1 : 0))
            HStack {
                Text(b.note).font(.caption2).foregroundStyle(Color.cocoaSoft)
                Spacer()
                Text(b.id == "invest" ? "建議 \(Format.wan(b.target))" : gapText(b))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(b.id != "invest" && b.gap < 0 ? Color.late : Color.cocoaSoft)
            }
        }
    }

    private func gapText(_ b: Allocation.Bucket) -> String {
        if b.target == 0 { return "不需要" }
        return b.gap >= 0 ? "建議 \(Format.wan(b.target))・已足夠" : "建議 \(Format.wan(b.target))・還差 \(Format.wan(-b.gap))"
    }

    private func suggestion(_ a: Allocation) -> String {
        if a.movable > 10_000 { return "現金和定存比需要的多 \(Format.wan(a.movable))，可以考慮把這部分拿去投資。" }
        if a.movable < -10_000 { return "現金和定存比需要的少 \(Format.wan(-a.movable))，建議先補足預備金，再增加投資。" }
        return "目前的分配剛剛好。"
    }

    // MARK: 未來 12 個月

    @ViewBuilder
    private func upcomingCard(_ b: Budget) -> some View {
        let items = b.upcomingItems(from: .now)
        if !items.isEmpty {
            BrandCard(fill: .sageSoft) {
                CardTitle(text: "未來 12 個月的大額支出", trailing: "合計 \(Format.wan(b.upcoming12(from: .now)))")
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack {
                        Text(Format.yearMonth(item.date)).font(.caption).foregroundStyle(Color.cocoaSoft).frame(width: 90, alignment: .leading)
                        Text(item.plan.name).font(.subheadline).foregroundStyle(Color.cocoa)
                        Spacer()
                        Text(Format.wan(item.plan.amount)).font(.subheadline.monospacedDigit()).foregroundStyle(Color.cocoa)
                    }
                }
            }
        }
    }

    // MARK: 支出計畫

    private func plansSection(_ plans: [ExpensePlan]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("支出計畫").font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                Spacer()
                Button { addingPlan = true } label: { Label("新增", systemImage: "plus") }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.terracotta)
            }
            .padding(.top, 4)
            if plans.isEmpty {
                BrandCard {
                    Text("例如：房租每月 2.5 萬、出國每年 7 月 15 萬、2027 年 6 月買車 80 萬。每月固定支出會算進生活費；每年和一次性的支出會從預估存款扣掉，影響達標日。")
                        .font(.subheadline).foregroundStyle(Color.cocoaSoft)
                }
            }
            ForEach(ExpensePlan.Frequency.allCases) { f in
                let list = plans.filter { $0.frequency == f }
                if !list.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(f.label).font(.caption.weight(.semibold)).foregroundStyle(Color.cocoaSoft).padding(.bottom, 6)
                        ForEach(list) { p in
                            Button { editingPlan = p } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name).font(.subheadline).foregroundStyle(Color.cocoa)
                                        Text(when(p)).font(.caption).foregroundStyle(Color.cocoaSoft)
                                    }
                                    Spacer()
                                    Text(Format.money(p.amount)).font(.subheadline.monospacedDigit()).foregroundStyle(Color.cocoa)
                                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.cocoaSoft)
                                }
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if p.id != list.last?.id { Divider().overlay(Color.line) }
                        }
                    }
                    .padding(16)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
        }
    }

    private func when(_ p: ExpensePlan) -> String {
        switch p.frequency {
        case .monthly: "每個月"
        case .yearly: "每年 \(p.month ?? 1) 月"
        case .once: p.date.map(Format.day) ?? ""
        }
    }
}

// MARK: - 編輯

struct BudgetEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let settings: Settings
    @State private var incomeWan = 15.0
    @State private var expenseWan = 5.0
    @State private var reserveMonths = 6
    @State private var liquidMonths = 1

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $incomeWan, in: 0...1000, step: 0.5) {
                        LabeledContent("兩人每月收入（稅後）", value: "\(Format.price(incomeWan)) 萬")
                    }
                } footer: {
                    Text("每月可存 = 收入 − 每月固定支出。年終、分紅可以不算進來，當作額外的加速。")
                }
                Section {
                    Stepper(value: $expenseWan, in: 0...1000, step: 0.5) {
                        LabeledContent("每月生活費（備用）", value: "\(Format.price(expenseWan)) 萬")
                    }
                } footer: {
                    Text("只有在還沒新增任何「每月固定」支出計畫時才會用到。")
                }
                Section {
                    Stepper(value: $liquidMonths, in: 0...12) { LabeledContent("隨時可動用", value: "\(liquidMonths) 個月生活費") }
                    Stepper(value: $reserveMonths, in: 0...24) { LabeledContent("緊急預備金", value: "\(reserveMonths) 個月生活費") }
                } footer: {
                    Text("轉職或創業期間，可以把緊急預備金調高到 12 個月。")
                }
            }
            .foregroundStyle(Color.cocoa)
            .brandScreen()
            .navigationTitle("收入與預備金")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        Task {
                            let ok = await model.updateSettings([
                                "monthlyIncome": Int((incomeWan * 10_000).rounded()),
                                "monthlyExpense": Int((expenseWan * 10_000).rounded()),
                                "reserveMonths": reserveMonths,
                                "liquidMonths": liquidMonths,
                            ])
                            if ok { dismiss() }
                        }
                    }
                    .disabled(model.busy)
                }
            }
            .onAppear {
                incomeWan = Double(settings.monthlyIncome) / 10_000
                expenseWan = Double(settings.monthlyExpense) / 10_000
                reserveMonths = settings.reserveMonths
                liquidMonths = settings.liquidMonths
            }
        }
    }
}

struct PlanEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let existing: ExpensePlan?
    @State private var name = ""
    @State private var amount = ""
    @State private var frequency: ExpensePlan.Frequency = .monthly
    @State private var month = 7
    @State private var date = Planner.calendar.date(byAdding: .month, value: 6, to: .now) ?? .now
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("頻率", selection: $frequency) {
                        ForEach(ExpensePlan.Frequency.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField(placeholder, text: $name)
                    TextField("金額（台幣）", text: $amount).keyboardType(.numberPad).digitsOnly($amount)
                    if frequency == .yearly {
                        Picker("每年幾月", selection: $month) {
                            ForEach(1...12, id: \.self) { Text("\($0) 月").tag($0) }
                        }
                    }
                    if frequency == .once {
                        DatePicker("日期", selection: $date, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "zh_Hant_TW"))
                    }
                } footer: {
                    Text(footer)
                }
                if existing != nil {
                    Section { Button("刪除這筆支出計畫", role: .destructive) { confirmDelete = true } }
                }
            }
            .foregroundStyle(Color.cocoa)
            .brandScreen()
            .navigationTitle(existing == nil ? "新增支出計畫" : "編輯支出計畫")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        guard let a = Int(amount) else { return }
                        Task {
                            let ok = await model.savePlan(id: existing?.id, name: name.trimmingCharacters(in: .whitespaces), amount: a,
                                                          frequency: frequency,
                                                          month: frequency == .yearly ? month : nil,
                                                          date: frequency == .once ? Planner.iso(date) : nil)
                            if ok { dismiss() }
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (Int(amount) ?? 0) <= 0 || model.busy)
                }
            }
            .confirmationDialog("刪除「\(name)」？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("刪除", role: .destructive) {
                    Task {
                        if let existing { await model.deletePlan(existing.id) }
                        dismiss()
                    }
                }
            }
            .onAppear {
                guard let p = existing else { return }
                name = p.name
                amount = String(p.amount)
                frequency = p.frequency
                month = p.month ?? 7
                if let d = p.date.flatMap(Planner.date) { date = d }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var placeholder: String {
        switch frequency {
        case .monthly: "名稱，例如「房租」"
        case .yearly: "名稱，例如「出國旅遊」「保險」"
        case .once: "名稱，例如「買車」"
        }
    }

    private var footer: String {
        switch frequency {
        case .monthly: "算進每月生活費，影響每月可存和緊急預備金。"
        case .yearly: "每年那個月從存款扣掉；未來 12 個月內的會列入「隨時可動用」。"
        case .once: "那個月從存款扣掉，會讓預計達標日往後。"
        }
    }
}
