import SwiftUI

/// 每月資產更新：一次填完所有現金帳戶的餘額和各證券帳戶的股數（平均成本不變）
struct MonthlyUpdateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var balances: [String: String] = [:]     // accountId → 餘額
    @State private var shares: [String: String] = [:]       // "accountId|symbol" → 股數
    @State private var saving = false

    private var cashAccounts: [Account] { model.state?.accounts.filter { $0.kind == .cash } ?? [] }
    private var stockAccounts: [Account] { model.state?.accounts.filter { $0.kind.isStock && !$0.holdings.isEmpty } ?? [] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(eyebrow: "Monthly Check-in", title: "這個月的累積",
                                 subtitle: "打開各家銀行和證券 App，把數字抄過來就好。沒變的不用動。")

                    if !cashAccounts.isEmpty {
                        BrandCard(fill: .sandSoft) {
                            Label("現金帳戶餘額", systemImage: "building.columns")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                            ForEach(cashAccounts) { a in
                                row(title: a.name, subtitle: a.currency.label, text: balanceBinding(a.id), decimal: a.currency.fractionDigits > 0)
                            }
                        }
                    }

                    ForEach(stockAccounts) { a in
                        BrandCard(fill: .sageSoft) {
                            Label("\(a.name)（股數）", systemImage: a.kind.icon)
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.cocoa)
                            ForEach(a.holdings) { h in
                                row(title: h.name, subtitle: h.symbol, text: sharesBinding(a.id, h.symbol), decimal: a.kind == .us_stock)
                            }
                        }
                    }

                    Text("定存、新的帳戶或新買的股票，請到「帳戶」新增。")
                        .font(.caption).foregroundStyle(Color.cocoaSoft)

                    Button(saving ? "儲存中…" : "完成更新") { Task { await save() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(saving)
                }
                .padding(20)
            }
            .brandScreen()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.foregroundStyle(Color.cocoa) }
            }
            .onAppear(perform: load)
        }
        .presentationBackground(Color.oat)
    }

    private func row(title: String, subtitle: String, text: Binding<String>, decimal: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(Color.cocoa).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(Color.cocoaSoft)
            }
            Spacer()
            TextField("0", text: text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .frame(width: 150)
                .brandField()
        }
    }

    private func clean(_ s: String) -> String { s.filter { $0.isASCII && ($0.isNumber || $0 == ".") } }

    private func balanceBinding(_ id: String) -> Binding<String> {
        Binding(get: { balances[id] ?? "" }, set: { balances[id] = clean($0) })
    }

    private func sharesBinding(_ id: String, _ symbol: String) -> Binding<String> {
        Binding(get: { shares["\(id)|\(symbol)"] ?? "" }, set: { shares["\(id)|\(symbol)"] = clean($0) })
    }

    private func plain(_ v: Double) -> String { Format.shares(v).replacingOccurrences(of: ",", with: "") }

    private func load() {
        for a in cashAccounts { balances[a.id] = plain(a.balance) }
        for a in stockAccounts { for h in a.holdings { shares["\(a.id)|\(h.symbol)"] = plain(h.shares) } }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        var changed = 0
        for a in cashAccounts {
            guard let v = Double(balances[a.id] ?? ""), v != a.balance else { continue }
            guard await model.updateAccount(a.id, ["balance": v]) else { return }
            changed += 1
        }
        for a in stockAccounts {
            for h in a.holdings {
                guard let n = Double(shares["\(a.id)|\(h.symbol)"] ?? ""), n > 0, n != h.shares else { continue }
                guard await model.setHolding(accountId: a.id, symbol: h.symbol, shares: n, avgCost: h.avgCost, manualPrice: h.manualPrice)
                else { return }
                changed += 1
            }
        }
        if changed == 0, let first = cashAccounts.first {
            // 都沒變也記一次，讓「上次更新」和曲線知道這個月看過了
            _ = await model.updateAccount(first.id, ["balance": first.balance])
        }
        model.noticeMessage = "更新完成，又往前走了一步 🌱"
        dismiss()
    }
}

extension View {
    /// 只留半形數字（模擬器注音鍵盤、全形數字都會被濾掉）
    func digitsOnly(_ text: Binding<String>) -> some View {
        onChange(of: text.wrappedValue) { _, v in
            let digits = v.filter(\.isASCII).filter(\.isNumber)
            if digits != v { text.wrappedValue = digits }
        }
    }
}
