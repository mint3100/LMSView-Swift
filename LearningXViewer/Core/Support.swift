import Foundation
import Security
import SwiftUI
import CryptoKit

// MARK: - 날짜/숫자 포맷

enum Fmt {
    static var locale: Locale { Loc.locale }

    /// 날짜 형식: 한국어는 기존 형식 그대로, 다른 언어는 그 언어의 관례(템플릿)로
    private static func df(ko: String, template: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = locale
        d.dateFormat = Loc.current == "ko" ? ko : (DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale) ?? ko)
        return d
    }

    nonisolated(unsafe) private static var cache: [String: DateFormatter] = [:]
    nonisolated(unsafe) private static var cacheLanguage = ""
    private static let cacheLock = NSLock()

    private static func formatter(_ key: String, ko: String, template: String) -> DateFormatter {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if cacheLanguage != Loc.current { cache = [:]; cacheLanguage = Loc.current }
        if let f = cache[key] { return f }
        let f = df(ko: ko, template: template)
        cache[key] = f
        return f
    }

    static var fullDate: DateFormatter { formatter("full", ko: "yyyy년 M월 d일 (E) HH:mm", template: "yMMMdEEEHHmm") }
    static var shortDate: DateFormatter { formatter("short", ko: "M월 d일 (E) HH:mm", template: "MMMdEEEHHmm") }
    static var dayHeader: DateFormatter { formatter("day", ko: "M월 d일 EEEE", template: "MMMMdEEEE") }
    static var timeOnly: DateFormatter { formatter("time", ko: "HH:mm", template: "HHmm") }
    static var monthDay: DateFormatter { formatter("md", ko: "M/d", template: "Md") }

    static func date(_ d: Date?) -> String {
        guard let d else { return "-" }
        return Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year)
            ? shortDate.string(from: d) : fullDate.string(from: d)
    }

    static func relative(_ d: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: Date())
    }

    /// 대시보드용 짧은 남은 시간 표시
    static func dday(_ d: Date, now: Date = Date()) -> String {
        let diff = d.timeIntervalSince(now)
        if diff < 0 { return L("마감") }
        if diff < 3600 { return L("{0}분 남음", max(1, Int(diff / 60))) }
        if diff < 86_400 { return L("{0}시간 남음", Int(diff / 3600)) }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0
        return "D-\(days)"
    }

    /// 확장 프로그램과 같은 실시간 카운트다운: "2일 03:04:05 남음" / "마감됨"
    static func countdown(_ d: Date, now: Date) -> String {
        let diff = Int(d.timeIntervalSince(now))
        if diff <= 0 { return L("마감됨") }
        let days = diff / 86_400
        let h = (diff / 3600) % 24
        let m = (diff / 60) % 60
        let s = diff % 60
        let hms = String(format: "%02d:%02d:%02d", h, m, s)
        return days > 0 ? L("{0}일 {1} 남음", days, hms) : L("{0} 남음", hms)
    }

    static func countdownColor(_ d: Date, now: Date) -> Color {
        let diff = d.timeIntervalSince(now)
        if diff <= 0 { return Color(hex: 0xD32F2F) }
        return diff < 86_400 ? Color(hex: 0xD32F2F) : Color(hex: 0xE65100)
    }

    static func bytes(_ n: Int?) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n ?? 0), countStyle: .file)
    }

    static func score(_ v: Double?) -> String {
        guard let v else { return "-" }
        return v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v)
    }

    static func percent(_ v: Double?) -> String {
        guard let v else { return "-" }
        return String(format: "%.1f%%", v)
    }

    static func duration(seconds: Double) -> String {
        let total = Int(seconds)
        let h = total / 3600, m = (total / 60) % 60
        return h > 0 ? L("{0}시간 {1}분", h, m) : L("{0}분", m)
    }

    private static let iso: ISO8601DateFormatter = ISO8601DateFormatter()
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let looseFormatters: [DateFormatter] = {
        ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"].map {
            let d = DateFormatter()
            d.locale = Locale(identifier: "en_US_POSIX")
            d.timeZone = TimeZone(identifier: "Asia/Seoul")
            d.dateFormat = $0
            return d
        }
    }()

    static func parseLooseDate(_ s: String?) -> Date? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if let d = iso.date(from: s) ?? isoFrac.date(from: s) { return d }
        for f in looseFormatters { if let d = f.date(from: s) { return d } }
        return nil
    }

    static func isoString(_ d: Date) -> String { iso.string(from: d) }
}

// MARK: - 색상

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }

    static let lxVideo = Color(hex: 0x18A2C1)
    static let lxAssignment = Color(hex: 0x2AA77E)
    static let lxQuiz = Color(hex: 0xBF8A00)
    static let lxInactive = Color(hex: 0x949494)

    private static let coursePalette: [Color] = [
        Color(hex: 0x3B82F6), Color(hex: 0xEF4444), Color(hex: 0x10B981), Color(hex: 0xF59E0B),
        Color(hex: 0x8B5CF6), Color(hex: 0xEC4899), Color(hex: 0x14B8A6), Color(hex: 0xF97316),
        Color(hex: 0x6366F1), Color(hex: 0x84CC16)
    ]

    static func course(_ id: Int) -> Color { coursePalette[abs(id) % coursePalette.count] }

    static func lx(_ type: LXItemType) -> Color {
        switch type {
        case .video: return .lxVideo
        case .assignment: return .lxAssignment
        case .quiz: return .lxQuiz
        case .other: return .gray
        }
    }
}

extension SubmissionStatus {
    var color: Color {
        switch self {
        case .graded: return .blue
        case .submitted: return .green
        case .excused: return .gray
        case .missing: return .red
        case .upcoming: return .orange
        case .noDue, .notRequired: return .secondary
        }
    }
}

// MARK: - 기본 설정값 (앱과 MCP 프로세스가 함께 사용)

enum AppDefaults {
    nonisolated(unsafe) static let values: [String: Any] = [
        "refreshMinutes": 30,
        "notifyLX24h": true,
        "notifyReminders": false,
        "reminderLeadHours": "24,1",
        "notifyAnnouncements": true,
        "notifyGrades": true,
        "notifyAttendance": true,
        "notifyLoginFailure": true,
        "developerMode": false,
        "showMenuBar": true,
        "showPastCourses": false,
        "debugMode": false
    ]
}

// MARK: - 토큰 저장소

/// 토큰 저장소. 본인 계정만 읽을 수 있는 파일(0600)에 저장한다.
///
/// 키체인을 쓰지 않는 이유: 개발자 인증서 없이(ad-hoc) 서명한 앱은 빌드할 때마다 서명이 바뀌어
/// macOS 가 매번 "키체인 암호를 입력하라"는 창을 띄운다. MCP 모드로 실행되는 별도 프로세스도 마찬가지다.
/// 예전 버전이 키체인에 저장한 값은 처음 한 번만 읽어 옮겨 온다.
enum SecretStore {
    private static let lock = NSLock()

    private static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearningXViewer", isDirectory: true)
    }
    private static var file: URL { directory.appendingPathComponent("credentials.json") }

    static var location: String { file.path }

    private static func readAll() -> [String: String] {
        guard let data = try? Data(contentsOf: file),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict
    }

    private static func writeAll(_ dict: [String: String]) {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(dict) else { return }
        let tmp = directory.appendingPathComponent(".credentials.\(UUID().uuidString)")
        fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600])
        if fm.fileExists(atPath: file.path) {
            _ = try? fm.replaceItemAt(file, withItemAt: tmp)
        } else {
            try? fm.moveItem(at: tmp, to: file)
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    static func get(_ account: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        var dict = readAll()
        if let v = dict[account] { return v.isEmpty ? nil : v }
        // 예전 키체인 값 이전 (계정별 한 번만 시도)
        let marker = "__migrated_" + account
        guard dict[marker] == nil else { return nil }
        switch LegacyKeychain.get(account) {
        case .found(let legacy):
            dict[account] = legacy
            dict[marker] = "1"
            writeAll(dict)
            return legacy
        case .notFound:
            dict[marker] = "1"
            writeAll(dict)
            return nil
        case .denied:
            return nil   // 접근 확인 창에서 거부/취소 → 다음에 다시 시도
        }
    }

    static func set(_ value: String?, for account: String) {
        lock.lock(); defer { lock.unlock() }
        var dict = readAll()
        dict[account] = value ?? ""
        dict["__migrated_" + account] = "1"
        writeAll(dict)
    }
}

/// 예전 버전(키체인 저장) 호환용 읽기 전용
private enum LegacyKeychain {
    enum Result { case found(String), notFound, denied }

    static func get(_ account: String) -> Result {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "LearningXViewer",
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecItemNotFound { return .notFound }
        guard status == errSecSuccess, let data = out as? Data, let s = String(data: data, encoding: .utf8) else { return .denied }
        return .found(s)
    }
}

// MARK: - 디버그 로그 (확장 프로그램의 '디버그 로그 출력' 대응)

struct LogEntry: Identifiable, Hashable {
    enum Level: String { case info, error }
    let id = UUID()
    let date: Date
    let level: Level
    let message: String
}

@MainActor @Observable
final class DebugLog {
    static let shared = DebugLog()
    private(set) var entries: [LogEntry] = []

    nonisolated static func log(_ message: String, level: LogEntry.Level = .info) {
        guard UserDefaults.standard.bool(forKey: "debugMode") else { return }
        let entry = LogEntry(date: Date(), level: level, message: message)
        Task { @MainActor in
            shared.entries.append(entry)
            if shared.entries.count > 2000 { shared.entries.removeFirst(shared.entries.count - 2000) }
        }
        #if DEBUG
        // stdout 은 MCP 모드에서 JSON-RPC 통로이므로 로그는 항상 stderr 로
        FileHandle.standardError.write(Data("[\(level.rawValue)] \(message)\n".utf8))
        #endif
    }

    func clear() { entries.removeAll() }

    var text: String {
        entries.map { "\(Fmt.fullDate.string(from: $0.date)) [\($0.level.rawValue)] \($0.message)" }
            .joined(separator: "\n")
    }
}

// MARK: - 오프라인 응답 캐시

final class ResponseCache: @unchecked Sendable {
    let directory: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(namespace: String) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("LearningXViewer/Cache/\(namespace)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func file(_ key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(hash + ".json")
    }

    func store<T: Encodable>(_ value: T, key: String) {
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: file(key), options: .atomic)
    }

    func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = try? Data(contentsOf: file(key)) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    static func clearAll() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: base.appendingPathComponent("LearningXViewer/Cache"))
    }

    static func totalSize() -> Int {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearningXViewer/Cache")
        guard let e = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total = 0
        for case let url as URL in e {
            total += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }
}

extension Notification.Name {
    static let lmsUsedCache = Notification.Name("lmsUsedCache")
}
