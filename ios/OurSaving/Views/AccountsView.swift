import SwiftUI

struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @State private var grouping: Grouping = .kind
    @State private var adding = false

    enum Grouping: String, CaseIterable, Identifiable {
        case kind = "依類型", owner = "依名下"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let state = model.state {
                    VStack(alignment: .leading, spacing: 16) {
                        ScreenHeader(eyebrow: "Accounts", title: "我們的帳戶", subtitle: "所有帳戶換算成台幣，加起來就是等價資產。")
                            .padding(.top, 8)

                        totalCard(state)

                        Picker("分組", selection: $grouping) {
                            ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)

                        if state.accounts.isEmpty {
                            BrandCard {
                                Text("還沒有帳戶。新增你們的銀行、定存、證券帳戶，名稱可以自己取。")
                                    .font(.subheadline).foregroundStyle(Color.cocoaSoft)
                            }
                        }
                        ForEach(groups(state), id: \.title) { g in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(g.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                                    Spacer()
                                    Text(Format.money(g.accounts.reduce(0) { $0 + $1.valueTwd }))
                                        .font(.subheadline.monospacedDigit()).foregroundStyle(Color.cocoaSoft)
                                }
                                ForEach(g.accounts) { a in
                                    NavigationLink { AccountDetailView(accountId: a.id) } label: { AccountRow(account: a, state: state) }
                                        .buttonStyle(.plain)
                                }
                            }
                        }

                        Button { adding = true } label: { Label("新增帳戶", systemImage: "plus") }
                            .buttonStyle(SecondaryButtonStyle())

                        if !state.fx.isEmpty {
                            Text(fxLine(state)).font(.caption2).foregroundStyle(Color.cocoaSoft).frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
            .refreshable { await model.refresh() }
            .brandScreen()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $adding) { AccountEditor(existing: nil) }
        }
    }

    private func totalCard(_ state: HouseholdState) -> some View {
        BrandCard(fill: .cocoa, padding: 20) {
            Text("等價資產合計").font(.caption).foregroundStyle(Color.oat.opacity(0.7))
            Text(Format.money(state.totals.total)).font(.figure(30)).foregroundStyle(Color.oat)
            if state.members.count > 1 || state.totals.byOwner.count > 1 {
                HStack(spacing: 14) {
                    ForEach(ownerKeys(state), id: \.self) { key in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.ownerName(key == "joint" ? nil : key)).font(.caption2).foregroundStyle(Color.oat.opacity(0.6))
                            Text(Format.wan(state.totals.byOwner[key] ?? 0)).font(.caption.weight(.semibold)).foregroundStyle(Color.oat)
                        }
                    }
                }
            }
            if state.missingFx {
                Text("有外幣的匯率還沒抓到，該帳戶暫時不計入").font(.caption2).foregroundStyle(Color.sand)
            }
        }
    }

    private func ownerKeys(_ state: HouseholdState) -> [String] {
        state.members.map(\.id) + ["joint"]
    }

    private struct Group { let title: String; let accounts: [Account] }

    private func groups(_ state: HouseholdState) -> [Group] {
        switch grouping {
        case .kind:
            return AccountKind.allCases.compactMap { k in
                let list = state.accounts.filter { $0.kind == k }
                return list.isEmpty ? nil : Group(title: k.label, accounts: list)
            }
        case .owner:
            return (state.members.map { Optional($0.id) } + [nil]).compactMap { owner in
                let list = state.accounts.filter { $0.ownerId == owner }
                return list.isEmpty ? nil : Group(title: "\(state.ownerName(owner)) 名下", accounts: list)
            }
        }
    }

    private func fxLine(_ state: HouseholdState) -> String {
        let used = Set(state.accounts.map(\.currency)).subtracting([.TWD])
        let parts = Currency.allCases.filter { used.contains($0) }.compactMap { c -> String? in
            guard let r = state.fx[c.rawValue] else { return nil }
            return "1 \(c.label) = \(Format.price(r.rate)) 台幣"
        }
        return parts.isEmpty ? "" : "匯率：" + parts.joined(separator: "・")
    }
}

/// 帳戶列
struct AccountRow: View {
    let account: Account
    let state: HouseholdState

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: account.kind.icon)
                .foregroundStyle(account.kind.isStock ? Color.sage : Color.terracotta)
                .frame(width: 40, height: 40)
                .background(Color.surface.opacity(0.85), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(account.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(Color.cocoaSoft).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Format.money(account.valueTwd)).font(.figure(16)).foregroundStyle(Color.cocoa)
                if account.currency != .TWD {
                    Text(Format.amount(account.value, account.currency)).font(.caption.monospacedDigit()).foregroundStyle(Color.cocoaSoft)
                }
            }
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.cocoaSoft)
        }
        .padding(16)
        .background(account.kind.isStock ? Color.sageSoft : Color.sandSoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        var parts = [state.ownerName(account.ownerId)]
        switch account.kind {
        case .deposit:
            if let m = account.maturityDate { parts.append("\(Format.day(m)) 到期") }
            if let r = account.rate { parts.append("年利率 \(Format.percent(r, digits: 2))") }
        case .tw_stock, .us_stock:
            parts.append("\(account.holdings.count) 檔")
        case .cash:
            parts.append(account.currency.label)
        }
        return parts.joined(separator: "・")
    }
}

// MARK: - 帳戶明細

struct AccountDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let accountId: String
    @State private var editing = false
    @State private var addingHolding = false
    @State private var editingHolding: AccountHolding?
    @State private var confirmDelete = false

    private var account: Account? { model.state?.accounts.first { $0.id == accountId } }

    var body: some View {
        ScrollView {
            if let a = account, let state = model.state {
                VStack(alignment: .leading, spacing: 16) {
                    BrandCard(fill: a.kind.isStock ? .sageSoft : .sandSoft, padding: 20) {
                        HStack {
                            Label(a.kind.label, systemImage: a.kind.icon).font(.caption).foregroundStyle(Color.cocoaSoft)
                            Spacer()
                            Text(state.ownerName(a.ownerId))
                                .font(.caption.weight(.semibold)).foregroundStyle(Color.terracotta)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Color.surface.opacity(0.8), in: Capsule())
                        }
                        Text(a.name).font(.brandSerif(26)).foregroundStyle(Color.cocoa)
                        Text(Format.amount(a.value, a.currency)).font(.figure(30)).foregroundStyle(Color.cocoa)
                        if a.currency != .TWD {
                            Text("≈ \(Format.money(a.valueTwd))").font(.subheadline).foregroundStyle(Color.cocoaSoft)
                        }
                        if a.kind == .deposit { depositInfo(a) }
                        Text("\(a.updatedBy.isEmpty ? "" : "\(a.updatedBy)・")\(Format.relative(a.updatedAt))更新")
                            .font(.caption2).foregroundStyle(Color.cocoaSoft)
                        Button(a.kind.isStock ? "修改帳戶資料" : "更新金額或修改") { editing = true }
                            .buttonStyle(SecondaryButtonStyle(fill: .surface))
                    }

                    if a.kind.isStock {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("持股").font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa).padding(.bottom, 8)
                            ForEach(a.holdings) { h in
                                Divider().overlay(Color.line)
                                Button { editingHolding = h } label: { HoldingRow(holding: h, currency: a.currency).contentShape(Rectangle()) }
                                    .buttonStyle(.plain)
                                    .padding(.vertical, 12)
                            }
                            Divider().overlay(Color.line)
                            Button { addingHolding = true } label: { Label("新增持股", systemImage: "plus") }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.terracotta)
                                .padding(.top, 12)
                        }
                        .padding(18)
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        if let d = a.holdings.compactMap(\.priceDate).max() {
                            Text("價格為 \(Format.day(d)) 收盤價\(a.kind == .us_stock ? "（美國時間）" : "")")
                                .font(.caption2).foregroundStyle(Color.cocoaSoft)
                        }
                    }

                    Button("刪除這個帳戶", role: .destructive) { confirmDelete = true }
                        .font(.footnote).foregroundStyle(Color.terracotta)
                        .frame(maxWidth: .infinity)
                }
                .padding(20)
                .sheet(isPresented: $editing) { AccountEditor(existing: a) }
                .sheet(isPresented: $addingHolding) { HoldingSearch(account: a) }
                .sheet(item: $editingHolding) { h in
                    HoldingEditor(account: a, symbol: h.symbol, name: h.name, close: h.close, holding: h)
                }
                .confirmationDialog("刪除「\(a.name)」？", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("刪除", role: .destructive) {
                        Task {
                            await model.deleteAccount(a.id)
                            dismiss()
                        }
                    }
                } message: {
                    Text("帳戶和裡面的持股都會刪除，過去的資產曲線不受影響。")
                }
            }
        }
        .brandScreen()
        .navigationBarTitleDisplayMode(.inline)
    }

    private func depositInfo(_ a: Account) -> some View {
        HStack {
            if let r = a.rate { info("年利率", Format.percent(r, digits: 2)) }
            Spacer()
            if let s = a.startDate { info("起始", Format.day(s)) }
            Spacer()
            if let m = a.maturityDate { info("到期", Format.day(m)) }
        }
    }

    private func info(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.caption2).foregroundStyle(Color.cocoaSoft)
            Text(v).font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
        }
    }
}

struct HoldingRow: View {
    let holding: AccountHolding
    let currency: Currency

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(holding.name).font(.subheadline).foregroundStyle(Color.cocoa).lineLimit(1)
                Text("\(holding.symbol)・\(Format.shares(holding.shares)) 股・成本 \(Format.price(holding.avgCost))")
                    .font(.caption).foregroundStyle(Color.cocoaSoft)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(Format.amount(holding.value, currency)).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Color.cocoa)
                let g = Int(holding.gain.rounded())
                if let close = holding.close {
                    Text("\(Format.price(close))・\(g >= 0 ? "+" : "")\(Format.amount(holding.gain, currency))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.gain(g))
                } else if let mp = holding.manualPrice {
                    Text("手動價格 \(Format.price(mp))").font(.caption).foregroundStyle(Color.late)
                } else {
                    Text("還沒有價格，暫用成本").font(.caption).foregroundStyle(Color.late)
                }
            }
        }
    }
}

// MARK: - 新增／修改帳戶

struct AccountEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let existing: Account?

    @State private var kind: AccountKind = .cash
    @State private var name = ""
    @State private var currency: Currency = .TWD
    @State private var owner: String = "joint"
    @State private var amount = ""
    @State private var ratePercent = ""
    @State private var hasDates = true
    @State private var startDate = Date.now
    @State private var maturityDate = Planner.calendar.date(byAdding: .year, value: 1, to: .now) ?? .now

    var body: some View {
        NavigationStack {
            Form {
                if existing == nil {
                    Section("類型") {
                        Picker("類型", selection: $kind) {
                            ForEach(AccountKind.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }
                Section {
                    TextField(namePlaceholder, text: $name)
                    if kind == .cash || kind == .deposit {
                        Picker("幣別", selection: $currency) {
                            ForEach(Currency.allCases) { Text("\($0.label) \($0.rawValue)").tag($0) }
                        }
                    }
                    Picker("名下", selection: $owner) {
                        ForEach(model.state?.members ?? []) { m in Text(m.name.isEmpty ? "成員" : m.name).tag(m.id) }
                        Text("共同").tag("joint")
                    }
                } header: {
                    Text(existing.map { $0.kind.label } ?? "帳戶")
                }
                if kind == .cash || kind == .deposit {
                    Section(kind == .deposit ? "定存本金（\(currency.label)）" : "目前餘額（\(currency.label)）") {
                        TextField("金額", text: $amount).keyboardType(.decimalPad)
                    }
                }
                if kind == .deposit {
                    Section {
                        TextField("年利率 %（例如 1.7）", text: $ratePercent).keyboardType(.decimalPad)
                        DatePicker("起始日", selection: $startDate, displayedComponents: .date)
                        DatePicker("到期日", selection: $maturityDate, displayedComponents: .date)
                    } footer: {
                        Text("只計算本金，利息入帳到活存後自然算進去。到期前 7 天會提醒。")
                    }
                    .environment(\.locale, Locale(identifier: "zh_Hant_TW"))
                }
                if kind == .us_stock {
                    Section { Text("海外證券帳戶以美金計價。建立後再新增持股（例如 VT、AAPL）。").font(.footnote) }
                }
            }
            .foregroundStyle(Color.cocoa)
            .brandScreen()
            .navigationTitle(existing == nil ? "新增帳戶" : "修改帳戶")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") { Task { if await save() { dismiss() } } }
                        .disabled(!valid || model.busy)
                }
            }
            .onAppear(perform: load)
            .onChange(of: kind) { _, k in
                if k == .tw_stock { currency = .TWD }
                if k == .us_stock { currency = .USD }
            }
        }
    }

    private var namePlaceholder: String {
        switch kind {
        case .cash: "名稱，例如「國泰 薪轉」"
        case .deposit: "名稱，例如「台新 美金定存」"
        case .tw_stock: "名稱，例如「台新證券」"
        case .us_stock: "名稱，例如「複委託」「Firstrade」"
        }
    }

    private var valid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if kind == .cash || kind == .deposit { return Double(amount) != nil }
        return true
    }

    private func load() {
        guard let a = existing else { return }
        kind = a.kind
        name = a.name
        currency = a.currency
        owner = a.ownerId ?? "joint"
        amount = a.kind.isStock ? "" : Format.shares(a.balance).replacingOccurrences(of: ",", with: "")
        ratePercent = a.rate.map { Format.price($0 * 100) } ?? ""
        if let s = a.startDate.flatMap(Planner.date) { startDate = s }
        if let m = a.maturityDate.flatMap(Planner.date) { maturityDate = m }
    }

    private func save() async -> Bool {
        var f: [String: Any] = ["name": name.trimmingCharacters(in: .whitespaces), "ownerId": owner == "joint" ? NSNull() : owner]
        if existing == nil { f["kind"] = kind.rawValue }
        if kind == .cash || kind == .deposit {
            f["currency"] = currency.rawValue
            f["balance"] = Double(amount) ?? 0
        }
        if kind == .deposit {
            f["rate"] = Double(ratePercent).map { ($0 / 100 * 10000).rounded() / 10000 } ?? NSNull()
            f["startDate"] = Planner.iso(startDate)
            f["maturityDate"] = Planner.iso(maturityDate)
        }
        if let existing { return await model.updateAccount(existing.id, f) }
        return await model.createAccount(f)
    }
}

// MARK: - 持股

struct HoldingSearch: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let account: Account
    @State private var query = ""
    @State private var results: [Security] = []
    @State private var searching = false

    private var market: String { account.kind == .us_stock ? "US" : "TW" }

    var body: some View {
        NavigationStack {
            List {
                ForEach(results) { s in
                    NavigationLink {
                        HoldingEditor(account: account, symbol: s.symbol, name: s.name, close: s.close, holding: nil, onDone: { dismiss() })
                    } label: {
                        HStack {
                            Text(s.symbol).monospacedDigit().frame(width: 72, alignment: .leading).foregroundStyle(Color.cocoaSoft)
                            Text(s.name).foregroundStyle(Color.cocoa).lineLimit(1)
                            Spacer()
                            Text(Format.price(s.close)).foregroundStyle(Color.cocoaSoft).monospacedDigit()
                        }
                    }
                    .listRowBackground(Color.surface)
                }
                if market == "US", results.isEmpty, !query.isEmpty, !searching {
                    NavigationLink {
                        HoldingEditor(account: account, symbol: query.uppercased(), name: query.uppercased(), close: nil, holding: nil, onDone: { dismiss() })
                    } label: {
                        Label("找不到價格，手動輸入「\(query.uppercased())」", systemImage: "pencil")
                    }
                    .listRowBackground(Color.surface)
                }
            }
            .overlay {
                if results.isEmpty && query.isEmpty {
                    ContentUnavailableView(market == "US" ? "輸入美股代號" : "輸入代號或名稱", systemImage: "magnifyingglass",
                                           description: Text(market == "US" ? "例如 VT、AAPL、QQQ（要輸入完整代號）" : "例如 0050、台積電"))
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: market == "US" ? "美股代號" : "代號或名稱")
            .textInputAutocapitalization(market == "US" ? .characters : .never)
            .task(id: query) {
                try? await Task.sleep(for: .milliseconds(market == "US" ? 600 : 250))
                guard !Task.isCancelled else { return }
                searching = true
                results = query.trimmingCharacters(in: .whitespaces).isEmpty ? [] : await model.search(query, market: market)
                searching = false
            }
            .brandScreen()
            .navigationTitle("新增持股")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}

struct HoldingEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let account: Account
    let symbol: String
    let name: String
    let close: Double?
    let holding: AccountHolding?
    var onDone: (() -> Void)?

    @State private var sharesText = ""
    @State private var costText = ""
    @State private var manualText = ""
    @State private var confirmDelete = false

    private var isUS: Bool { account.kind == .us_stock }
    private var needsManual: Bool { isUS && close == nil }

    var body: some View {
        let content = Form {
            Section {
                LabeledContent("股票", value: "\(name) \(symbol)")
                if let close { LabeledContent("最近收盤價", value: Format.amount(close, account.currency)) }
            }
            Section("持有") {
                TextField(isUS ? "股數（可以有小數）" : "股數（1 張 = 1000 股）", text: $sharesText)
                    .keyboardType(isUS ? .decimalPad : .numberPad)
                TextField("平均成本（每股，\(account.currency.label)）", text: $costText).keyboardType(.decimalPad)
            }
            if needsManual || holding?.manualPrice != nil {
                Section {
                    TextField("目前價格（每股，\(account.currency.label)）", text: $manualText).keyboardType(.decimalPad)
                } header: {
                    Text("手動價格")
                } footer: {
                    Text("自動抓不到這個代號的價格時，用這個價格計算市值。")
                }
            }
            if let s = Double(sharesText), let price = close ?? Double(manualText) {
                Section { LabeledContent("目前市值", value: Format.amount(s * price, account.currency)) }
            }
            if holding != nil {
                Section { Button("刪除這檔持股", role: .destructive) { confirmDelete = true } }
            }
        }
        .foregroundStyle(Color.cocoa)
        .brandScreen()
        .navigationTitle(holding == nil ? "新增持股" : "編輯持股")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if onDone == nil { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) {
                Button("儲存") {
                    guard let s = Double(sharesText), let c = Double(costText) else { return }
                    Task {
                        let ok = await model.setHolding(accountId: account.id, symbol: symbol, shares: s, avgCost: c,
                                                        manualPrice: Double(manualText))
                        if ok { if let onDone { onDone() } else { dismiss() } }
                    }
                }
                .disabled(!valid || model.busy)
            }
        }
        .confirmationDialog("刪除 \(name)？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("刪除", role: .destructive) {
                Task {
                    await model.deleteHolding(accountId: account.id, symbol: symbol)
                    dismiss()
                }
            }
        }
        .onAppear {
            if let h = holding {
                sharesText = Format.shares(h.shares).replacingOccurrences(of: ",", with: "")
                costText = Format.price(h.avgCost).replacingOccurrences(of: ",", with: "")
                manualText = h.manualPrice.map { Format.price($0).replacingOccurrences(of: ",", with: "") } ?? ""
            }
        }

        if onDone == nil { NavigationStack { content } } else { content }
    }

    private var valid: Bool {
        guard let s = Double(sharesText), s > 0, Double(costText) != nil else { return false }
        if !isUS && s.rounded() != s { return false }
        if needsManual && Double(manualText) == nil { return false }
        return true
    }
}
