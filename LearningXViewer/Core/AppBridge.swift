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
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            $0.processIdentifier != getpid() && $0.activationPolicy == .regular && !isMCPProcess($0.processIdentifier)
        }
    }

    /// 그 프로세스가 `--mcp` 로 실행된 MCP 서버인지 실행 인자로 판단한다.
    /// 이전 버전의 MCP 프로세스는 일반 앱으로 등록되기도 해서, 등록 정보만으로는 화면이 있는 앱과 구별할 수 없다.
    nonisolated static func isMCPProcess(_ pid: pid_t) -> Bool {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return false }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return false }
        // 구성: argc(Int32), 실행 파일 경로, NUL 채움, 인자들(NUL 로 구분)
        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var i = 4
        while i < size, buffer[i] != 0 { i += 1 }
        while i < size, buffer[i] == 0 { i += 1 }
        var seen: Int32 = 0
        while seen < argc, i < size {
            let start = i
            while i < size, buffer[i] != 0 { i += 1 }
            if String(decoding: buffer[start..<i], as: UTF8.self) == "--mcp" { return true }
            seen += 1
            i += 1
        }
        return false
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
        // 이전 버전의 MCP 프로세스가 앱으로 등록되어 남아 있어도 앱이 열리도록 새로 실행한다 (켜진 앱이 없음은 위에서 확인)
        config.createsNewApplicationInstance = true
        _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config)
        return L("LMS View 앱을 실행했습니다.")
    }
}
