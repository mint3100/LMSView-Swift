import SwiftUI
import UserNotifications

/// 진입점: `--mcp` 로 실행하면 화면 없이 MCP 서버(stdio)로, 아니면 일반 앱으로 동작한다.
@main
enum AppEntry {
    static func main() {
        if CommandLine.arguments.contains("--mcp") {
            // MCP 프로세스는 화면이 없다. AppKit 을 처음 쓰는 순간 macOS 는 Info.plist 를 보고 이 프로세스를 등록하는데,
            // 그대로 두면 일반 앱으로 등록되어 Dock 에 LMS View 가 잠깐(또는 계속) 나타난다.
            // 등록 전에 이 프로세스의 Info 사전에 백그라운드 전용 표시를 넣어 처음부터 Dock 밖에서 시작한다.
            if let info = CFBundleGetInfoDictionary(CFBundleGetMainBundle()) {
                let dict = unsafeBitCast(info, to: NSMutableDictionary.self)
                dict["LSBackgroundOnly"] = true
            }
            NSApplication.shared.setActivationPolicy(.prohibited)
            MCPServer.start()
            RunLoop.main.run()
        } else {
            LearningXViewerApp.main()
        }
    }
}

struct LearningXViewerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppState.shared
    @AppStorage("showMenuBar") private var showMenuBar = true

    var body: some Scene {
        Window("LMS View", id: "main") {
            RootView()
                .environment(app)
                .themed()
                .id(app.languageVersion)
        }
        // 창 최소 크기는 화면 전체에 frame(minWidth:) 를 거는 대신 각 열의 폭(navigationSplitViewColumnWidth)에서 정한다.
        // 사이드바 화면 전체에 최소 크기를 걸면 사이드바 애니메이션이 끊긴다 (Apple 포럼 thread 775713, DTS 권장 방식).
        .windowResizability(.contentSize)
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("LMS") {
                Button(L("새로고침")) { Task { await app.refreshAll() } }
                    .keyboardShortcut("r")
                    .disabled(!app.isConfigured)
                Button(L("브라우저에서 LMS 열기")) { app.openLMS() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Divider()
                Button(L("다가오는 마감 .ics 내보내기…")) { ICSExporter.save(app.upcomingDeadlines) }
                    .disabled(!app.isConfigured)
            }
        }

        Window(L("블록 쌓기"), id: "game") {
            GameWindowView()
        }
        .defaultSize(width: 640, height: 720)

        WindowGroup(L("강의 재생"), id: "lecture", for: LectureTarget.self) { $target in
            LecturePlayerWindow(target: target).environment(app).themed()
        }
        .defaultSize(width: 1180, height: 780)

        WindowGroup(L("영상 재생"), id: "video", for: VideoTarget.self) { $target in
            QuickPlayerWindow(target: target).environment(app).themed()
        }
        .defaultSize(width: 1080, height: 660)

        Settings {
            SettingsView().environment(app).themed().id(app.languageVersion)
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarContent().environment(app).themed().id(app.languageVersion)
        } label: {
            MenuBarLabel().environment(app)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let notificationDelegate = NotificationDelegate()

    /// 로그인 항목으로 실행되었는지 (macOS 가 보내는 실행 이벤트로 판단)
    private var launchedAsLoginItem = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventID == kAEOpenApplication,
           event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            launchedAsLoginItem = true
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 로그인 시 자동 실행 + '메뉴 막대로만 시작' → 창을 닫고 메뉴 막대 아이콘으로만 둔다.
        let d = UserDefaults.standard
        if launchedAsLoginItem && d.bool(forKey: "startInMenuBar") && d.object(forKey: "showMenuBar") as? Bool != false {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NSApp.windows.filter { $0.identifier?.rawValue.contains("main") == true || $0.title == "LMS View" || $0.title == "LMS View" }
                    .forEach { $0.close() }
            }
        }
        UNUserNotificationCenter.current().delegate = notificationDelegate
        // MCP(에이전트)가 보내는 요청 수신
        DistributedNotificationCenter.default().addObserver(forName: AppBridge.notificationName, object: nil, queue: .main) { note in
            guard let json = note.object as? String, let request = AppBridge.decode(json) else { return }
            Task { @MainActor in AppState.shared.handle(request) }
        }
        ThemeSettings.shared.applyAppearance()
        AppState.shared.bootstrap()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.pathExtension.lowercased() == ThemeFiles.fileExtension {
            DispatchQueue.main.async { ThemeFiles.importWithConfirm(url) }
        }
    }

    /// 창을 닫아도 메뉴 막대 위젯과 알림이 계속 동작하도록 앱은 유지한다.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey: "showMenuBar")
    }
}

// MARK: - 메뉴 막대 위젯

struct MenuBarLabel: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let urgent = app.upcomingDeadlines.filter { $0.due.timeIntervalSinceNow < 86_400 }.count
        HStack(spacing: 2) {
            Image(systemName: urgent > 0 ? "graduationcap.fill" : "graduationcap")
            if urgent > 0 { Text("\(urgent)") }
        }
    }
}

struct MenuBarContent: View {
    @Environment(AppState.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("다가오는 마감")).font(.headline)
                Spacer()
                Button {
                    Task { await app.refreshAll() }
                } label: {
                    if app.isRefreshing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                }
                .buttonStyle(.borderless)
            }
            .padding(12)
            Divider()

            if !app.isConfigured {
                Text(L("앱에서 API 토큰을 먼저 등록하세요.")).foregroundStyle(.secondary).padding(12)
            } else {
                if app.lxConnected {
                    HStack(spacing: 6) {
                        ForEach([LXItemType.video, .assignment, .quiz]) { t in
                            let n = app.lxCount(t)
                            Text("\(t.summaryLabel) \(n)")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(n > 0 ? Color.lx(t) : Color.lxInactive, in: Capsule())
                        }
                    }
                    .padding(.horizontal, 12).padding(.top, 10)
                }
                let items = Array(app.upcomingDeadlines.prefix(10))
                if items.isEmpty {
                    Text(L("예정된 마감이 없습니다 🎉")).foregroundStyle(.secondary).padding(12)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(items) { item in
                                Button {
                                    app.open(item.url)
                                } label: {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: item.icon)
                                            .foregroundStyle(iconColor(item))
                                            .frame(width: 16)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title).lineLimit(1)
                                            Text(item.courseName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                            CountdownText(due: item.due)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 380)
                }
            }

            Divider()
            HStack {
                Button(L("앱 열기")) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Button(L("LMS 가기")) { app.openLMS() }
                Spacer()
                Button(L("종료")) { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .padding(12)
        }
        .frame(width: 340)
    }

    private func iconColor(_ item: DeadlineItem) -> Color {
        if case .learningX(let t) = item.source { return .lx(t) }
        return .lxAssignment
    }
}
