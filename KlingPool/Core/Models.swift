import Foundation

// MARK: - 账号

struct KlingAccount: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var email: String
    var password: String = ""
    var cookies: [String: String] = [:]
    var region: String = "auto"          // auto / cn / intl
    var note: String = ""

    var points: Double?
    var cooldownUntil: TimeInterval = 0
    var lastError: String = ""
    var lastLogin: TimeInterval = 0

    var isCooling: Bool { cooldownUntil > Date().timeIntervalSince1970 }
    var coolingMinutes: Int {
        guard isCooling else { return 0 }
        return Int((cooldownUntil - Date().timeIntervalSince1970) / 60) + 1
    }
    var pointsText: String {
        guard let p = points else { return "—" }
        return String(format: "%.2f", p)
    }
    var baseURL: String {
        region == "intl" ? "https://klingai.com/" : "https://klingai.kuaishou.com/"
    }
    var cookieHeader: String {
        cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }
}

// MARK: - 任务

enum TaskKind: String, Codable, CaseIterable {
    case video = "video"
    case image = "image"
    var label: String { self == .video ? "视频" : "图片" }
}

enum TaskState: String, Codable {
    case queued
    case running
    case done
    case failed
    var label: String {
        switch self {
        case .queued: return "排队中"
        case .running: return "生成中"
        case .done: return "已完成"
        case .failed: return "失败"
        }
    }
}

struct GenTask: Identifiable, Codable {
    var id: UUID = UUID()
    var accountEmail: String
    var prompt: String
    var kind: TaskKind
    var remoteTaskId: String?
    var state: TaskState = .queued
    var resultURLs: [String] = []
    var error: String = ""
    var createdAt: TimeInterval = Date().timeIntervalSince1970

    var createdText: String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: createdAt))
    }
}

// MARK: - 错误

enum KlingError: LocalizedError {
    case message(String)
    case noAccount
    case loginRequired
    case network(String)

    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        case .noAccount: return "没有可用账号（额度不足或全部冷却中）"
        case .loginRequired: return "登录态失效"
        case .network(let m): return m
        }
    }
}

// MARK: - 服务端响应

struct KlingEnvelope: Decodable {
    let status: Int?
    let result: Int?
    let message: String?
    let error: KlingErrorBody?
    let error_msg: String?
    let data: AnyDecodable?

    var isOK: Bool { status == 200 }
    var readableError: String {
        if let e = error?.type, !e.isEmpty { return "\(e) \(error?.detail ?? "")" }
        if let m = message, !m.isEmpty { return m }
        if let e = error_msg, !e.isEmpty { return e }
        return "未知错误"
    }
}

struct KlingErrorBody: Decodable {
    let type: String?
    let detail: String?
}

/// 透传任意 JSON
struct AnyDecodable: Decodable {
    let value: Any
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode([String: AnyDecodable].self) { value = d.mapValues { $0.value }; return }
        if let a = try? c.decode([AnyDecodable].self) { value = a.map { $0.value }; return }
        if let s = try? c.decode(String.self) { value = s; return }
        if let i = try? c.decode(Int.self) { value = i; return }
        if let d = try? c.decode(Double.self) { value = d; return }
        if let b = try? c.decode(Bool.self) { value = b; return }
        value = NSNull()
    }

    func dig(_ keys: String...) -> Any? {
        var cur: Any? = value
        for k in keys {
            guard let dict = cur as? [String: Any] else { return nil }
            cur = dict[k]
        }
        return cur
    }
}