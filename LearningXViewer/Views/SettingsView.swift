import SwiftUI
import ServiceManagement
import UserNotifications

struct SettingsView: View {
    var body: some View {
        TabView {
            AccountSettings().tabItem { Label(L("계정"), systemImage: "person.crop.circle") }
            LearningXSettings().tabItem { Label("LearningX", systemImage: "play.rectangle") }
            NotificationSettings().tabItem { Label(L("알림"), systemImage: "bell") }
            AgentSettings().tabItem { Label(L("에이전트"), systemImage: "point.3.connected.trianglepath.dotted") }
            ThemeSettingsView().tabItem { Label(L("테마"), systemImage: "paintpalette") }
            GeneralSettings().tabItem { Label(L("일반"), systemImage: "gearshape") }
        }
        .frame(width: 640, height: 520)
    }
}

struct AccountSettings: View {
    @Environment(AppState.self) private var app
    @AppStorage("developerMode") private var developerMode = false
    @State private var newToken = ""
    @State private var message: String?
    @State private var confirmLogout = false
    @State private var showRelogin = false
    /// 앱이 학교 이름을 찾아 저장하면 화면이 바로 바뀌도록 지켜본다 (설정창에서 따로 요청하지 않음)
    @AppStorage("schoolName") private var savedSchoolName = ""

    private var schoolLabel: String {
        _ = savedSchoolName
        return SchoolDirectory.name(for: app.baseURL) ?? "-"
    }

    var body: some View {
        Form {
            Section(L("연결")) {
                LabeledContent(L("학교"), value: schoolLabel)
                LabeledContent(L("LMS 주소"), value: app.baseURL?.absoluteString ?? "-")
                LabeledContent(L("사용자"), value: app.profile?.name ?? "-")
                LabeledContent(L("로그인 ID"), value: app.profile?.loginId ?? "-")
                LabeledContent(L("이메일"), value: app.profile?.primaryEmail ?? "-")
            }
            Section {
                Button(L("LMS에 다시 로그인")) { showRelogin = true }
            } header: {
                Text(L("LMS 다시 로그인"))
            } footer: {
                Text(L("토큰이 만료되었거나 LMS에서 삭제했을 때 씁니다. 다시 로그인하면 API 토큰을 새로 발급하고 LearningX도 다시 연결합니다. 예전 토큰은 LMS [계정 → 설정 → 승인된 통합]에서 지울 수 있습니다."))
                    .formFooter()
            }
            if developerMode {
                Section(L("API 토큰 직접 입력 (고급)")) {
                    HStack {
                        SecureField(L("새 액세스 토큰"), text: $newToken)
                        Button(L("저장")) {
                            Task {
                                do {
                                    try await app.connect(baseURL: app.baseURLString, token: newToken)
                                    newToken = ""
                                    message = L("토큰을 교체했습니다.")
                                } catch { message = error.localizedDescription }
                            }
                        }
                        .disabled(newToken.isEmpty)
                    }
                    if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
            }
            Section {
                Button(L("로그아웃 (토큰·캐시·설정 삭제)"), role: .destructive) { confirmLogout = true }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showRelogin) { LXLoginSheet(createToken: true).environment(app) }
        .confirmationDialog(L("로그아웃할까요?"), isPresented: $confirmLogout) {
            Button(L("로그아웃"), role: .destructive) { app.logout() }
        } message: {
            Text(L("저장된 토큰, 오프라인 캐시, 내장 브라우저 로그인 정보가 삭제되고 모든 설정이 처음 상태로 돌아갑니다. 받은 파일은 지우지 않습니다."))
        }
    }
}

struct LearningXSettings: View {
    @Environment(AppState.self) private var app
    @State private var showLogin = false
    @State private var manual = ""

    var body: some View {
        Form {
            Section {
                LabeledContent(L("상태")) {
                    if app.lxConnected {
                        Label(app.lxError == nil ? L("연결됨") : L("오류"), systemImage: app.lxError == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(app.lxError == nil ? .green : .orange)
                    } else {
                        Text(L("연결 안 됨")).foregroundStyle(.secondary)
                    }
                }
                if let id = app.lxStudentId { LabeledContent(L("학번"), value: id) }
                if let exp = app.lxTokenExpiry { LabeledContent(L("세션 만료"), value: Fmt.date(exp)) }
                if let err = app.lxError { Text(err).font(.caption).foregroundStyle(.red) }
                HStack {
                    Button(app.lxConnected ? L("다시 로그인") : L("LMS 로그인으로 연결")) { showLogin = true }
                    if app.lxConnected {
                        Button(L("연결 해제"), role: .destructive) { app.setLXToken(nil) }
                    }
                }
            } header: {
                Text(L("LearningX 세션"))
            } footer: {
                Text(L("할 일 목록, 동영상 진도율, 24시간 마감 알림은 LMS 로그인 세션(xn_api_token 쿠키)으로 조회합니다. 앱이 15분마다 세션을 연장하고, 세션이 끝나면 다시 로그인하지 않아도 자동으로 새로 받습니다."))
                    .formFooter()
            }
            if UserDefaults.standard.bool(forKey: "developerMode") {
                Section(L("토큰 직접 입력 (개발자 모드)")) {
                    HStack {
                        SecureField("xn_api_token", text: $manual)
                        Button(L("저장")) { app.setLXToken(manual); manual = "" }.disabled(manual.isEmpty)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showLogin) { LXLoginSheet().environment(app) }
    }
}

/// 임시 폴더(빌드 폴더 등)에서 실행 중인지. macOS 는 이런 위치의 앱에 알림을 허용하지 않는다.
enum AppLocation {
    static var isTemporary: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/private/tmp") || path.hasPrefix("/tmp") || path.hasPrefix("/private/var/folders")
            || path.hasPrefix("/var/folders") || path.contains("/AppTranslocation/")
    }
}

struct NotificationSettings: View {
    @AppStorage("notifyLX24h") private var notifyLX24h = true
    @AppStorage("notifyReminders") private var notifyReminders = false
    @AppStorage("reminderLeadHours") private var leadHours = "24,1"
    @AppStorage("notifyAnnouncements") private var notifyAnnouncements = true
    @AppStorage("notifyGrades") private var notifyGrades = true
    @AppStorage("notifyAttendance") private var notifyAttendance = true
    @AppStorage("notifyLoginFailure") private var notifyLoginFailure = true
    @State private var authStatus: UNAuthorizationStatus?
    @State private var authError: String?

    private let presets: [(String, Double)] = [(L("3일 전"), 72), (L("1일 전"), 24), (L("6시간 전"), 6), (L("3시간 전"), 3), (L("1시간 전"), 1), (L("30분 전"), 0.5)]

    private var selected: Set<Double> {
        Set(leadHours.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) })
    }

    var body: some View {
        Form {
            Section(L("마감 알림")) {
                Toggle(L("24시간 이내 마감 항목 알림 (확장 프로그램과 동일, 항목당 1회)"), isOn: $notifyLX24h)
                Toggle(L("마감 전 예약 알림"), isOn: $notifyReminders)
                if notifyReminders {
                    HStack {
                        ForEach(presets, id: \.1) { p in
                            Toggle(p.0, isOn: Binding(
                                get: { selected.contains(p.1) },
                                set: { on in
                                    var s = selected
                                    if on { s.insert(p.1) } else { s.remove(p.1) }
                                    leadHours = s.sorted(by: >).map { $0 == $0.rounded() ? String(Int($0)) : String($0) }.joined(separator: ",")
                                }))
                            .toggleStyle(.checkbox)
                        }
                    }
                    .font(.caption)
                }
            }
            Section(L("변경 알림")) {
                Toggle(L("새 공지가 올라오면 알림"), isOn: $notifyAnnouncements)
                Toggle(L("새 성적이 등록되면 알림"), isOn: $notifyGrades)
                Toggle(L("강의가 지각·결석으로 처리되면 알림"), isOn: $notifyAttendance)
                Toggle(L("LMS·LearningX 로그인이 풀리면 알림"), isOn: $notifyLoginFailure)
            }
            Section {
                permissionStatus
                HStack {
                    Button(L("시스템 알림 설정 열기")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                    }
                    Button(L("권한 다시 요청")) { Task { await requestAgain() } }
                    Button(L("테스트 알림 보내기")) {
                        NotificationManager.notify(id: "test.\(UUID())", title: "LMS View", body: L("알림이 정상적으로 동작합니다."))
                    }
                    .disabled(authStatus != .authorized && authStatus != .provisional)
                }
            } header: {
                Text(L("알림 권한"))
            }
        }
        .formStyle(.grouped)
        .task { await refreshStatus() }
    }

    @ViewBuilder private var permissionStatus: some View {
        switch authStatus {
        case .authorized?, .provisional?:
            Label(L("알림이 허용되어 있습니다."), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .denied?:
            VStack(alignment: .leading, spacing: 4) {
                Label(L("알림이 꺼져 있습니다."), systemImage: "bell.slash.fill").foregroundStyle(.red)
                if AppLocation.isTemporary {
                    Text(L("앱이 임시 폴더에서 실행 중이라 macOS가 알림을 막고 있습니다. 앱을 [응용 프로그램] 폴더로 옮긴 뒤 다시 실행하세요."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(L("시스템 설정 → 알림 → LMS View 에서 알림을 켜 주세요.")).font(.caption).foregroundStyle(.secondary)
                }
                if let authError { Text(authError).font(.caption2).foregroundStyle(.tertiary) }
            }
        case .notDetermined?:
            Label(L("아직 알림 권한을 묻지 않았습니다. [권한 다시 요청]을 누르세요."), systemImage: "questionmark.circle").foregroundStyle(.orange)
        default:
            ProgressView().controlSize(.small)
        }
    }

    private func refreshStatus() async {
        authStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func requestAgain() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            authError = nil
        } catch {
            authError = error.localizedDescription
        }
        await refreshStatus()
    }

}

struct GeneralSettings: View {
    @Environment(AppState.self) private var app
    @AppStorage("refreshMinutes") private var refreshMinutes = 30
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("showPastCourses") private var showPastCourses = false
    @AppStorage("debugMode") private var debugMode = false
    @AppStorage("downloadFolder") private var downloadFolder = ""
    @State private var cacheSize = ResponseCache.totalSize()

    var body: some View {
        Form {
            Section(L("언어")) {
                Picker(L("표시 언어"), selection: Binding(get: { Loc.setting }, set: { setLanguage($0) })) {
                    Text(L("시스템 설정")).tag("system")
                    ForEach(Loc.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
            }
            Section(L("데이터")) {
                Picker(L("자동 새로고침"), selection: $refreshMinutes) {
                    Text(L("끄기")).tag(0)
                    Text(L("15분")).tag(15)
                    Text(L("30분")).tag(30)
                    Text(L("1시간")).tag(60)
                    Text(L("3시간")).tag(180)
                }
                Toggle(L("지난 학기 과목도 표시"), isOn: $showPastCourses)
                    .onChange(of: showPastCourses) { _, _ in Task { await app.refreshAll() } }
                HStack {
                    Text(L("오프라인 캐시: {0}", Fmt.bytes(cacheSize)))
                    Spacer()
                    Button(L("캐시 비우기")) { ResponseCache.clearAll(); cacheSize = ResponseCache.totalSize() }
                }
            }
            Section(L("다운로드")) {
                HStack {
                    Text(FileLocations.downloadsRoot.path).font(.caption).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(L("변경…")) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url { downloadFolder = url.path }
                    }
                    if !downloadFolder.isEmpty { Button(L("기본값")) { downloadFolder = "" } }
                }
            }
            Section(L("시작")) {
                Toggle(L("로그인 시 자동 실행"), isOn: Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) }))
                Toggle(L("메뉴 막대로만 시작"), isOn: $startInMenuBar)
                    .disabled(!showMenuBar)
                if let loginItemError { Text(loginItemError).font(.caption).foregroundStyle(.red) }
                Text(L("메뉴 막대로만 시작: 로그인 시 자동 실행될 때 창 없이 메뉴 막대 아이콘으로만 시작합니다."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("표시")) {
                Toggle(L("메뉴 막대에 마감 위젯 표시"), isOn: $showMenuBar)
            }
            Section {
                Toggle(L("개발자 모드"), isOn: Binding(get: { developerMode }, set: { on in
                    if on { confirmDeveloper = true } else { developerMode = false; debugMode = false }
                }))
                if developerMode {
                    Toggle(L("디버그 로그 기록 (사이드바에 표시)"), isOn: $debugMode)
                }
                LabeledContent(L("버전"), value: AppInfo.versionText)
                    .contentShape(Rectangle())
                    .onTapGesture { versionTapped() }
            } footer: {
                Text(L("디버그 로그, 토큰 직접 입력 같은 문제 해결용 메뉴를 보입니다.")).font(.caption)
                    .formFooter()
            }
        }
        .formStyle(.grouped)
        .alert(L("개발자 모드를 켤까요?"), isPresented: $confirmDeveloper) {
            Button(L("켜기")) { developerMode = true }
            Button(L("취소"), role: .cancel) {}
        } message: {
            Text(L("문제 해결용 메뉴가 나타납니다.") + "\n\n" +
                 L("• 디버그 로그: LMS 통신 기록과 응답 원문을 이 Mac에 저장합니다. 과목·성적 등 개인 정보가 들어갈 수 있으니 공유할 때 주의하세요.") + "\n" +
                 L("• 토큰 직접 입력: API 토큰과 LearningX 토큰은 비밀번호와 같습니다. 다른 사람에게 보여 주거나, 출처를 모르는 값을 붙여넣지 마세요.") + "\n\n" +
                 L("평소에는 꺼 두는 것을 권장합니다."))
        }
        .onAppear { launchAtLogin = SMAppService.mainApp.status == .enabled }
    }

    @State private var launchAtLogin = false
    @State private var loginItemError: String?
    @State private var confirmDeveloper = false
    @State private var taps: [Date] = []
    @AppStorage("developerMode") private var developerMode = false
    @AppStorage("startInMenuBar") private var startInMenuBar = false
    @Environment(\.openWindow) private var openWindow

    private func setLanguage(_ code: String) {
        UserDefaults.standard.set(code == "system" ? "" : code, forKey: "language")
        Loc.reload()
        app.languageVersion += 1
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// 버전을 0.5초 안에 세 번 누르면 숨겨진 게임
    private func versionTapped() {
        let now = Date()
        taps = taps.filter { now.timeIntervalSince($0) < 1.0 } + [now]
        if taps.count >= 3 {
            taps = []
            openWindow(id: "game")
        }
    }
}

enum AppInfo {
    static var versionText: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }
}

// MARK: - 에이전트 연동 (MCP)

/// MCP 서버를 등록할 수 있는 클라이언트와 각자의 설정 방식
enum MCPClientTarget: String, CaseIterable, Identifiable {
    case generic, claudeDesktop, claudeCode, codex, vscode, cursor, windsurf, gemini, lmStudio
    var id: String { rawValue }

    enum Format { case mcpServers, vscodeServers, codexTOML, none }

    var name: String {
        switch self {
        case .generic: return L("기타 MCP 클라이언트")
        case .claudeDesktop: return "Claude Desktop"
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex CLI"
        case .vscode: return "VS Code (GitHub Copilot)"
        case .cursor: return "Cursor"
        case .windsurf: return "Windsurf"
        case .gemini: return "Gemini CLI"
        case .lmStudio: return "LM Studio"
        }
    }

    var format: Format {
        switch self {
        case .generic, .claudeDesktop, .cursor, .windsurf, .gemini, .lmStudio: return .mcpServers
        case .vscode: return .vscodeServers
        case .codex: return .codexTOML
        case .claudeCode: return .none
        }
    }

    /// 사용자 전체 설정 파일 (자동 추가 대상)
    var configFile: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch self {
        case .claudeDesktop: return home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
        case .codex: return home.appendingPathComponent(".codex/config.toml")
        case .vscode: return home.appendingPathComponent("Library/Application Support/Code/User/mcp.json")
        case .cursor: return home.appendingPathComponent(".cursor/mcp.json")
        case .windsurf: return home.appendingPathComponent(".codeium/windsurf/mcp_config.json")
        case .gemini: return home.appendingPathComponent(".gemini/settings.json")
        case .lmStudio: return home.appendingPathComponent(".lmstudio/mcp.json")
        case .generic, .claudeCode: return nil
        }
    }

    /// 터미널에서 등록하는 명령 (있는 경우)
    func command(_ exe: String) -> String? {
        switch self {
        case .claudeCode: return "claude mcp add learningx --scope user -- \"\(exe)\" --mcp"
        case .codex: return "codex mcp add learningx -- \"\(exe)\" --mcp"
        default: return nil
        }
    }

    func snippet(_ exe: String) -> String {
        let escaped = exe.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        switch format {
        case .mcpServers, .none:
            return """
            {
              "mcpServers": {
                "learningx": {
                  "command": "\(escaped)",
                  "args": ["--mcp"]
                }
              }
            }
            """
        case .vscodeServers:
            return """
            {
              "servers": {
                "learningx": {
                  "type": "stdio",
                  "command": "\(escaped)",
                  "args": ["--mcp"]
                }
              }
            }
            """
        case .codexTOML:
            return """
            [mcp_servers.learningx]
            command = "\(escaped)"
            args = ["--mcp"]
            """
        }
    }

    var hint: String {
        switch self {
        case .generic: return L("MCP(stdio)를 지원하는 클라이언트라면 이 명령과 인자로 등록하면 됩니다. 대부분 위와 같은 mcpServers 형식의 JSON 설정을 씁니다.")
        case .claudeDesktop: return L("추가한 뒤 Claude Desktop을 완전히 종료했다가 다시 열면 도구가 나타납니다.")
        case .claudeCode: return L("터미널에 붙여넣어 실행하면 모든 프로젝트에서 쓸 수 있습니다.")
        case .codex: return L("명령으로 등록하거나 ~/.codex/config.toml 에 추가합니다. Codex 를 다시 시작하면 적용됩니다.")
        case .vscode: return L("사용자 mcp.json 에 추가하면 Copilot 에이전트 모드에서 쓸 수 있습니다. 프로젝트별로 쓰려면 .vscode/mcp.json 에 넣으세요.")
        case .cursor: return L("~/.cursor/mcp.json 에 추가하면 모든 프로젝트에서 쓸 수 있습니다.")
        case .windsurf: return L("추가한 뒤 Windsurf 의 MCP 서버 목록을 새로 고치세요.")
        case .gemini: return L("~/.gemini/settings.json 에 추가하면 Gemini CLI 를 다시 시작할 때 적용됩니다.")
        case .lmStudio: return L("추가한 뒤 LM Studio 의 Program 탭에서 서버를 켜세요.")
        }
    }
}

struct AgentSettings: View {
    @AppStorage("agentClient") private var clientRaw = MCPClientTarget.generic.rawValue
    @State private var message: String?
    @State private var confirmAdd = false
    @State private var copied: String?

    private var client: MCPClientTarget { MCPClientTarget(rawValue: clientRaw) ?? .generic }
    private var executable: String { Bundle.main.executablePath ?? "LearningXViewer" }
    private var isTemporaryLocation: Bool {
        executable.contains("/DerivedData/") || executable.hasPrefix("/private/tmp") || executable.contains("/Build/Products/")
    }

    var body: some View {
        Form {
            Section {
                Text(L("MCP 를 지원하는 AI 에이전트가 이 앱을 통해 LMS에 직접 접근할 수 있게 하는 서버입니다. 과목·마감·공지·게시판·퀴즈·토론·출석·성적·파일·강의 영상 등 앱의 기능을 {0}개 도구로 제공하고, 앱 화면(로그인 창, 재생 창)도 열 수 있으며, 앱에 등록한 토큰과 LearningX 세션을 그대로 씁니다. 도구 결과는 앱 언어가 한국어면 한국어, 그 밖에는 영어로 나옵니다.", MCPTools.definitions.count))
                    .font(.callout)
                LabeledContent(L("명령")) {
                    Text(executable).font(.caption.monospaced()).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                }
                LabeledContent(L("인자")) { Text("--mcp").font(.caption.monospaced()) }
                LabeledContent(L("전송 방식")) { Text("stdio").font(.caption.monospaced()) }
                if isTemporaryLocation {
                    Label(L("지금 앱이 빌드 폴더에서 실행 중입니다. 앱을 [응용 프로그램] 폴더로 옮긴 뒤 다시 등록하면 경로가 바뀌지 않습니다."),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
            } header: {
                Text(L("에이전트 연동 (MCP)"))
            }

            Section {
                Picker(L("클라이언트"), selection: $clientRaw) {
                    ForEach(MCPClientTarget.allCases) { Text($0.name).tag($0.rawValue) }
                }
                .onChange(of: clientRaw) { message = nil; copied = nil }
                if let command = client.command(executable) {
                    Text(command).font(.caption.monospaced()).textSelection(.enabled)
                    Button(copied == "command" ? L("복사됨 ✓") : L("명령어 복사")) { copy(command, tag: "command") }
                }
                if client.format != .none {
                    Text(client.snippet(executable)).font(.caption.monospaced()).textSelection(.enabled)
                    HStack {
                        Button(copied == "snippet" ? L("복사됨 ✓") : L("설정 복사")) { copy(client.snippet(executable), tag: "snippet") }
                        if let file = client.configFile {
                            Button(L("{0} 설정에 추가…", client.name)) { confirmAdd = true }
                            Text(file.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                                .font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
                Text(client.hint).font(.caption).foregroundStyle(.secondary)
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            } header: {
                Text(L("등록하기"))
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(L("{0} 설정 파일에 learningx 서버를 추가할까요?", client.name), isPresented: $confirmAdd) {
            Button(L("추가")) { add(to: client) }
        } message: {
            Text(L("{0}\n기존 파일은 .bak 으로 백업하고, 다른 서버 설정은 그대로 둡니다.", client.configFile?.path ?? ""))
        }
    }

    private func copy(_ text: String, tag: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = tag
    }

    private func add(to target: MCPClientTarget) {
        guard let url = target.configFile else { return }
        let fm = FileManager.default
        do {
            let existing = try? Data(contentsOf: url)
            let out: Data
            switch target.format {
            case .codexTOML:
                out = Data(Self.mergeTOML(String(decoding: existing ?? Data(), as: UTF8.self), block: target.snippet(executable)).utf8)
            case .mcpServers, .vscodeServers:
                var root: [String: Any] = [:]
                if let existing, !existing.isEmpty {
                    guard let obj = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] else {
                        message = L("설정 파일 형식을 읽을 수 없어 바꾸지 않았습니다. 설정을 복사해 직접 넣어 주세요.")
                        return
                    }
                    root = obj
                }
                let key = target.format == .vscodeServers ? "servers" : "mcpServers"
                var servers = root[key] as? [String: Any] ?? [:]
                var entry: [String: Any] = ["command": executable, "args": ["--mcp"]]
                if target.format == .vscodeServers { entry["type"] = "stdio" }
                servers["learningx"] = entry
                root[key] = servers
                out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            case .none:
                return
            }
            if existing != nil {
                let backup = url.appendingPathExtension("bak")
                try? fm.removeItem(at: backup)
                try fm.copyItem(at: url, to: backup)
            }
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try out.write(to: url, options: .atomic)
            message = L("추가했습니다. {0}을(를) 다시 시작하세요.", target.name)
        } catch {
            message = L("추가하지 못했습니다: {0}", error.localizedDescription)
        }
    }

    /// config.toml 에서 기존 [mcp_servers.learningx] 표를 지우고 새 표를 끝에 붙인다.
    static func mergeTOML(_ text: String, block: String) -> String {
        var kept: [Substring] = []
        var skipping = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") {
                skipping = t == "[mcp_servers.learningx]" || t.hasPrefix("[mcp_servers.learningx.")
            }
            if !skipping { kept.append(line) }
        }
        var body = kept.joined(separator: "\n")
        while body.hasSuffix("\n\n") { body.removeLast() }
        if !body.isEmpty && !body.hasSuffix("\n") { body += "\n" }
        return body + (body.isEmpty ? "" : "\n") + block + "\n"
    }
}


// MARK: - 테마

struct ThemeSettingsView: View {
    @State private var theme = ThemeSettings.shared
    private let presets: [String] = ["#0A84FF", "#5E5CE6", "#BF5AF2", "#FF375F", "#FF9F0A", "#30D158", "#40C8E0", "#8E8E93"]

    var body: some View {
        @Bindable var theme = theme
        Form {
            Section(L("모드")) {
                Picker(L("모드"), selection: $theme.mode) {
                    Text(L("시스템 설정")).tag("system")
                    Text(L("라이트")).tag("light")
                    Text(L("다크")).tag("dark")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Section {
                Toggle(L("macOS 강조색 사용"), isOn: Binding(get: { theme.accentHex.isEmpty },
                                                            set: { theme.accentHex = $0 ? "" : (presets.first ?? "#0A84FF") }))
                if !theme.accentHex.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(presets, id: \.self) { hex in
                            Circle().fill(Color(hexString: hex) ?? .gray)
                                .frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(.white, lineWidth: theme.accentHex == hex ? 2.5 : 0))
                                .shadow(radius: theme.accentHex == hex ? 2 : 0)
                                .onTapGesture { theme.accentHex = hex }
                        }
                        Spacer()
                        ColorPicker(L("사용자 지정…"), selection: Binding(get: { theme.accent ?? .accentColor },
                                                                       set: { theme.accentHex = $0.hexString }), supportsOpacity: false)
                    }
                }
            } header: {
                Text(L("강조색"))
            } footer: {
                Text(L("선택 표시, 스위치, 강조 버튼, 사이드바 선택 막대 등에 쓰입니다.")).font(.caption)
                    .formFooter()
            }
            Section {
                HStack {
                    if let img = theme.backgroundImage {
                        Image(nsImage: img).resizable().scaledToFill().frame(width: 96, height: 60).clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        Text(L("없음")).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("이미지 선택…")) { theme.pickBackground() }
                    if theme.hasBackground { Button(L("없애기")) { theme.removeBackground() } }
                }
                if theme.hasBackground {
                    Picker(L("맞춤"), selection: $theme.fit) {
                        Text(L("채우기")).tag("fill")
                        Text(L("맞춤")).tag("fit")
                        Text(L("늘이기")).tag("stretch")
                        Text(L("가운데")).tag("center")
                    }
                    LabeledContent(L("이미지 진하기")) {
                        Slider(value: $theme.opacity, in: 10...100, step: 5) { EmptyView() }
                        Text("\(Int(theme.opacity))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                    LabeledContent(L("카드 불투명도")) {
                        Slider(value: $theme.cardOpacity, in: 0...100, step: 5) { EmptyView() }
                        Text("\(Int(theme.cardOpacity))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
            } header: {
                Text(L("배경 이미지"))
            } footer: {
                Text(L("대시보드 등 오른쪽 내용 영역 뒤에 깔립니다. 낮추면 카드 뒤로 이미지가 비칩니다. 글자가 잘 읽히도록 조절하세요.")).font(.caption)
                    .formFooter()
            }
            Section {
                HStack {
                    Button(L("테마 불러오기…")) { ThemeFiles.pickAndImport() }
                    Button(L("현재 테마 내보내기…")) { ThemeFiles.export() }
                    Spacer()
                    Button(L("기본값으로")) { theme.resetToDefaults() }
                }
            } footer: {
                Text(L("모드·강조색·배경 이미지를 하나의 {0} 파일로 저장해 다른 컴퓨터나 친구와 주고받을 수 있습니다. Windows 버전과 같은 형식입니다.", ".lvtheme")).font(.caption)
                    .formFooter()
            }
        }
        .formStyle(.grouped)
    }
}
