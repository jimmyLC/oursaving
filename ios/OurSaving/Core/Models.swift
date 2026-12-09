import Foundation

struct User: Codable, Identifiable, Equatable {
    let id: String
    var name: String
}

struct Settings: Codable, Equatable {
    var goalAmount: Int
    var deadline: String
    var returnRate: Double
    var monthlyIncome: Int
    var monthlyExpense: Int // 沒有任何「每月固定」支出計畫時才用
    var reserveMonths: Int  // 緊急預備金：幾個月生活費
    var liquidMonths: Int   // 隨時可動用：幾個月生活費
}

enum Currency: String, Codable, CaseIterable, Identifiable {
    case TWD, USD, JPY, EUR, SGD
    var id: String { rawValue }

    var label: String {
        switch self {
        case .TWD: "台幣"
        case .USD: "美金"
        case .JPY: "日圓"
        case .EUR: "歐元"
        case .SGD: "新幣"
        }
    }

    var symbol: String {
        switch self {
        case .TWD: "$"
        case .USD: "US$"
        case .JPY: "¥"
        case .EUR: "€"
        case .SGD: "S$"
        }
    }

    /// 日圓沒有小數，其他外幣到小數 2 位
    var fractionDigits: Int { self == .TWD || self == .JPY ? 0 : 2 }
}

enum AccountKind: String, Codable, CaseIterable, Identifiable {
    case cash, deposit, tw_stock, us_stock
    var id: String { rawValue }

    var label: String {
        switch self {
        case .cash: "活存／外幣存款"
        case .deposit: "定存"
        case .tw_stock: "台股證券"
        case .us_stock: "海外證券（美股）"
        }
    }

    var shortLabel: String {
        switch self {
        case .cash: "現金"
        case .deposit: "定存"
        case .tw_stock: "台股"
        case .us_stock: "海外投資"
        }
    }

    var icon: String {
        switch self {
        case .cash: "building.columns"
        case .deposit: "lock.circle"
        case .tw_stock: "chart.bar.xaxis"
        case .us_stock: "globe.americas"
        }
    }

    var isStock: Bool { self == .tw_stock || self == .us_stock }
}

struct AccountHolding: Codable, Identifiable, Equatable {
    let symbol: String
    let name: String
    let shares: Double
    let avgCost: Double
    let close: Double?
    let manualPrice: Double?
    let priceDate: String?
    let priced: Bool
    let value: Double // 帳戶幣別
    let cost: Double
    let gain: Double
    var id: String { symbol }
}

struct Account: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let kind: AccountKind
    let currency: Currency
    let ownerId: String?
    let balance: Double
    let rate: Double?
    let startDate: String?
    let maturityDate: String?
    let updatedAt: Double
    let updatedBy: String
    let holdings: [AccountHolding]
    let value: Double   // 帳戶幣別
    let valueTwd: Int
}

struct ExpensePlan: Codable, Identifiable, Equatable {
    enum Frequency: String, Codable, CaseIterable, Identifiable {
        case monthly, yearly, once
        var id: String { rawValue }
        var label: String {
            switch self {
            case .monthly: "每月固定"
            case .yearly: "每年一次"
            case .once: "一次性"
            }
        }
    }

    let id: String
    let name: String
    let amount: Int
    let frequency: Frequency
    let month: Int?
    let date: String?
}

struct Milestone: Codable, Identifiable, Equatable {
    let id: String
    let date: String
    let amount: Int
    let label: String
}

struct FxRate: Codable, Equatable {
    let rate: Double
    let date: String
}

struct Totals: Codable, Equatable {
    let total: Int
    let cash: Int
    let deposit: Int
    let twStock: Int
    let usStock: Int
    let byOwner: [String: Int] // 成員 id 或 "joint"
}

struct HouseholdState: Codable, Equatable {
    let householdId: String
    let settings: Settings
    let members: [User]
    let accounts: [Account]
    let plans: [ExpensePlan]
    let milestones: [Milestone]
    let fx: [String: FxRate]
    let missingFx: Bool
    let totals: Totals
    let priceDate: String?

    func ownerName(_ id: String?) -> String {
        guard let id else { return "共同" }
        let name = members.first { $0.id == id }?.name ?? ""
        return name.isEmpty ? "成員" : name
    }

    /// 最近一次更新任何帳戶的人與時間
    var lastUpdate: (at: Double, by: String)? {
        accounts.max { $0.updatedAt < $1.updatedAt }.map { ($0.updatedAt, $0.updatedBy) }
    }
}

struct Snapshot: Codable, Equatable {
    let date: String
    let cash: Int
    let holdingsValue: Int
    let total: Int
}

struct Security: Codable, Identifiable, Equatable {
    let symbol: String
    let name: String
    let market: String
    let close: Double
    let date: String
    var id: String { symbol }
}

struct MeResponse: Codable { let user: User; let state: HouseholdState? }
struct SignInResponse: Codable { let token: String; let expiresAt: Double; let user: User }
struct SnapshotsResponse: Codable { let snapshots: [Snapshot] }
struct SecuritiesResponse: Codable { let results: [Security] }
struct InviteResponse: Codable { let url: String; let expiresAt: Double }
struct UserResponse: Codable { let user: User }
