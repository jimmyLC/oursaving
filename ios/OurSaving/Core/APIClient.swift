import Foundation

enum APIError: LocalizedError {
    case server(status: Int, code: String, message: String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .server(_, _, let message): return message
        case .network(let message): return message
        }
    }

    var isUnauthorized: Bool {
        if case .server(401, _, _) = self { return true }
        return false
    }
}

/// 呼叫 OurSaving 後端。網址來自 Info.plist 的 OSAPIBaseURL（Debug = 本機 wrangler dev）。
struct APIClient: Sendable {
    let baseURL: URL
    var token: String?

    static let defaultBaseURL: URL = {
        let raw = Bundle.main.object(forInfoDictionaryKey: "OSAPIBaseURL") as? String ?? ""
        return URL(string: raw) ?? URL(string: "https://gather.example.com")!
    }()

    private struct ErrorBody: Decodable {
        struct Inner: Decodable { let code: String; let message: String }
        let error: Inner
    }

    func send<T: Decodable>(_ method: String, _ path: String, body: [String: Any]? = nil, as type: T.Type = T.self) async throws -> T {
        guard let url = URL(string: path, relativeTo: baseURL) else { throw APIError.network("網址不正確") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw APIError.network("連不上伺服器，請檢查網路")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if let e = try? JSONDecoder().decode(ErrorBody.self, from: data) {
                throw APIError.server(status: status, code: e.error.code, message: e.error.message)
            }
            throw APIError.server(status: status, code: "http_\(status)", message: "伺服器發生錯誤（\(status)）")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
