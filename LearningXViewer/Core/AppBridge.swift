import Foundation
import AppKit

/// MCP 프로세스(--mcp) → 화면이 있는 앱으로 보내는 요청.
/// 앱이 켜져 있으면 분산 알림으로 전달하고, 꺼져 있으면 `--request <json>` 인자로 앱을 실행한다.
struct AppRequest: Codable, Equatable {
    enum Action: String, Codable {
        case lxLogin         // LearningX 로그인 창 열기
        case relogin         // LMS 다시 로그인 (API 토큰 새로 발급)
        case renewSession    // LearningX 세션 자동 갱신 시도
        case lecture         // 앱 안 공식 플레이어 창
        case video           // 앱 플레이어(배속) 창
        case show            // 특정 화면으로 이동
        case refresh         // 새로고침
        case downloadVideos  // 강의 영상 다운로드 (앱에서 진행 → 에이전트 앱을 꺼도 계속)
        case downloadFiles   // 과목 파일 일괄 다운로드
        case cancelDownloads // 영상·파일 다운로드 취소

        /// 창을 앞으로 가져오지 않고 뒤에서 처리하는 요청
        var runsInBackground: Bool {
            [.renewSession, .downloadVideos, .downloadFiles, .cancelDownloads, .refresh].contains(self)
        }
    }

    var action: Action
    var lecture: LectureTarget? = nil
    var video: VideoTarget? = nil
    var screen: String? = nil
    var courseId: Int? = nil
    var tab: String? = nil
    var courseName: String? = nil
    var videos: [AttendanceItem]? = nil
    var files: [FileDownloadTarget]? = nil
    var cancelIds: [String]? = nil
    var cancelAll: Bool? = nil
    var id = UUID()
}

enum AppBridge {
    static let notificationName = Notification.Name("com.local.LearningXViewer.request")
    static let launchArgument = "--request"
    /// 이보다 큰 요청(파일 목록 등)은 파일로 넘기고 경로만 보낸다.
    private static let inlineLimit = 8_000
    private static let spoolPrefix = "@"

    private static var spoolDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearningXViewer/Requests", isDirectory: true)
    }

    static func encode(_ r: AppRequest) -> String? {
        guard let data = try? JSONEncoder().encode(r), let json = String(data: data, encoding: .utf8) else { return nil }
        guard data.count > inlineLimit else { return json }
        let dir = spoolDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = dir.appendingPathComponent("\(r.id.uuidString).json")
        guard (try? data.write(to: file, options: .atomic)) != nil else { return json }
        return spoolPrefix + file.path
    }

    static func decode(_ s: String) -> AppRequest? {
        var data = Data(s.utf8)
        if s.hasPrefix(spoolPrefix) {
            let file = URL(fileURLWithPath: String(s.dropFirst()))
            // 우리 요청 폴더 안의 파일만 읽는다
            guard file.deletingLastPathComponent().standardizedFileURL.path == spoolDirectory.standardizedFileURL.path,
                  let spooled = try? Data(contentsOf: file) else { return nil }
            try? FileManager.default.removeItem(at: file)
            data = spooled
        }
        return try? JSONDecoder().decode(AppRequest.self, from: data)
    }

    /// 실행 인자로 전달된 요청 (앱이 꺼져 있을 때 MCP 가 실행한 경우)
    static var launchRequest: AppRequest? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: launchArgument), i + 1 < args.count else { return nil }
        return decode(args[i + 1])
    }

    /// 화면이 있는 앱 프로세스 (MCP 프로세스 자신은 제외)
    @MainActor
    static var runningApp: NSRunningApplication? {
        let id = Bundle.main.bundleIdentifier ?? "com.local.LearningXViewer"
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first { $0.processIdentifier != getpid() && $0.activationPolicy == .regular }
    }

    /// MCP 프로세스에서 호출. 결과 설명을 돌려준다.
    @MainActor
    static func send(_ request: AppRequest, activate: Bool = true) async throws -> String {
        guard let json = encode(request) else { throw MCPToolError(L("요청을 만들지 못했습니다.")) }
        if let app = runningApp {
            DistributedNotificationCenter.default().postNotificationName(notificationName, object: json,
                                                                        userInfo: nil, deliverImmediately: true)
            if activate { app.activate() }
            return L("실행 중인 LMS View 앱에 요청을 보냈습니다.")
        }
        let config = NSWorkspace.OpenConfiguration()
        config.arguments = [launchArgument, json]
        config.activates = activate
        _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config)
        return L("LMS View 앱을 실행했습니다.")
    }
}
