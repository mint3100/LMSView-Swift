import Foundation
import UserNotifications
import WebKit
import AppKit

// MARK: - 알림

enum NotificationManager {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            DebugLog.log("알림 권한: \(granted ? "허용" : "거부") \(error?.localizedDescription ?? "")")
            if !granted {
                FileHandle.standardError.write(Data("[learningx] 알림 권한 없음: \(error?.localizedDescription ?? "사용자가 거부") (앱 위치: \(Bundle.main.bundlePath))\n".utf8))
            }
        }
    }

    static func notify(id: String, title: String, body: String, url: URL? = nil, action: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        var info: [String: String] = [:]
        if let url { info["url"] = url.absoluteString }
        if let action { info["action"] = action }
        content.userInfo = info
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// 마감 N시간 전 예약 알림을 모두 다시 건다. (macOS 대기 알림 한도 64개 → 최대 56개만)
    static func scheduleReminders(for items: [DeadlineItem], leadHours: [Double]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("reminder.") })
        guard !leadHours.isEmpty else { return }

        let now = Date()
        var requests: [UNNotificationRequest] = []
        for item in items.sorted(by: { $0.due < $1.due }) {
            for hours in leadHours {
                let fire = item.due.addingTimeInterval(-hours * 3600)
                guard fire > now.addingTimeInterval(5) else { continue }
                let content = UNMutableNotificationContent()
                content.title = item.courseName
                content.body = "[\(leadLabel(hours)) 마감] \(item.kindLabel): \(item.title)"
                content.sound = .default
                if let url = item.url { content.userInfo = ["url": url.absoluteString] }
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: fire.timeIntervalSince(now), repeats: false)
                requests.append(UNNotificationRequest(identifier: "reminder.\(item.id).\(Int(hours * 60))", content: content, trigger: trigger))
            }
        }
        for r in requests.prefix(56) { try? await center.add(r) }
        DebugLog.log("예약 알림 \(min(requests.count, 56))개 등록")
    }

    static func leadLabel(_ hours: Double) -> String {
        if hours >= 24, hours.truncatingRemainder(dividingBy: 24) == 0 { return "\(Int(hours / 24))일 전" }
        if hours < 1 { return "\(Int(hours * 60))분 전" }
        return "\(Int(hours))시간 전"
    }
}

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let a = info["action"] as? String, let action = AppRequest.Action(rawValue: a) {
            Task { @MainActor in AppState.shared.handle(AppRequest(action: action)) }
        } else if let s = info["url"] as? String, let url = URL(string: s) {
            DispatchQueue.main.async { NSWorkspace.shared.open(url) }
        }
        completionHandler()
    }
}

// MARK: - LearningX 로그인 쿠키(xn_api_token) 읽기

@MainActor
enum LXCookieReader {
    /// 앱 내장 브라우저(기본 데이터 저장소)에 저장된 xn_api_token 쿠키를 찾는다.
    static func token(for host: String) async -> String? {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let now = Date()
        let candidates = cookies.filter { cookie in
            guard cookie.name == "xn_api_token", !cookie.value.isEmpty else { return false }
            if let exp = cookie.expiresDate, exp < now { return false }
            let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return host == domain || host.hasSuffix("." + domain)
        }
        return candidates.map(\.value).first { !JWT.isExpired($0) }
    }

    static func clearSession() async {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await store.removeData(ofTypes: types, modifiedSince: .distantPast)
    }
}

// MARK: - ICS 내보내기

enum ICSExporter {
    static func make(_ items: [DeadlineItem]) -> String {
        let stamp = utc(Date())
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//LMS View//KO", "CALSCALE:GREGORIAN",
                     "X-WR-CALNAME:LearningX 마감", "METHOD:PUBLISH"]
        for item in items {
            lines += [
                "BEGIN:VEVENT",
                "UID:\(item.id)@learningx-viewer",
                "DTSTAMP:\(stamp)",
                "DTSTART:\(utc(item.due.addingTimeInterval(-1800)))",
                "DTEND:\(utc(item.due))",
                "SUMMARY:\(escape("[\(item.kindLabel)] \(item.title)"))",
                "DESCRIPTION:\(escape("\(item.courseName) · 마감 \(Fmt.date(item.due))"))"
            ]
            if let url = item.url { lines.append("URL:\(url.absoluteString)") }
            lines += ["BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:\(escape(item.title))", "TRIGGER:-PT1H", "END:VALARM", "END:VEVENT"]
        }
        lines.append("END:VCALENDAR")
        return lines.joined(separator: "\r\n")
    }

    private static func utc(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f.string(from: d)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    @MainActor
    static func save(_ items: [DeadlineItem]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "LearningX-마감.ics"
        panel.allowedContentTypes = [.init(filenameExtension: "ics") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try make(items).write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

// MARK: - 파일 저장 위치

enum FileLocations {
    static var downloadsRoot: URL {
        if let custom = UserDefaults.standard.string(forKey: "downloadFolder"), !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearningX", isDirectory: true)
    }

    static var previewCache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearningXViewer/files", isDirectory: true)
    }

    static func sanitize(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.newlines)
        let cleaned = name.components(separatedBy: bad).joined(separator: "_").trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "파일" : cleaned
    }

    /// ~/Downloads/LearningX/<과목>/<폴더 경로>/<파일명>
    static func destination(course: String, folderPath: String?, fileName: String) -> URL {
        var url = downloadsRoot.appendingPathComponent(sanitize(course), isDirectory: true)
        if let folderPath {
            let parts = folderPath.split(separator: "/").map(String.init)
            for (i, p) in parts.enumerated() where !(i == 0 && (p == "course files" || p == "unfiled")) {
                url.appendPathComponent(sanitize(p), isDirectory: true)
            }
        }
        return url.appendingPathComponent(sanitize(fileName))
    }
}
