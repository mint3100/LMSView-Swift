import Foundation
import SwiftUI
import AppKit

@MainActor @Observable
final class AppState {
    static let shared = AppState()

    // MARK: 연결 상태
    var baseURLString: String = UserDefaults.standard.string(forKey: "baseURL") ?? ""
    private(set) var client: LMSClient?
    private(set) var lxToken: String?
    var isConfigured: Bool { client != nil }
    var lxConnected: Bool { lxToken != nil }
    var lxStudentId: String? { lxToken.flatMap(JWT.userLogin) }
    var lxTokenExpiry: Date? { lxToken.flatMap(JWT.expiry) }

    // MARK: Canvas 데이터
    var profile: UserProfile?
    var courses: [Course] = [] { didSet { recomputeDerived() } }
    var assignmentsByCourse: [Int: [Assignment]] = [:] { didSet { recomputeDerived() } }
    var announcements: [DiscussionTopic] = []
    var isRefreshing = false
    var lastRefresh: Date?
    var errorMessage: String?
    var isOffline = false
    /// 값이 바뀌면 화면의 개별 로더들이 다시 불러온다.
    var reloadToken = 0

    // MARK: LearningX 데이터 (확장 프로그램 기능)
    var lxTerms: [LXTerm] = []
    var lxTermId: Int?
    var lxCourseNames: [Int: String] = [:] { didSet { recomputeDerived() } }
    var lxTodos: [LXTodoGroup] = [] { didSet { recomputeDerived() } }
    var lxModuleMap: [String: String] = [:] { didSet { recomputeDerived() } }
    var lxProgress: [String: LXProgressState] = [:]
    var lxError: String?
    var lxLoading = false
    var lxLastRefresh: Date?

    // MARK: LearningX 게시판
    /// 과목별 게시판 목록 (안 읽은 글 수 포함)
    var boardsByCourse: [Int: [LXBoard]] = [:]
    /// 최근 30일 게시판 글 (Q&A 게시판 제외, 최신순)
    var boardFeed: [LXBoardPostRef] = []
    /// 이번 실행에서 앱으로 읽은 게시판 글 (다음 새로고침 전까지 읽음으로 표시)
    var readBoardPosts: Set<Int> = []
    var boardUnreadTotal: Int {
        boardsByCourse.values.joined().reduce(0) { $0 + $1.unread }
    }

    func isUnread(_ post: LXBoardPost) -> Bool { post.unread && !readBoardPosts.contains(post.id) }

    /// 앱에서 글을 열었을 때: LMS 에 읽음 처리하고 안 읽은 글 수를 줄인다.
    func markBoardPostRead(courseId: Int, boardId: Int, post: LXBoardPost) {
        guard isUnread(post), let client else { return }
        readBoardPosts.insert(post.id)
        if var list = boardsByCourse[courseId], let i = list.firstIndex(where: { $0.id == boardId }) {
            let b = list[i]
            list[i] = LXBoard(id: b.id, title: b.title, type: b.type, description: b.description, position: b.position,
                              totalPostCount: b.totalPostCount, unreadPostCount: max(0, b.unread - 1),
                              latestPostCreatedAt: b.latestPostCreatedAt, useComment: b.useComment)
            boardsByCourse[courseId] = list
        }
        Task { try? await client.markBoardPostRead(courseId: courseId, boardId: boardId, postId: post.id) }
    }

    private func loadBoards(client: LMSClient) async {
        // Canvas 과목 목록이 아직 없을 수 있어 LearningX 과목도 함께 본다
        let ids = Array(Set(courses.map(\.id)).union(lxCourseNames.keys))
        let since = Date().addingTimeInterval(-30 * 86_400)
        let result = await withTaskGroup(of: (Int, [LXBoard], [LXBoardPostRef]).self) { group in
            for cid in ids {
                group.addTask {
                    guard let boards = try? await client.boards(courseId: cid, cache: false) else { return (cid, [], []) }
                    var refs: [LXBoardPostRef] = []
                    for b in boards where b.kind != "qna" && b.postCount > 0 && (b.latestPostAt ?? .distantPast) >= since {
                        guard let page = try? await client.boardPosts(courseId: cid, boardId: b.id, cache: false) else { continue }
                        refs += page.items.filter { ($0.postedAt ?? .distantPast) >= since }
                            .map { LXBoardPostRef(courseId: cid, board: b, post: $0) }
                    }
                    return (cid, boards, refs)
                }
            }
            var boards: [Int: [LXBoard]] = [:], feed: [LXBoardPostRef] = []
            for await (cid, list, refs) in group {
                if !list.isEmpty { boards[cid] = list }
                feed += refs
            }
            return (boards, feed)
        }
        boardsByCourse = result.0
        boardFeed = result.1.sorted { ($0.post.postedAt ?? .distantPast) > ($1.post.postedAt ?? .distantPast) }
        readBoardPosts = []
    }

    // MARK: 출석 현황 (LearningX 모듈 상세)
    var attendance: [Int: [AttendanceItem]] = [:] { didSet { recomputeDerived() } }
    var attendanceLastRefresh: Date?

    // MARK: MCP(에이전트) → 앱 요청
    var pendingRequest: AppRequest?
    var requestedSelection: SidebarItem?
    var showLXLogin = false
    /// 언어를 바꾸면 올려서 화면을 다시 그리게 한다.
    var languageVersion = 0
    /// 로그인 창에서 Canvas API 토큰도 새로 발급할지 (처음 연결·토큰 만료 시)
    var loginCreatesToken = false

    @ObservationIgnored private var loops: [Task<Void, Never>] = []
    @ObservationIgnored private var bootstrapped = false
    @ObservationIgnored private var cacheObserver: NSObjectProtocol?

    private let defaults = UserDefaults.standard

    // MARK: - 시작

    func bootstrap() {
        guard !bootstrapped else { return }
        bootstrapped = true
        registerDefaults()
        cacheObserver = NotificationCenter.default.addObserver(forName: .lmsUsedCache, object: nil, queue: .main) { _ in
            Task { @MainActor in AppState.shared.isOffline = true }
        }
        lxToken = SecretStore.get("lxToken")
        if let token = SecretStore.get("canvasToken"), let url = LMSClient.normalize(baseURLString) {
            setClient(LMSClient(baseURL: url, canvasToken: token, lxToken: lxToken))
        }
        NotificationManager.requestAuthorization()
        startLoops()
        DownloadStatusWriter.start()
        if let r = AppBridge.launchRequest { handle(r) }
        Task {
            // 앱을 다시 켜면 웹 세션이 끝나 있을 수 있으므로, LearningX 토큰이 없거나 만료됐으면 조용히 새로 받는다.
            if client != nil, lxToken.map(JWT.isExpired) ?? true {
                await renewLXSession()
            } else {
                await syncLXTokenFromCookies()
            }
            await refreshAll()
            // 예전 버전에서 연결해 학교 이름이 저장되지 않은 경우, LMS 주소당 한 번만 학교 목록에서 찾아 둔다.
            await SchoolDirectory.resolveNameOnce(for: baseURL)
        }
    }

    private func registerDefaults() {
        defaults.register(defaults: AppDefaults.values)
    }

    private func setClient(_ c: LMSClient?) {
        client = c
        ClientStore.current = c
    }

    var baseURL: URL? { client?.baseURL ?? LMSClient.normalize(baseURLString) }

    func webURL(_ path: String) -> URL? {
        guard let base = baseURL else { return nil }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    // MARK: - 계정

    /// 토큰을 검증(프로필 조회)한 뒤 저장한다.
    func connect(baseURL raw: String, token: String) async throws {
        guard let url = LMSClient.normalize(raw) else { throw LMSError.invalidBaseURL }
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = LMSClient(baseURL: url, canvasToken: trimmed, lxToken: lxToken)
        let me: UserProfile = try await candidate.get("/api/v1/users/self/profile", cache: false)
        baseURLString = url.absoluteString
        defaults.set(baseURLString, forKey: "baseURL")
        SecretStore.set(trimmed, for: "canvasToken")
        profile = me
        setClient(candidate)
        // 새로고침은 기다리지 않는다 (로그인 창이 새로고침 끝날 때까지 붙잡히지 않게)
        Task {
            await syncLXTokenFromCookies()
            await refreshAll()
        }
    }

    func logout() {
        // 모든 설정을 처음 상태로 (받은 파일은 지우지 않는다)
        if let id = Bundle.main.bundleIdentifier { defaults.removePersistentDomain(forName: id) }
        registerDefaults()
        baseURLString = ""
        SecretStore.set(nil, for: "canvasToken")
        SecretStore.set(nil, for: "lxToken")
        ResponseCache.clearAll()
        ViewCache.store.removeAll()
        setClient(nil)
        lxToken = nil
        profile = nil
        courses = []
        assignmentsByCourse = [:]
        announcements = []
        clearLXData()
        Task { await LXCookieReader.clearSession() }
    }

    func setLXToken(_ token: String?) {
        let t = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        lxToken = (t?.isEmpty ?? true) ? nil : t
        SecretStore.set(lxToken, for: "lxToken")
        if let c = client {
            setClient(LMSClient(baseURL: c.baseURL, canvasToken: c.canvasToken, lxToken: lxToken))
        }
        if lxToken == nil { clearLXData() } else { Task { await refreshLearningX() } }
    }

    private func clearLXData() {
        lxTerms = []; lxTermId = nil; lxCourseNames = [:]; lxTodos = []
        lxModuleMap = [:]; lxProgress = [:]; lxError = nil; lxLastRefresh = nil
        boardsByCourse = [:]; boardFeed = []; readBoardPosts = []
        attendance = [:]; attendanceLastRefresh = nil
    }

    /// 앱 내장 브라우저에 남아있는 최신 xn_api_token 으로 갱신
    @discardableResult
    func syncLXTokenFromCookies() async -> Bool {
        guard let host = baseURL?.host, let token = await LXCookieReader.token(for: host) else { return false }
        if token != lxToken {
            DebugLog.log("쿠키에서 새 xn_api_token 을 읽었습니다.")
            lxToken = token
            SecretStore.set(token, for: "lxToken")
            if let c = client { setClient(LMSClient(baseURL: c.baseURL, canvasToken: c.canvasToken, lxToken: token)) }
        }
        return true
    }

    // MARK: - LearningX 세션 자동 갱신 (Windows 버전과 같은 방식)

    @ObservationIgnored private var renewing = false
    @ObservationIgnored private var lastRenewFailure = Date.distantPast
    private static let adminToolWords = ["관리", "설정", "config", "admin", "운영", "통계", "statistics", "auditor"]   // LMS 도구 이름과 비교하는 값이라 번역하지 않음

    /// 과목에 설치된 LearningX 외부 도구의 일회용 실행 주소 (sessionless_launch), 최대 2개
    private func learningXToolLaunches(_ client: LMSClient) async -> [(name: String, url: URL)] {
        var result: [(String, URL)] = []
        var courseId = courses.first?.id
        if courseId == nil {
            let list: [Course]? = try? await client.getAll("/api/v1/courses", [.init(name: "enrollment_state", value: "active")], maxPages: 1)
            courseId = list?.first { $0.name != nil && $0.accessRestrictedByDate != true }?.id
        }
        guard let cid = courseId,
              let tools: [JSONValue] = try? await client.getAll("/api/v1/courses/\(cid)/external_tools",
                                                               [.init(name: "include_parents", value: "true")], maxPages: 2) else { return result }
        let candidates = tools
            .compactMap { t -> (id: String, name: String, url: String)? in
                guard let id = t["id"]?.string else { return nil }
                return (id, t["name"]?.string ?? "?", t["url"]?.string ?? "")
            }
            .filter { $0.url.localizedCaseInsensitiveContains("/learningx") || $0.name.localizedCaseInsensitiveContains("LearningX") }
            .sorted { a, _ in !Self.adminToolWords.contains { a.name.localizedCaseInsensitiveContains($0) } }
            .prefix(2)
        for tool in candidates {
            if let r: JSONValue = try? await client.get("/api/v1/courses/\(cid)/external_tools/sessionless_launch",
                                                        [.init(name: "id", value: tool.id)], cache: false),
               let s = r["url"]?.string, let u = URL(string: s) {
                result.append((tool.name, u))
            }
        }
        if result.isEmpty { DebugLog.log(L("LearningX 도구를 찾지 못했습니다: {0}", tools.compactMap { $0["name"]?.string }), level: .error) }
        return result
    }

    /// LearningX 세션을 다시 로그인하지 않고 새로 받는다. 실패하면 false (이때만 사용자가 다시 로그인해야 한다).
    @discardableResult
    func renewLXSession() async -> Bool {
        guard !renewing, Date().timeIntervalSince(lastRenewFailure) > 120, let client, let base = baseURL else { return false }
        renewing = true
        defer { renewing = false }
        if await syncLXTokenFromCookies(), let t = lxToken, !JWT.isExpired(t) { return true }

        var sessionURL: URL?
        for path in ["/login/session_token", "/api/v1/login/session_token"] {
            if let r: JSONValue = try? await client.get(path, [.init(name: "return_to", value: base.absoluteString)], cache: false),
               let s = r["session_url"]?.string, let u = URL(string: s) {
                sessionURL = u
                break
            }
        }
        guard let sessionURL else {
            DebugLog.log("이 LMS 는 API 토큰으로 웹 세션을 만들 수 없습니다 (/login/session_token 실패)", level: .error)
            lastRenewFailure = Date()
            return false
        }
        let tools = await learningXToolLaunches(client)
        let token = await HiddenWebSession.refreshLXToken(baseURL: base, sessionURL: sessionURL, tools: tools)
        HiddenWebSession.release()
        guard let token else {
            DebugLog.log("웹 세션은 만들었지만 LearningX 토큰이 생기지 않았습니다. \(HiddenWebSession.lastDiagnostics)", level: .error)
            lastRenewFailure = Date()
            return false
        }
        DebugLog.log("LearningX 세션을 자동으로 새로 받았습니다.")
        lxToken = token
        SecretStore.set(token, for: "lxToken")
        if let c = self.client { setClient(LMSClient(baseURL: c.baseURL, canvasToken: c.canvasToken, lxToken: token)) }
        lxError = nil
        return true
    }

    // MARK: - 로그인 실패 알림

    @ObservationIgnored private var loginFailureNotified = Set<String>()

    /// 로그인이 풀린 것을 알린다. 같은 실패는 다시 성공할 때까지 한 번만. 알림을 누르면 로그인 창이 열린다.
    private func loginFailed(_ kind: String, title: String, body: String, action: AppRequest.Action) {
        guard defaults.bool(forKey: "notifyLoginFailure"), !loginFailureNotified.contains(kind) else { return }
        loginFailureNotified.insert(kind)
        DebugLog.log("로그인 실패 알림: \(kind)", level: .error)
        NotificationManager.notify(id: "login.\(kind)", title: title, body: body, action: action.rawValue)
    }

    private func loginRecovered(_ kind: String) { loginFailureNotified.remove(kind) }

    /// 로그인 창 열기 (createToken: Canvas API 토큰도 새로 발급)
    func openLogin(createToken: Bool) {
        loginCreatesToken = createToken || !isConfigured
        showLXLogin = true
    }

    // MARK: - 주기 작업

    private func startLoops() {
        loops.forEach { $0.cancel() }
        loops = [
            // 자동 새로고침
            Task { [weak self] in
                while !Task.isCancelled {
                    let minutes = max(UserDefaults.standard.integer(forKey: "refreshMinutes"), 0)
                    try? await Task.sleep(for: .seconds(minutes == 0 ? 300 : Double(minutes) * 60))
                    guard minutes > 0, let self, !Task.isCancelled else { continue }
                    await self.refreshAll()
                }
            },
            // 시간이 지나 마감이 지난 항목을 목록에서 빼기 위해 5분마다 파생 값 갱신
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5 * 60))
                    self?.recomputeDerived()
                }
            },
            // 세션 유지 (확장 프로그램의 keepAlive: 15분)
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(15 * 60))
                    await self?.keepAlive()
                }
            },
            // 마감 알림 검사 (확장 프로그램의 deadlineCheck: 60분)
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60 * 60))
                    guard let self else { return }
                    if self.lxConnected { await self.refreshLearningX() }
                }
            }
        ]
    }

    private func keepAlive() async {
        // LearningX 토큰(유효 4시간)이 20분 안에 만료되면 미리 새로 받는다.
        if isConfigured, let exp = lxTokenExpiry, exp.timeIntervalSinceNow < 20 * 60 {
            await renewLXSession()
        }
        guard let client, lxConnected else { return }
        DebugLog.log("keepAlive 세션 연장")
        do { try await client.lxKeepAlive() }
        catch LMSError.lxExpired { await renewLXSession() }
        catch { DebugLog.log(L("세션 연장 통신 장애: {0}", error.localizedDescription), level: .error) }
    }

    // MARK: - 새로고침

    func refreshAll() async {
        guard client != nil, !isRefreshing else { return }
        isRefreshing = true
        isOffline = false
        errorMessage = nil
        async let canvas: Void = refreshCanvas()
        async let lx: Void = refreshLearningX()
        _ = await (canvas, lx)
        lastRefresh = Date()
        reloadToken += 1
        isRefreshing = false
        await scheduleReminders()
    }

    func refreshCanvas() async {
        guard let client else { return }
        do {
            async let me: UserProfile = client.get("/api/v1/users/self/profile")
            var q: [URLQueryItem] = [
                .init(name: "include[]", value: "term"),
                .init(name: "include[]", value: "teachers"),
                .init(name: "include[]", value: "total_scores")
            ]
            if defaults.bool(forKey: "showPastCourses") {
                q += [.init(name: "state[]", value: "available"), .init(name: "state[]", value: "completed")]
            } else {
                q.append(.init(name: "enrollment_state", value: "active"))
            }
            let courseQuery = q
            async let courseList: [Course] = client.getAll("/api/v1/courses", courseQuery)

            let (p, cs) = try await (me, courseList)
            profile = p
            courses = cs
                .filter { $0.name != nil && $0.accessRestrictedByDate != true }
                .sorted { ($0.term?.startAt ?? .distantPast, $1.cleanName) > ($1.term?.startAt ?? .distantPast, $0.cleanName) }

            async let a = loadAssignments(client: client, courses: courses)
            async let n = loadAnnouncements(client: client, courses: courses)
            let (assignments, anns) = await (a, n)
            assignmentsByCourse = assignments
            announcements = anns
            detectChanges()
            loginRecovered("lms")
        } catch {
            errorMessage = error.localizedDescription
            if case LMSError.invalidToken = error {
                loginFailed("lms", title: L("LMS 로그인이 풀렸습니다"),
                            body: L("API 토큰이 만료되었거나 삭제되었습니다. 눌러서 LMS에 다시 로그인하세요."), action: .relogin)
            }
            DebugLog.log("Canvas 새로고침 실패: \(error)", level: .error)
        }
    }

    private func loadAssignments(client: LMSClient, courses: [Course]) async -> [Int: [Assignment]] {
        await withTaskGroup(of: (Int, [Assignment]?).self) { group in
            for course in courses {
                group.addTask {
                    let list: [Assignment]? = try? await client.getAll(
                        "/api/v1/courses/\(course.id)/assignments",
                        [.init(name: "include[]", value: "submission"), .init(name: "order_by", value: "due_at")])
                    return (course.id, list)
                }
            }
            var out: [Int: [Assignment]] = [:]
            for await (id, list) in group { if let list { out[id] = list } }
            return out
        }
    }

    private func loadAnnouncements(client: LMSClient, courses: [Course]) async -> [DiscussionTopic] {
        let codes = courses.map { "course_\($0.id)" }
        let start = Fmt.isoString(Date().addingTimeInterval(-120 * 86_400))
        let end = Fmt.isoString(Date().addingTimeInterval(86_400))
        let chunks = stride(from: 0, to: codes.count, by: 10).map { Array(codes[$0..<min($0 + 10, codes.count)]) }
        return await withTaskGroup(of: [DiscussionTopic].self) { group in
            for chunk in chunks {
                group.addTask {
                    var q = chunk.map { URLQueryItem(name: "context_codes[]", value: $0) }
                    q += [.init(name: "start_date", value: start), .init(name: "end_date", value: end)]
                    return (try? await client.getAll("/api/v1/announcements", q, maxPages: 5)) ?? []
                }
            }
            var all: [DiscussionTopic] = []
            for await part in group { all += part }
            return all.sorted { ($0.postedAt ?? .distantPast) > ($1.postedAt ?? .distantPast) }
        }
    }

    // MARK: - LearningX (확장 프로그램 기능)

    func refreshLearningX() async {
        guard let client, lxConnected else { return }
        lxLoading = true
        defer { lxLoading = false }
        do {
            try await loadLearningX(client: client)
            lxError = nil
            loginRecovered("lx")
        } catch LMSError.lxExpired {
            // 다시 로그인하지 않고 세션을 새로 받아 한 번 더 시도
            if await renewLXSession(), let c = self.client, (try? await loadLearningX(client: c)) != nil {
                lxError = nil
                loginRecovered("lx")
            } else {
                lxError = LMSError.lxExpired.localizedDescription
                loginFailed("lx", title: L("LearningX 로그인이 풀렸습니다"),
                            body: L("LearningX 세션을 자동으로 이어받지 못했습니다. 눌러서 다시 로그인하세요."), action: .lxLogin)
            }
        } catch {
            lxError = error.localizedDescription
            DebugLog.log("LearningX 데이터 수집 실패: \(error)", level: .error)
        }
        lxLastRefresh = Date()
        checkLXDeadlines()
        if lxError == nil, let c = self.client { await loadBoards(client: c) }
    }


    private func loadLearningX(client: LMSClient) async throws {
        guard let studentId = client.lxToken.flatMap(JWT.userLogin) else { throw LMSError.lxExpired }
        DebugLog.log("데이터 통신 준비. 학번: \(studentId)")

        let terms: LXTermsResponse = try await client.lxGet(
            "/users/\(studentId)/terms", [.init(name: "include_invited_course_contained", value: "true")])
        lxTerms = terms.enrollmentTerms
        if lxTermId == nil || !lxTerms.contains(where: { $0.id == lxTermId }) {
            lxTermId = (lxTerms.first { $0.isDefault == true } ?? lxTerms.first)?.id
        }
        guard let termId = lxTermId else { lxTodos = []; return }
        let termQuery = [URLQueryItem(name: "term_ids[]", value: String(termId))]

        async let coursesReq: [LXCourse] = client.lxGet("/learn_activities/courses", termQuery)
        async let todosReq: LXTodosResponse = client.lxGet("/learn_activities/to_dos", termQuery)
        let (lxCourses, todos) = try await (coursesReq, todosReq)

        var names: [Int: String] = [:]
        for c in lxCourses { names[c.id] = Course.clean(c.name ?? L("과목 {0}", c.id)) }
        lxCourseNames = names
        lxTodos = todos.toDos
        DebugLog.log("할 일 및 과목 데이터 조회 성공 (\(lxTodoCount)건)")

        // 학기 과목 전체의 모듈 상세를 받아 출석 현황과 동영상 링크 매핑을 함께 만든다.
        var courseIds = Set(lxCourseNames.keys)
        courseIds.formUnion(lxTodos.filter { !$0.todoList.isEmpty }.compactMap { $0.courseId.int })
        if courseIds.isEmpty { courseIds = Set(courses.map(\.id)) }
        let details = await loadModuleDetails(client: client, courseIds: courseIds)
        var map: [String: String] = [:]
        for items in details.values {
            for item in items { if let mid = item.moduleItemId { map[item.id] = mid } }
        }
        lxModuleMap = map
        attendance = details
        attendanceLastRefresh = Date()
        DebugLog.log("모듈 URL 매핑 \(map.count)건, 출석 항목 \(details.values.reduce(0) { $0 + $1.count })건")
        detectAttendanceChanges()
    }

    /// 과목별 modules?include_detail=true 에서 출석 항목(attendance_item)을 모은다.
    private func loadModuleDetails(client: LMSClient, courseIds: Set<Int>) async -> [Int: [AttendanceItem]] {
        await withTaskGroup(of: (Int, [AttendanceItem]?).self) { group in
            for cid in courseIds {
                group.addTask {
                    guard let modules: [JSONValue] = try? await client.lxGet(
                        "/courses/\(cid)/modules", [.init(name: "include_detail", value: "true")]) else { return (cid, nil) }
                    var items: [AttendanceItem] = []
                    for m in modules {
                        guard case .array(let moduleItems)? = m["module_items"] else { continue }
                        let title = m["title"]?.string
                        items += moduleItems.compactMap { AttendanceItem.parse(courseId: cid, moduleTitle: title, item: $0) }
                    }
                    return (cid, items)
                }
            }
            var out: [Int: [AttendanceItem]] = [:]
            for await (cid, items) in group {
                if let items, !items.isEmpty { out[cid] = items }
            }
            return out
        }
    }

    // MARK: - 출석 현황

    func attendanceItems(for courseId: Int) -> [AttendanceItem] {
        (attendance[courseId] ?? []).sorted {
            ($0.week ?? Int.max, $0.lesson ?? Int.max, $0.dueAt ?? .distantFuture) < ($1.week ?? Int.max, $1.lesson ?? Int.max, $1.dueAt ?? .distantFuture)
        }
    }

    var allAttendanceItems: [AttendanceItem] { attendance.values.flatMap { $0 } }

    /// 지금 들어야 하는 강의 (출석/지각 인정 기간 중 미완료), 마감 빠른 순
    var lecturesToWatch: [AttendanceItem] {
        allAttendanceItems.filter(\.needsWatching)
            .sorted { ($0.finalDeadline ?? .distantFuture) < ($1.finalDeadline ?? .distantFuture) }
    }

    func attendanceCourseName(_ id: Int) -> String {
        lxCourseNames[id] ?? course(id)?.cleanName ?? L("과목 {0}", id)
    }

    func attendanceURL(_ item: AttendanceItem) -> URL? {
        let cid = item.courseId
        if let mid = item.moduleItemId {
            return webURL("/courses/\(cid)/modules/items/\(mid)")
        }
        return webURL("/courses/\(cid)/modules")
    }

    /// 지각/결석으로 바뀐 항목 알림
    private func detectAttendanceChanges() {
        guard let login = lxStudentId else { return }
        let key = "seen.attendance.\(baseURL?.host ?? "").\(login)"
        let first = defaults.object(forKey: key) == nil
        var seen = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        for item in allAttendanceItems {
            let label = item.status().label
            defer { seen[item.id] = label }
            guard !first, defaults.bool(forKey: "notifyAttendance"), seen[item.id] != label else { continue }
            let s = item.status()
            if s == .absent || s == .late {
                NotificationManager.notify(id: "att.\(item.id).\(label)",
                                           title: L("{0} 처리 · {1}", label, attendanceCourseName(item.courseId)),
                                           body: item.title, url: attendanceURL(item))
            }
        }
        defaults.set(seen, forKey: key)
    }

    var lxActiveGroups: [LXTodoGroup] { lxTodos.filter { !$0.todoList.isEmpty } }

    var lxTodoCount: Int { lxTodos.reduce(0) { $0 + $1.todoList.count } }

    func lxCount(_ type: LXItemType) -> Int {
        lxTodos.reduce(0) { $0 + $1.todoList.filter { $0.kind == type }.count }
    }

    func lxCourseName(_ id: FlexibleID) -> String {
        if let i = id.int {
            if let n = lxCourseNames[i] { return n }
            if let c = courses.first(where: { $0.id == i }) { return c.cleanName }
        }
        return L("알 수 없는 과목")
    }

    /// 확장 프로그램과 같은 규칙으로 할 일 링크를 만든다.
    func lxURL(for item: LXTodoItem, courseId: FlexibleID) -> URL? {
        let cid = courseId.value
        if item.kind == .video {
            if let tid = item.targetId, let mid = lxModuleMap["\(cid)_\(tid)"] {
                return webURL("/courses/\(cid)/modules/items/\(mid)")
            }
            if let s = item.htmlUrl, let u = URL(string: s) { return u }
            return webURL("/courses/\(cid)/modules")
        }
        if let s = item.htmlUrl, let u = URL(string: s), u.scheme != nil { return u }
        if let s = item.htmlUrl, !s.isEmpty { return webURL(s) }
        return webURL("/courses/\(cid)")
    }

    func progressKey(courseId: FlexibleID, itemId: String) -> String { "\(courseId.value)_\(itemId)" }

    /// 동영상 진도율 조회 (attendance_items)
    func fetchProgress(courseId: FlexibleID, itemId: String) async {
        guard let client else { return }
        let key = progressKey(courseId: courseId, itemId: itemId)
        lxProgress[key] = .loading
        do {
            let data: JSONValue = try await client.lxGet("/courses/\(courseId.value)/attendance_items/\(itemId)", cache: false)
            guard data["item_content_type"]?.string == "commons" else { lxProgress[key] = .failed(L("영상 파일이 아님")); return }
            guard let att = data["attendance_data"], !att.isNull else { lxProgress[key] = .failed(L("출석 데이터 없음")); return }
            let duration = data["item_content_data"]?["duration"]?.double ?? 0
            let progress = att["progress"]?.double ?? 0
            let completed = att["completed"]?.bool ?? false
            lxProgress[key] = .loaded(LXProgress(duration: duration, progress: progress, completed: completed))
            DebugLog.log("진도율 조회 성공 \(key): \(Int(progress))/\(Int(duration))s")
        } catch {
            lxProgress[key] = .failed(error.localizedDescription)
        }
    }

    func fetchAllProgress() async {
        await withTaskGroup(of: Void.self) { group in
            for g in lxActiveGroups {
                for item in g.todoList where item.kind == .video {
                    guard let id = item.targetId else { continue }
                    group.addTask { await self.fetchProgress(courseId: g.courseId, itemId: id) }
                }
            }
        }
    }

    // MARK: - 마감 목록 (메뉴 막대/알림/캘린더 공통)

    var lxDeadlines: [DeadlineItem] {
        lxTodos.flatMap { group in
            group.todoList.compactMap { item -> DeadlineItem? in
                guard let due = item.due else { return nil }
                return DeadlineItem(
                    id: "lx.\(group.courseId.value).\(item.targetId ?? item.displayTitle)",
                    title: item.displayTitle,
                    courseId: group.courseId.int ?? 0,
                    courseName: lxCourseName(group.courseId),
                    due: due,
                    source: .learningX(item.kind),
                    url: lxURL(for: item, courseId: group.courseId))
            }
        }
    }

    var canvasDeadlines: [DeadlineItem] {
        courses.flatMap { course in
            (assignmentsByCourse[course.id] ?? []).compactMap { a -> DeadlineItem? in
                guard a.status() == .upcoming, let due = a.dueAt else { return nil }
                return DeadlineItem(id: "cv.\(a.id)", title: a.title, courseId: course.id, courseName: course.cleanName,
                                    due: due, source: .canvas, url: a.htmlUrl.flatMap(URL.init(string:)))
            }
        }
    }

    // MARK: - 파생 값 캐시
    // 화면(사이드바 배지·대시보드·메뉴 막대)이 다시 그려질 때마다 계산하지 않도록, 원본 데이터가 바뀔 때만 계산해 둔다.

    private(set) var upcomingDeadlines: [DeadlineItem] = []
    private(set) var overdueAssignments: [(Course, Assignment)] = []
    private(set) var attendanceSummary = AttendanceSummary([])
    /// 과목별 7일 안에 마감되는 제출 전 과제 수 (사이드바 배지)
    private(set) var weekPendingByCourse: [Int: Int] = [:]

    func recomputeDerived() {
        upcomingDeadlines = computeUpcomingDeadlines()
        overdueAssignments = computeOverdueAssignments()
        attendanceSummary = AttendanceSummary(allAttendanceItems)
        let weekLater = Date().addingTimeInterval(7 * 86_400)
        weekPendingByCourse = assignmentsByCourse.mapValues { list in
            list.filter { $0.status() == .upcoming && ($0.dueAt ?? .distantFuture) < weekLater }.count
        }
    }

    /// LearningX 할 일이 있으면 그것을 우선으로, 없으면 Canvas 과제로 마감 목록을 만든다.
    /// (둘 다 있으면 LearningX 에 없는 Canvas 과제만 추가)
    private func computeUpcomingDeadlines() -> [DeadlineItem] {
        let now = Date()
        var items = lxDeadlines.filter { $0.due > now }
        let titles = Set(items.map { "\($0.courseId)|\($0.title)" })
        items += canvasDeadlines.filter { $0.due > now && !titles.contains("\($0.courseId)|\($0.title)") }
        return items.sorted { $0.due < $1.due }
    }

    private func computeOverdueAssignments() -> [(Course, Assignment)] {
        let cutoff = Date().addingTimeInterval(-30 * 86_400)
        return courses.flatMap { c in
            (assignmentsByCourse[c.id] ?? []).filter { $0.status() == .missing && ($0.dueAt ?? .distantPast) > cutoff }.map { (c, $0) }
        }.sorted { ($0.1.dueAt ?? .distantPast) > ($1.1.dueAt ?? .distantPast) }
    }

    func course(_ id: Int?) -> Course? {
        guard let id else { return nil }
        return courses.first { $0.id == id }
    }

    // MARK: - 알림

    /// 확장 프로그램과 동일: 24시간 이내 마감 항목을 항목당 한 번만 알린다.
    func checkLXDeadlines() {
        guard defaults.bool(forKey: "notifyLX24h") else { return }
        var notified = defaults.dictionary(forKey: "notifiedTasks") as? [String: Double] ?? [:]
        let now = Date()
        var changed = false
        for group in lxTodos {
            let courseName = lxCourseName(group.courseId)
            for item in group.todoList {
                guard let due = item.due, let raw = item.dueDate else { continue }
                let hoursLeft = due.timeIntervalSince(now) / 3600
                guard hoursLeft > 0, hoursLeft <= 24 else { continue }
                let key = "\(item.displayTitle)_\(raw)"
                guard notified[key] == nil else { continue }
                let rounded = Int(hoursLeft)
                let msg = rounded > 0 ? L("{0}시간 남음", rounded) : L("1시간 미만 남음!")
                NotificationManager.notify(id: "lx24.\(key)", title: courseName, body: "[\(msg)] \(item.displayTitle)",
                                           url: lxURL(for: item, courseId: group.courseId))
                DebugLog.log("[알림 발송] \(courseName) - \(item.displayTitle) (\(msg))")
                notified[key] = due.timeIntervalSince1970
                changed = true
            }
        }
        // 이미 지난 항목은 정리
        let pruned = notified.filter { $0.value > now.timeIntervalSince1970 - 7 * 86_400 }
        if changed || pruned.count != notified.count { defaults.set(pruned, forKey: "notifiedTasks") }
    }

    private func scheduleReminders() async {
        guard defaults.bool(forKey: "notifyReminders") else {
            await NotificationManager.scheduleReminders(for: [], leadHours: [])
            return
        }
        let leads = (defaults.string(forKey: "reminderLeadHours") ?? "")
            .split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        await NotificationManager.scheduleReminders(for: upcomingDeadlines, leadHours: leads)
    }

    /// 새 공지 / 새 성적 감지
    private func detectChanges() {
        guard let pid = profile?.id else { return }
        let prefix = "seen.\(baseURL?.host ?? "").\(pid)"

        let annKey = prefix + ".announcements"
        let firstAnn = defaults.object(forKey: annKey) == nil
        let seenAnn = Set(defaults.array(forKey: annKey) as? [Int] ?? [])
        let newAnn = announcements.filter { !seenAnn.contains($0.id) }
        if !firstAnn && defaults.bool(forKey: "notifyAnnouncements") {
            for a in newAnn.prefix(5) {
                NotificationManager.notify(id: "ann.\(a.id)", title: L("새 공지 · {0}", course(a.courseId)?.cleanName ?? ""),
                                           body: a.title ?? "", url: a.htmlUrl.flatMap(URL.init(string:)))
            }
        }
        defaults.set(Array(seenAnn.union(announcements.map(\.id))), forKey: annKey)

        let gradeKey = prefix + ".grades"
        let firstGrade = defaults.object(forKey: gradeKey) == nil
        let seenGrades = Set(defaults.array(forKey: gradeKey) as? [String] ?? [])
        var current: [String: (Course, Assignment)] = [:]
        for c in courses {
            for a in assignmentsByCourse[c.id] ?? [] {
                if let s = a.submission, s.workflowState == "graded", let score = s.score {
                    current["\(a.id):\(score)"] = (c, a)
                }
            }
        }
        if !firstGrade && defaults.bool(forKey: "notifyGrades") {
            for (key, pair) in current where !seenGrades.contains(key) {
                let (c, a) = pair
                NotificationManager.notify(
                    id: "grade.\(key)", title: L("성적 등록 · {0}", c.cleanName),
                    body: "\(a.title): \(Fmt.score(a.submission?.score)) / \(Fmt.score(a.pointsPossible))",
                    url: a.htmlUrl.flatMap(URL.init(string:)))
            }
        }
        defaults.set(Array(seenGrades.union(current.keys)), forKey: gradeKey)
    }

    // MARK: - 기타

    func open(_ url: URL?) {
        guard let url else { return }
        NSWorkspace.shared.open(url)
    }

    func openLMS() { open(baseURL) }

    /// MCP 프로세스가 보낸 요청 처리
    func handle(_ r: AppRequest) {
        DebugLog.log("MCP 요청: \(r.action.rawValue)")
        if !r.action.runsInBackground { NSApp.activate(ignoringOtherApps: true) }
        switch r.action {
        case .lxLogin:
            openLogin(createToken: false)
        case .relogin:
            openLogin(createToken: true)
        case .renewSession:
            Task { await renewLXSession() }
        case .refresh:
            Task { await refreshAll() }
        case .show:
            if let tab = r.tab { UserDefaults.standard.set(tab, forKey: "lastCourseTab") }
            switch r.screen {
            case "todos": requestedSelection = .todos
            case "attendance": requestedSelection = .attendance
            case "videos": requestedSelection = .downloads
            case "calendar": requestedSelection = .calendar
            case "grades": requestedSelection = .grades
            case "inbox": requestedSelection = .inbox
            case "course": requestedSelection = r.courseId.map { .course($0) } ?? .dashboard
            default: requestedSelection = .dashboard
            }
        case .lecture, .video:
            pendingRequest = r
        case .downloadVideos:
            if let items = r.videos, let name = r.courseName { VideoDownloads.shared.enqueue(items, courseName: name) }
        case .downloadFiles:
            if let cid = r.courseId, let name = r.courseName, let files = r.files {
                CourseFileDownloads.shared.start(courseId: cid, course: name, targets: files)
            }
        case .cancelDownloads:
            let videos = VideoDownloads.shared
            if r.cancelAll == true {
                videos.orderedJobs.filter { $0.state.isActive }.forEach { videos.cancel($0.id) }
                CourseFileDownloads.shared.cancelAll()
            } else {
                (r.cancelIds ?? []).forEach { videos.cancel($0) }
                if let cid = r.courseId, r.cancelIds == nil { CourseFileDownloads.shared.cancel(cid) }
            }
        }
    }
}
