import Foundation
import AppKit

/// MCP 로 노출하는 LMS 도구들. 모든 시간은 이 Mac 의 시간대(ISO 8601, 예: +09:00)로 돌려준다.
enum MCPTools {

    static let instructions = """
    LMS View: 사용자의 LearningX 2.0(Canvas 기반) LMS 계정에 연결된 도구입니다.
    - 과목, 마감(과제·동영상·퀴즈), 공지, 모듈, 파일, 성적, 출석, 캘린더, 메시지를 조회할 수 있습니다.
    - 무엇을 해야 하는지 물으면 get_upcoming_deadlines 와 get_learningx_todos 를 먼저 쓰세요.
    - course_id 는 list_courses 로 확인합니다. 과목 이름으로 요청받으면 list_courses 로 ID를 찾으세요.
    - 시간은 모두 사용자 현지 시간대(ISO 8601)입니다. remaining 필드는 남은 시간을 사람이 읽기 쉽게 적은 것입니다.
    - 강의 동영상은 '파일' 메뉴가 아니라 LearningX 강의 콘텐츠에 있습니다. 영상 관련 요청에는 list_lecture_videos, download_lecture_video, get_video_downloads, open_lecture_video 를 쓰세요.
    - 영상 다운로드는 시작만 하고 바로 응답합니다. 진행 상황은 get_video_downloads 로 확인하세요. 받은 영상은 개인 학습용이며, 다운로드한 영상 시청은 출석에 반영되지 않습니다.
    - reply_conversation 은 실제로 메시지를 보내고, download_file / download_lecture_video 는 이 Mac 에 파일을 저장합니다. 사용자가 원할 때만 쓰세요.
    - 동영상 진도·출석은 LearningX 세션이 필요합니다. 만료되었다는 오류가 나면 사용자에게 LMS View 앱에서 LMS에 다시 로그인해 달라고 안내하세요.
    """

    // MARK: - 도구 정의

    private static func tool(_ name: String, _ title: String, _ description: String,
                             _ properties: [String: [String: Any]] = [:], required: [String] = [],
                             readOnly: Bool = true, destructive: Bool = false) -> [String: Any] {
        [
            "name": name,
            "title": title,
            "description": description,
            "inputSchema": ["type": "object", "properties": properties, "required": required],
            "annotations": ["title": title, "readOnlyHint": readOnly, "destructiveHint": destructive,
                            "idempotentHint": readOnly, "openWorldHint": true]
        ]
    }

    private static func int(_ d: String) -> [String: Any] { ["type": "integer", "description": d] }
    private static func str(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
    private static func bool(_ d: String) -> [String: Any] { ["type": "boolean", "description": d] }
    private static func enumStr(_ d: String, _ values: [String]) -> [String: Any] { ["type": "string", "description": d, "enum": values] }

    private static let courseId = int("과목 ID (list_courses 로 확인)")

    static var definitions: [[String: Any]] {
        [
            tool("get_profile", "내 정보", "LMS 사용자 정보와 연결 상태(Canvas 토큰, LearningX 세션)를 확인합니다."),
            tool("list_courses", "수강 과목", "수강 중인 과목 목록(ID, 이름, 학기, 교수, 현재 점수)을 가져옵니다.",
                 ["include_past": bool("지난 학기 과목 포함 (기본 false)")]),
            tool("get_upcoming_deadlines", "다가오는 마감",
                 "아직 하지 않은 과제·동영상 강의·퀴즈의 마감을 가까운 순으로 모아 보여줍니다. (LearningX 할 일 + Canvas 미제출 과제)",
                 ["days": int("앞으로 며칠까지 볼지 (기본 14)"), "term_id": int("LearningX 학기 ID (list_learningx_terms, 생략하면 현재 학기)")]),
            tool("get_learningx_todos", "LearningX 할 일",
                 "LearningX 할 일 목록(동영상/과제/퀴즈)을 과목별로 가져옵니다. 동영상은 바로 열 수 있는 링크를 포함합니다.",
                 ["term_id": int("LearningX 학기 ID (list_learningx_terms, 생략하면 현재 학기)")]),
            tool("list_assignments", "과제 목록", "과목의 과제 목록과 제출 상태·점수를 가져옵니다.",
                 ["course_id": courseId,
                  "status": enumStr("상태 필터 (기본 all)", ["all", "upcoming", "missing", "submitted", "graded"])],
                 required: ["course_id"]),
            tool("get_assignment", "과제 상세", "과제 설명(본문), 마감, 배점, 제출 방식, 내 제출 상태를 가져옵니다.",
                 ["course_id": courseId, "assignment_id": int("과제 ID")], required: ["course_id", "assignment_id"]),
            tool("list_announcements", "공지 목록", "최근 공지를 가져옵니다. course_id 를 빼면 모든 과목의 공지를 모읍니다.",
                 ["course_id": int("과목 ID (생략하면 전체 과목)"), "days": int("최근 며칠 (기본 30)"),
                  "limit": int("최대 개수 (기본 20)"), "include_body": bool("본문 포함 (기본 false)")]),
            tool("get_announcement", "공지 상세", "공지 본문(텍스트)과 첨부파일을 가져옵니다.",
                 ["course_id": courseId, "announcement_id": int("공지 ID")], required: ["course_id", "announcement_id"]),
            tool("list_modules", "모듈", "과목의 주차별 모듈과 학습 항목(완료 여부, 마감)을 가져옵니다.",
                 ["course_id": courseId], required: ["course_id"]),
            tool("get_page", "페이지", "과목 페이지 본문을 가져옵니다. page_url 을 빼면 과목 홈(첫 페이지)을 가져옵니다.",
                 ["course_id": courseId, "page_url": str("페이지 URL 이름(slug)")], required: ["course_id"]),
            tool("get_syllabus", "강의계획서", "과목 강의계획서 본문을 가져옵니다.", ["course_id": courseId], required: ["course_id"]),
            tool("list_files", "파일 목록", "과목 파일(강의자료) 목록을 가져옵니다.",
                 ["course_id": courseId, "query": str("파일 이름 검색어")], required: ["course_id"]),
            tool("download_file", "파일 다운로드",
                 "LMS 파일을 이 Mac 의 다운로드 폴더(~/Downloads/LearningX/<과목>/)에 저장하고 경로를 돌려줍니다.",
                 ["file_id": int("파일 ID"), "course_id": int("과목 ID (폴더 이름에 사용, 선택)")],
                 required: ["file_id"], readOnly: false),
            tool("get_grades", "성적",
                 "성적을 가져옵니다. course_id 를 빼면 과목별 현재 점수, 넣으면 과제 그룹별 비중과 과제별 점수를 보여줍니다.",
                 ["course_id": int("과목 ID (선택)")]),
            tool("get_attendance", "출석 현황",
                 "LearningX 동영상 강의 출석 현황을 가져옵니다. course_id 를 빼면 과목별 출석률·지각·결석과 지금 들어야 할 강의, 넣으면 주차별 강의 목록을 보여줍니다.",
                 ["course_id": int("과목 ID (선택)"), "term_id": int("LearningX 학기 ID (list_learningx_terms, 생략하면 현재 학기)")]),
            tool("get_video_progress", "동영상 진도율", "동영상 강의 하나의 시청 진도율을 조회합니다.",
                 ["course_id": courseId, "item_id": str("출석 항목 ID (get_attendance 의 item_id)")],
                 required: ["course_id", "item_id"]),
            tool("list_calendar_events", "캘린더", "과목 일정과 과제 마감 일정을 가져옵니다.",
                 ["days": int("앞으로 며칠 (기본 14)"), "past_days": int("지난 며칠도 포함 (기본 0)")]),
            tool("list_conversations", "받은 메시지", "LMS 받은 편지함의 대화 목록을 가져옵니다.",
                 ["scope": enumStr("범위 (기본 inbox)", ["inbox", "unread", "starred", "sent"]), "limit": int("최대 개수 (기본 20)")]),
            tool("get_conversation", "메시지 내용", "대화 하나의 모든 메시지를 가져옵니다.",
                 ["conversation_id": int("대화 ID")], required: ["conversation_id"]),
            tool("reply_conversation", "메시지 답장",
                 "대화에 답장을 보냅니다. 실제로 상대방(교수·조교 등)에게 메시지가 전송되므로 사용자가 내용을 확인한 뒤에만 사용하세요.",
                 ["conversation_id": int("대화 ID"), "body": str("보낼 내용")],
                 required: ["conversation_id", "body"], readOnly: false, destructive: false),
            tool("list_lecture_videos", "강의 영상 목록",
                 "LearningX 동영상 강의 목록을 가져옵니다. 출석이 끝난 영상도 포함하며, 이미 이 Mac 에 저장된 영상은 경로를 함께 보여줍니다. course_id 를 빼면 이번 학기 전체 과목.",
                 ["course_id": int("과목 ID (선택)"), "query": str("제목 검색어 (선택)"), "term_id": int("LearningX 학기 ID (list_learningx_terms, 생략하면 현재 학기)")]),
            tool("download_lecture_video", "강의 영상 다운로드",
                 "강의 영상을 ~/Downloads/LearningX/<과목>/강의 영상/ 에 저장하기 시작합니다. 바로 응답하고 다운로드는 백그라운드에서 진행되므로 get_video_downloads 로 확인하세요. 이미 저장된 영상은 건너뜁니다. 개인 학습용으로만 사용해야 합니다.",
                 ["course_id": courseId,
                  "item_ids": ["type": "array", "items": ["type": "string"], "description": "받을 영상의 item_id 목록 (list_lecture_videos 의 item_id)"],
                  "all": bool("true 면 이 과목의 공개된 영상을 모두 받음")],
                 required: ["course_id"], readOnly: false),
            tool("get_video_downloads", "영상 다운로드 상태", "진행 중이거나 끝난 강의 영상 다운로드의 상태(진행률, 저장 경로)를 보여줍니다."),
            tool("open_lecture_video", "강의 영상 열기",
                 "강의 영상을 엽니다. mode=app: LMS View 앱 안 공식 플레이어 창(진도·출석 기록), mode=lms: 기본 브라우저의 공식 플레이어(진도·출석 기록), mode=app_speed: 앱의 배속 플레이어(출석 미반영, 저장된 파일이 있으면 그것을 재생), mode=file: 저장된 파일을 기본 영상 앱으로 엽니다.",
                 ["course_id": courseId, "item_id": str("영상 item_id"),
                  "mode": enumStr("열기 방식 (기본 app)", ["app", "lms", "app_speed", "file"])],
                 required: ["course_id", "item_id"], readOnly: false),
            tool("list_learningx_terms", "LearningX 학기 목록", "LearningX 학기 목록과 현재 선택된 학기를 보여줍니다."),
            tool("select_learningx_term", "LearningX 학기 선택",
                 "이 대화에서 LearningX 할 일·출석·영상 도구가 기본으로 쓸 학기를 바꿉니다.",
                 ["term_id": int("학기 ID (list_learningx_terms)")], required: ["term_id"]),
            tool("list_quizzes", "퀴즈 목록", "과목의 퀴즈 목록(마감, 문항 수, 제한 시간, 응시 횟수, 배점)을 가져옵니다.",
                 ["course_id": courseId], required: ["course_id"]),
            tool("get_quiz", "퀴즈 상세", "퀴즈 안내문과 설정, 내 응시 기록(점수)을 가져옵니다.",
                 ["course_id": courseId, "quiz_id": int("퀴즈 ID")], required: ["course_id", "quiz_id"]),
            tool("list_discussions", "토론 목록", "과목의 토론 게시판 글 목록을 가져옵니다. (공지 제외)",
                 ["course_id": courseId], required: ["course_id"]),
            tool("get_discussion", "토론 상세", "토론 글 본문과 댓글·답글을 가져옵니다.",
                 ["course_id": courseId, "topic_id": int("토론 ID")], required: ["course_id", "topic_id"]),
            tool("list_pages", "페이지 목록", "과목의 페이지 목록을 가져옵니다. 본문은 get_page 로 읽습니다.",
                 ["course_id": courseId], required: ["course_id"]),
            tool("calculate_grade", "예상 점수 계산",
                 "아직 채점되지 않은 과제에 가정 점수를 넣어 최종 점수를 계산합니다. (과제 그룹 비중 반영, 최저점 제외 규칙은 미반영)",
                 ["course_id": courseId,
                  "what_if": ["type": "object", "additionalProperties": ["type": "number"],
                              "description": "과제 ID → 가정 점수. 예: {\"275112\": 9}"]],
                 required: ["course_id"]),
            tool("download_course_files", "과목 파일 전체 다운로드",
                 "과목 파일(강의자료)을 폴더 구조 그대로 ~/Downloads/LearningX/<과목>/ 에 저장하기 시작합니다. 바로 응답하고 백그라운드에서 진행되므로 get_file_downloads 로 확인하세요. 같은 크기의 파일이 이미 있으면 건너뜁니다.",
                 ["course_id": courseId, "query": str("파일 이름 검색어 (일부만 받을 때)")],
                 required: ["course_id"], readOnly: false),
            tool("get_file_downloads", "파일 다운로드 상태", "download_course_files 로 시작한 파일 다운로드의 진행 상황을 보여줍니다."),
            tool("cancel_video_download", "영상 다운로드 취소", "진행 중이거나 대기 중인 강의 영상 다운로드를 취소합니다.",
                 ["course_id": int("과목 ID"), "item_id": str("영상 item_id"), "all": bool("true 면 모든 영상 다운로드 취소")],
                 readOnly: false),
            tool("export_calendar", "캘린더 내보내기",
                 "mode=ics: 다가오는 마감을 .ics 파일로 ~/Downloads/LearningX/ 에 저장합니다. mode=subscribe: LMS 캘린더 피드를 Apple 캘린더 구독 창으로 엽니다. mode=feed_url: 구독 주소만 돌려줍니다.",
                 ["mode": enumStr("방식 (기본 ics)", ["ics", "subscribe", "feed_url"]), "days": int("ics 에 넣을 기간(일, 기본 60)")],
                 readOnly: false),
            tool("get_settings", "앱 설정 보기", "LMS View 앱 설정(알림, 자동 새로고침, 다운로드 폴더 등)을 보여줍니다."),
            tool("update_settings", "앱 설정 바꾸기",
                 "LMS View 앱 설정을 바꿉니다. 바꿀 항목만 settings 에 넣으세요. 항목 이름과 의미는 get_settings 로 확인합니다.",
                 ["settings": ["type": "object", "description": "예: {\"notifyReminders\": true, \"reminderLeadHours\": \"24,3,1\"}"]],
                 required: ["settings"], readOnly: false),
            tool("open_in_app", "앱에서 열기",
                 "LMS View 앱을 앞으로 가져와 특정 화면을 엽니다. (앱이 꺼져 있으면 실행)",
                 ["screen": enumStr("화면", ["dashboard", "todos", "attendance", "videos", "calendar", "grades", "inbox", "course"]),
                  "course_id": int("screen=course 일 때 과목 ID"),
                  "tab": enumStr("screen=course 일 때 탭", ["overview", "announcements", "assignments", "modules", "attendance",
                                                          "files", "quizzes", "discussions", "pages", "grades"])],
                 required: ["screen"], readOnly: false),
            tool("open_learningx_login", "LearningX 로그인 열기",
                 "LearningX 세션이 만료되었을 때 LMS View 앱의 LMS 로그인 창을 엽니다. 사용자가 직접 로그인해야 하며, 로그인하면 이 MCP 도구들도 자동으로 새 세션을 씁니다.", readOnly: false),
            tool("search", "LMS 검색", "과목들의 과제·공지·파일·모듈 항목 제목에서 검색어를 찾습니다.",
                 ["query": str("검색어"), "course_id": int("과목 ID (생략하면 수강 중인 전체 과목)")], required: ["query"])
        ]
    }

    // MARK: - 실행

    static func call(_ name: String, _ args: MCPArgs) async throws -> String {
        do {
            return try await route(name, args)
        } catch LMSError.lxExpired {
            // 실행 중인 앱에 세션 자동 갱신을 부탁하고, 새 세션이 생기면 한 번 더 시도한다.
            invalidateLXToken()
            if await renewViaApp() { return try await route(name, args) }
            throw LMSError.lxExpired
        } catch LMSError.noLXToken {
            invalidateLXToken()
            throw LMSError.noLXToken
        }
    }

    private static func renewViaApp() async -> Bool {
        let before = SecretStore.get("lxToken")
        let running = await MainActor.run { AppBridge.runningApp != nil }
        guard running, (try? await AppBridge.send(AppRequest(action: .renewSession), activate: false)) != nil else { return false }
        for _ in 0..<25 {
            try? await Task.sleep(for: .seconds(1))
            if let t = SecretStore.get("lxToken"), t != before, !JWT.isExpired(t) {
                invalidateLXToken()
                return true
            }
        }
        return false
    }

    private static func invalidateLXToken() {
        tokenLock.lock(); defer { tokenLock.unlock() }
        cachedLXToken = nil
        lxCheckedAt = nil
    }

    private static func route(_ name: String, _ args: MCPArgs) async throws -> String {
        let c = try client()
        switch name {
        case "get_profile": return try await getProfile(c)
        case "list_courses": return try await listCourses(c, args)
        case "get_upcoming_deadlines": return try await upcomingDeadlines(c, args)
        case "get_learningx_todos": return try await learningXTodos(c, args)
        case "list_assignments": return try await listAssignments(c, args)
        case "get_assignment": return try await getAssignment(c, args)
        case "list_announcements": return try await listAnnouncements(c, args)
        case "get_announcement": return try await getAnnouncement(c, args)
        case "list_modules": return try await listModules(c, args)
        case "get_page": return try await getPage(c, args)
        case "get_syllabus": return try await getSyllabus(c, args)
        case "list_files": return try await listFiles(c, args)
        case "download_file": return try await downloadFile(c, args)
        case "get_grades": return try await getGrades(c, args)
        case "get_attendance": return try await getAttendance(c, args)
        case "get_video_progress": return try await videoProgress(c, args)
        case "list_calendar_events": return try await calendar(c, args)
        case "list_conversations": return try await listConversations(c, args)
        case "get_conversation": return try await getConversation(c, args)
        case "reply_conversation": return try await reply(c, args)
        case "search": return try await search(c, args)
        case "list_lecture_videos": return try await listLectureVideos(c, args)
        case "download_lecture_video": return try await downloadLectureVideo(c, args)
        case "get_video_downloads": return try await videoDownloads()
        case "open_lecture_video": return try await openLectureVideo(c, args)
        case "list_learningx_terms": return try await listTerms(c)
        case "select_learningx_term": return try await selectTerm(c, args)
        case "list_quizzes": return try await listQuizzes(c, args)
        case "get_quiz": return try await getQuiz(c, args)
        case "list_discussions": return try await listDiscussions(c, args)
        case "get_discussion": return try await getDiscussion(c, args)
        case "list_pages": return try await listPages(c, args)
        case "calculate_grade": return try await calculateGrade(c, args)
        case "download_course_files": return try await downloadCourseFiles(c, args)
        case "get_file_downloads": return try await fileDownloads()
        case "cancel_video_download": return try await cancelVideoDownload(args)
        case "export_calendar": return try await exportCalendar(c, args)
        case "get_settings": return try getSettings()
        case "update_settings": return try updateSettings(args)
        case "open_in_app": return try await openInApp(args)
        case "open_learningx_login": return try await openLogin()
        default: throw MCPToolError("알 수 없는 도구: \(name)", unknownTool: true)
        }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case LMSError.lxExpired, LMSError.noLXToken:
            return "LearningX 세션이 없거나 만료되었습니다. LMS View 앱을 열고 [설정 → LearningX]에서 LMS에 다시 로그인해 주세요. (open_learningx_login 도구로 로그인 창을 열 수 있습니다)"
        case LMSError.invalidToken:
            return "Canvas API 토큰이 유효하지 않습니다. LMS View 앱에서 토큰을 다시 등록해 주세요."
        default:
            return error.localizedDescription
        }
    }

    /// 토큰은 프로세스당 한 번만 읽는다.
    /// LearningX 토큰은 만료되었을 때만 다시 읽어 앱이 갱신한 세션을 가져온다.
    private static let tokenLock = NSLock()
    private static var cachedCanvasToken: String?
    private static var cachedLXToken: String?
    private static var lxCheckedAt: Date?
    private static var cachedClient: LMSClient?

    private static func client() throws -> LMSClient {
        tokenLock.lock()
        defer { tokenLock.unlock() }
        let base = UserDefaults.standard.string(forKey: "baseURL") ?? ""
        guard let url = LMSClient.normalize(base) else { throw MCPToolError("LMS View 앱에서 먼저 학교 LMS 주소와 API 토큰을 등록해 주세요.") }
        if cachedCanvasToken == nil { cachedCanvasToken = SecretStore.get("canvasToken") }
        guard let token = cachedCanvasToken else {
            throw MCPToolError("LMS View 앱에서 먼저 LMS 주소와 API 토큰을 등록해 주세요.")
        }
        let lxStale = cachedLXToken.map(JWT.isExpired) ?? true
        if lxStale, Date().timeIntervalSince(lxCheckedAt ?? .distantPast) > 60 {
            cachedLXToken = SecretStore.get("lxToken")
            lxCheckedAt = Date()
        }
        if let c = cachedClient, c.baseURL == url, c.canvasToken == token, c.lxToken == cachedLXToken { return c }
        let client = LMSClient(baseURL: url, canvasToken: token, lxToken: cachedLXToken)
        cachedClient = client
        ClientStore.current = client
        return client
    }

    // MARK: - JSON 출력

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]
        e.keyEncodingStrategy = .convertToSnakeCase
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        f.formatOptions = [.withInternetDateTime]
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(f.string(from: date))
        }
        return e
    }()

    private static func json<T: Encodable>(_ value: T) throws -> String {
        String(data: try encoder.encode(value), encoding: .utf8) ?? "{}"
    }

    /// HTML 본문을 읽기 좋은 텍스트로
    static func text(_ html: String?) -> String? {
        guard var s = html, !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</(p|div|h[1-6]|tr|li|blockquote)>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<li[^>]*>", with: "• ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<img[^>]*>", with: "[이미지]", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (k, v) in ["&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&amp;": "&"] {
            s = s.replacingOccurrences(of: k, with: v)
        }
        if let regex = try? NSRegularExpression(pattern: "&#(\\d+);") {
            let ns = s as NSString
            for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
                if let code = Int(ns.substring(with: m.range(at: 1))), let scalar = UnicodeScalar(code),
                   let r = Range(m.range, in: s) {
                    s.replaceSubrange(r, with: String(Character(scalar)))
                }
            }
        }
        s = s.replacingOccurrences(of: "[ \\t]+\n", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        let out = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return out.isEmpty ? nil : out
    }

    private static func remaining(_ d: Date?) -> String? { d.map { Fmt.dday($0) } }

    // MARK: - 공통 데이터

    private static func courses(_ c: LMSClient, includePast: Bool = false) async throws -> [Course] {
        var q: [URLQueryItem] = [.init(name: "include[]", value: "term"), .init(name: "include[]", value: "teachers"),
                                 .init(name: "include[]", value: "total_scores")]
        if includePast {
            q += [.init(name: "state[]", value: "available"), .init(name: "state[]", value: "completed")]
        } else {
            q.append(.init(name: "enrollment_state", value: "active"))
        }
        let list: [Course] = try await c.getAll("/api/v1/courses", q)
        return list.filter { $0.name != nil && $0.accessRestrictedByDate != true }
    }

    private static func courseNames(_ c: LMSClient) async -> [Int: String] {
        let list = (try? await courses(c, includePast: true)) ?? []
        return Dictionary(list.map { ($0.id, $0.cleanName) }, uniquingKeysWith: { a, _ in a })
    }

    private struct LXData {
        let termName: String?
        let courseNames: [Int: String]
        let todos: [LXTodoGroup]
    }

    /// 학기를 고르지 않으면 이번 MCP 세션에서 select 한 학기, 그것도 없으면 LMS 기본 학기
    private static var selectedTermId: Int?

    private static func lxTerms(_ c: LMSClient) async throws -> [LXTerm] {
        guard let token = c.lxToken, let studentId = JWT.userLogin(token) else { throw LMSError.noLXToken }
        if JWT.isExpired(token) { throw LMSError.lxExpired }
        let terms: LXTermsResponse = try await c.lxGet("/users/\(studentId)/terms",
                                                       [.init(name: "include_invited_course_contained", value: "true")])
        return terms.enrollmentTerms
    }

    private static func learningX(_ c: LMSClient, termId: Int? = nil) async throws -> LXData {
        let terms = try await lxTerms(c)
        let wanted = termId ?? selectedTermId
        guard let term = terms.first(where: { $0.id == wanted }) ?? terms.first(where: { $0.isDefault == true }) ?? terms.first else {
            return LXData(termName: nil, courseNames: [:], todos: [])
        }
        let q = [URLQueryItem(name: "term_ids[]", value: String(term.id))]
        async let cs: [LXCourse] = c.lxGet("/learn_activities/courses", q)
        async let td: LXTodosResponse = c.lxGet("/learn_activities/to_dos", q)
        let (lxCourses, todos) = try await (cs, td)
        let names = Dictionary(lxCourses.map { ($0.id, Course.clean($0.name ?? "과목 \($0.id)")) }, uniquingKeysWith: { a, _ in a })
        return LXData(termName: term.name, courseNames: names, todos: todos.toDos)
    }

    private static func attendance(_ c: LMSClient, courseIds: Set<Int>) async -> [Int: [AttendanceItem]] {
        await withTaskGroup(of: (Int, [AttendanceItem]).self) { group in
            for cid in courseIds {
                group.addTask {
                    guard let modules: [JSONValue] = try? await c.lxGet(
                        "/courses/\(cid)/modules", [.init(name: "include_detail", value: "true")]) else { return (cid, []) }
                    var items: [AttendanceItem] = []
                    for m in modules {
                        guard case .array(let list)? = m["module_items"] else { continue }
                        items += list.compactMap { AttendanceItem.parse(courseId: cid, moduleTitle: m["title"]?.string, item: $0) }
                    }
                    return (cid, items)
                }
            }
            var out: [Int: [AttendanceItem]] = [:]
            for await (cid, items) in group where !items.isEmpty { out[cid] = items }
            return out
        }
    }

    private static func lectureURL(_ c: LMSClient, courseId: String, moduleItemId: String?) -> String {
        if let mid = moduleItemId {
            return c.webURL("/courses/\(courseId)/modules/items/\(mid)").absoluteString
        }
        return c.webURL("/courses/\(courseId)/modules").absoluteString
    }

    // MARK: - 도구 구현

    private static func getProfile(_ c: LMSClient) async throws -> String {
        struct Out: Encodable {
            let name: String?; let loginId: String?; let email: String?; let lms: String
            let learningxConnected: Bool; let learningxStudentId: String?; let learningxSessionExpires: Date?
        }
        let p: UserProfile = try await c.get("/api/v1/users/self/profile", cache: false)
        let tok = c.lxToken
        return try json(Out(name: p.name, loginId: p.loginId, email: p.primaryEmail, lms: c.baseURL.absoluteString,
                            learningxConnected: tok != nil && !(tok.map(JWT.isExpired) ?? true),
                            learningxStudentId: tok.flatMap(JWT.userLogin), learningxSessionExpires: tok.flatMap(JWT.expiry)))
    }

    private struct CourseOut: Encodable {
        let id: Int; let name: String; let code: String?; let term: String?; let teachers: String
        let currentScore: Double?; let currentGrade: String?; let finalScore: Double?
        init(_ c: Course) {
            id = c.id; name = c.cleanName; code = c.courseCode; term = c.term?.name; teachers = c.teacherNames
            currentScore = c.studentEnrollment?.computedCurrentScore
            currentGrade = c.studentEnrollment?.computedCurrentGrade
            finalScore = c.studentEnrollment?.computedFinalScore
        }
    }

    private static func listCourses(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let list = try await courses(c, includePast: a.bool("include_past") ?? false)
        return try json(["count": list.count]) + "\n" + json(list.map(CourseOut.init))
    }

    private struct DeadlineOut: Encodable {
        let title: String; let kind: String; let course: String; let courseId: Int
        let dueAt: Date; let remaining: String; let url: String?; let source: String
    }

    private static func upcomingDeadlines(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let days = Double(a.int("days") ?? 14)
        let (items, notes) = try await deadlineItems(c, days: days, termId: a.int("term_id"))
        struct Out: Encodable { let now: Date; let days: Int; let count: Int; let notes: [String]?; let deadlines: [DeadlineOut] }
        return try json(Out(now: Date(), days: Int(days), count: items.count, notes: notes.isEmpty ? nil : notes, deadlines: items))
    }

    private static func deadlineItems(_ c: LMSClient, days: Double, termId: Int?) async throws -> ([DeadlineOut], [String]) {
        let now = Date(), limit = now.addingTimeInterval(days * 86_400)
        let list = try await courses(c)
        var items: [DeadlineOut] = []
        var notes: [String] = []

        // LearningX 할 일
        if let lx = try? await learningX(c, termId: termId) {
            let att = await attendance(c, courseIds: Set(lx.todos.filter { !$0.todoList.isEmpty }.compactMap { $0.courseId.int }))
            for g in lx.todos {
                let cid = g.courseId.int ?? 0
                let name = lx.courseNames[cid] ?? list.first { $0.id == cid }?.cleanName ?? "과목 \(cid)"
                for t in g.todoList {
                    guard let due = t.due, due > now, due <= limit else { continue }
                    var url = t.htmlUrl
                    if t.kind == .video, let tid = t.targetId {
                        url = lectureURL(c, courseId: g.courseId.value, moduleItemId: att[cid]?.first { $0.itemId == tid }?.moduleItemId)
                    }
                    items.append(DeadlineOut(title: t.displayTitle, kind: t.kind.label, course: name, courseId: cid,
                                             dueAt: due, remaining: Fmt.dday(due), url: url, source: "learningx"))
                }
            }
        } else if c.lxToken != nil {
            notes.append("LearningX 세션이 만료되어 동영상 할 일은 빠졌습니다. 앱에서 다시 로그인하면 포함됩니다.")
        } else {
            notes.append("LearningX 가 연결되지 않아 동영상 할 일은 빠졌습니다.")
        }

        // Canvas 미제출 과제
        let seen = Set(items.map { "\($0.courseId)|\($0.title)" })
        await withTaskGroup(of: [DeadlineOut].self) { group in
            for course in list {
                group.addTask {
                    let asg: [Assignment] = (try? await c.getAll("/api/v1/courses/\(course.id)/assignments",
                                                                 [.init(name: "include[]", value: "submission"),
                                                                  .init(name: "bucket", value: "upcoming")])) ?? []
                    return asg.compactMap { x in
                        guard x.status(now: now) == .upcoming, let due = x.dueAt, due <= limit else { return nil }
                        return DeadlineOut(title: x.title, kind: x.isQuizAssignment == true ? "퀴즈" : "과제", course: course.cleanName,
                                           courseId: course.id, dueAt: due, remaining: Fmt.dday(due), url: x.htmlUrl, source: "canvas")
                    }
                }
            }
            for await part in group {
                items += part.filter { !seen.contains("\($0.courseId)|\($0.title)") }
            }
        }
        items.sort { $0.dueAt < $1.dueAt }
        return (items, notes)
    }

    private static func learningXTodos(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let lx = try await learningX(c, termId: a.int("term_id"))
        let active = lx.todos.filter { !$0.todoList.isEmpty }
        let att = await attendance(c, courseIds: Set(active.compactMap { $0.courseId.int }))
        struct Item: Encodable { let type: String; let title: String; let dueAt: Date?; let remaining: String?; let url: String?; let itemId: String? }
        struct Group: Encodable { let course: String; let courseId: String; let items: [Item] }
        struct Out: Encodable { let term: String?; let counts: [String: Int]; let groups: [Group] }
        var counts: [String: Int] = ["동영상": 0, "과제": 0, "퀴즈": 0]
        let groups = active.map { g -> Group in
            let cid = g.courseId.int ?? 0
            let items = g.todoList.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }.map { t -> Item in
                counts[t.kind.summaryLabel, default: 0] += 1
                var url = t.htmlUrl
                if t.kind == .video, let tid = t.targetId {
                    url = lectureURL(c, courseId: g.courseId.value, moduleItemId: att[cid]?.first { $0.itemId == tid }?.moduleItemId)
                }
                return Item(type: t.kind.label, title: t.displayTitle, dueAt: t.due, remaining: remaining(t.due), url: url, itemId: t.targetId)
            }
            return Group(course: lx.courseNames[cid] ?? "과목 \(g.courseId.value)", courseId: g.courseId.value, items: items)
        }
        return try json(Out(term: lx.termName, counts: counts, groups: groups))
    }

    private struct AssignmentOut: Encodable {
        let id: Int; let name: String; let dueAt: Date?; let remaining: String?; let pointsPossible: Double?
        let status: String; let score: Double?; let submittedAt: Date?; let late: Bool?; let url: String?
        init(_ a: Assignment) {
            id = a.id; name = a.title; dueAt = a.dueAt; pointsPossible = a.pointsPossible
            let s = a.status(); status = s.label
            remaining = s == .upcoming ? a.dueAt.map { Fmt.dday($0) } : nil
            score = a.submission?.score; submittedAt = a.submission?.submittedAt
            late = a.submission?.late == true ? true : nil; url = a.htmlUrl
        }
    }

    private static func listAssignments(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let list: [Assignment] = try await c.getAll("/api/v1/courses/\(cid)/assignments",
                                                    [.init(name: "include[]", value: "submission"), .init(name: "order_by", value: "due_at")])
        let filter = a.string("status") ?? "all"
        let filtered = list.filter { x in
            switch filter {
            case "upcoming": return x.status() == .upcoming
            case "missing": return x.status() == .missing
            case "submitted": return [.submitted, .graded].contains(x.status())
            case "graded": return x.status() == .graded
            default: return true
            }
        }
        return try json(["count": filtered.count]) + "\n" + json(filtered.map(AssignmentOut.init))
    }

    private static func getAssignment(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), aid = try a.requireInt("assignment_id")
        let x: Assignment = try await c.get("/api/v1/courses/\(cid)/assignments/\(aid)", [.init(name: "include[]", value: "submission")], cache: false)
        struct Out: Encodable {
            let assignment: AssignmentOut; let unlockAt: Date?; let lockAt: Date?; let submissionTypes: [String]?
            let grade: String?; let attempt: Int?; let description: String?
        }
        return try json(Out(assignment: AssignmentOut(x), unlockAt: x.unlockAt, lockAt: x.lockAt, submissionTypes: x.submissionTypes,
                            grade: x.submission?.grade, attempt: x.submission?.attempt, description: text(x.description)))
    }

    private struct AttachmentOut: Encodable {
        let fileId: Int; let name: String; let size: String
        init(_ a: Attachment) { fileId = a.id; name = a.name; size = Fmt.bytes(a.size) }
    }

    private struct AnnouncementOut: Encodable {
        let id: Int; let courseId: Int?; let course: String?; let title: String; let author: String
        let postedAt: Date?; let unread: Bool; let attachments: [AttachmentOut]?; let body: String?; let url: String?
    }

    private static func listAnnouncements(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let days = Double(a.int("days") ?? 30), limit = a.int("limit") ?? 20, includeBody = a.bool("include_body") ?? false
        let names = await courseNames(c)
        let ids: [Int]
        if let cid = a.int("course_id") { ids = [cid] } else { ids = try await courses(c).map(\.id) }
        let start = Fmt.isoString(Date().addingTimeInterval(-days * 86_400)), end = Fmt.isoString(Date().addingTimeInterval(86_400))
        var all: [DiscussionTopic] = []
        for chunk in stride(from: 0, to: ids.count, by: 10).map({ Array(ids[$0..<min($0 + 10, ids.count)]) }) {
            var q = chunk.map { URLQueryItem(name: "context_codes[]", value: "course_\($0)") }
            q += [.init(name: "start_date", value: start), .init(name: "end_date", value: end)]
            all += (try await c.getAll("/api/v1/announcements", q, maxPages: 5) as [DiscussionTopic])
        }
        all.sort { ($0.postedAt ?? .distantPast) > ($1.postedAt ?? .distantPast) }
        let out = all.prefix(limit).map { t in
            AnnouncementOut(id: t.id, courseId: t.courseId, course: t.courseId.flatMap { names[$0] }, title: t.title ?? "", author: t.authorName,
                            postedAt: t.postedAt, unread: t.isUnread,
                            attachments: t.attachments.flatMap { $0.isEmpty ? nil : $0.map(AttachmentOut.init) },
                            body: includeBody ? text(t.message) : nil, url: t.htmlUrl)
        }
        return try json(["count": out.count]) + "\n" + json(Array(out))
    }

    private static func getAnnouncement(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), tid = try a.requireInt("announcement_id")
        let t: DiscussionTopic = try await c.get("/api/v1/courses/\(cid)/discussion_topics/\(tid)", cache: false)
        let names = await courseNames(c)
        return try json(AnnouncementOut(id: t.id, courseId: cid, course: names[cid], title: t.title ?? "", author: t.authorName,
                                        postedAt: t.postedAt, unread: t.isUnread,
                                        attachments: (t.attachments ?? []).map(AttachmentOut.init), body: text(t.message), url: t.htmlUrl))
    }

    private static func listModules(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        var modules: [CourseModule] = try await c.getAll("/api/v1/courses/\(cid)/modules",
                                                         [.init(name: "include[]", value: "items"), .init(name: "include[]", value: "content_details")])
        for i in modules.indices where modules[i].items == nil {
            modules[i].items = try? await c.getAll("/api/v1/courses/\(cid)/modules/\(modules[i].id)/items",
                                                   [.init(name: "include[]", value: "content_details")])
        }
        struct Item: Encodable { let type: String?; let title: String?; let dueAt: Date?; let completed: Bool?; let contentId: Int?; let pageUrl: String?; let url: String? }
        struct Module: Encodable { let id: Int; let name: String?; let state: String?; let items: [Item] }
        let out = modules.map { m in
            Module(id: m.id, name: m.name, state: m.state, items: (m.items ?? []).map {
                Item(type: $0.type, title: $0.title, dueAt: $0.contentDetails?.dueAt, completed: $0.completionRequirement?.completed,
                     contentId: $0.contentId, pageUrl: $0.pageUrl, url: $0.externalUrl ?? $0.htmlUrl)
            })
        }
        return try json(out)
    }

    private static func getPage(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let path = a.string("page_url").map { "/api/v1/courses/\(cid)/pages/\($0)" } ?? "/api/v1/courses/\(cid)/front_page"
        let p: WikiPage = try await c.get(path, cache: false)
        struct Out: Encodable { let title: String?; let updatedAt: Date?; let url: String?; let body: String? }
        return try json(Out(title: p.title, updatedAt: p.updatedAt, url: p.htmlUrl, body: text(p.body)))
    }

    private static func getSyllabus(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let course: Course = try await c.get("/api/v1/courses/\(cid)", [.init(name: "include[]", value: "syllabus_body")], cache: false)
        struct Out: Encodable { let course: String; let syllabus: String }
        return try json(Out(course: course.cleanName, syllabus: text(course.syllabusBody) ?? "(강의계획서가 비어 있습니다)"))
    }

    private static func listFiles(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        var query: [URLQueryItem] = [.init(name: "sort", value: "updated_at"), .init(name: "order", value: "desc")]
        if let s = a.string("query") { query.append(.init(name: "search_term", value: s)) }
        let q = query
        async let files: [CanvasFile] = c.getAll("/api/v1/courses/\(cid)/files", q)
        async let folders: [Folder] = (try? c.getAll("/api/v1/courses/\(cid)/folders")) ?? []
        let (fs, ds) = try await (files, folders)
        let folderNames = Dictionary(ds.map { ($0.id, ($0.fullName ?? $0.name ?? "").replacingOccurrences(of: "course files", with: "파일")) },
                                     uniquingKeysWith: { a, _ in a })
        struct Out: Encodable { let fileId: Int; let name: String; let folder: String?; let size: String; let updatedAt: Date?; let locked: Bool? }
        let out = fs.map { Out(fileId: $0.id, name: $0.name, folder: $0.folderId.flatMap { folderNames[$0] }, size: Fmt.bytes($0.size),
                               updatedAt: $0.updatedAt, locked: $0.lockedForUser == true ? true : nil) }
        return try json(["count": out.count]) + "\n" + json(out)
    }

    private static func downloadFile(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let fid = try a.requireInt("file_id")
        let file: CanvasFile = try await c.get("/api/v1/files/\(fid)", cache: false)
        var courseName = "파일"
        if let cid = a.int("course_id") { courseName = (await courseNames(c))[cid] ?? courseName }
        let dest = FileLocations.destination(course: courseName, folderPath: nil, fileName: file.name)
        try await c.download(file, to: dest)
        struct Out: Encodable { let saved: Bool; let path: String; let name: String; let size: String }
        return try json(Out(saved: true, path: dest.path, name: file.name, size: Fmt.bytes(file.size)))
    }

    private static func getGrades(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        guard let cid = a.int("course_id") else {
            return try json(try await courses(c).map(CourseOut.init))
        }
        let groups: [AssignmentGroup] = try await c.getAll("/api/v1/courses/\(cid)/assignment_groups",
                                                           [.init(name: "include[]", value: "assignments"), .init(name: "include[]", value: "submission")])
        let all = try await courses(c, includePast: true)
        let course = all.first { $0.id == cid }
        let weighted = course?.applyAssignmentGroupWeights == true
        let calc = GradeCalculator.compute(groups, weighted: weighted, overrides: [:])
        struct Item: Encodable { let name: String; let score: Double?; let pointsPossible: Double?; let status: String }
        struct Group: Encodable { let name: String?; let weight: Double?; let percent: Double?; let assignments: [Item] }
        struct Out: Encodable {
            let course: String?; let lmsCurrentScore: Double?; let lmsCurrentGrade: String?; let calculatedScore: Double?
            let weightedGroups: Bool; let groups: [Group]
        }
        let gs = groups.sorted { ($0.position ?? 0) < ($1.position ?? 0) }.map { g in
            Group(name: g.name, weight: weighted ? g.groupWeight : nil, percent: calc.groups[g.id] ?? nil,
                  assignments: (g.assignments ?? []).map {
                      Item(name: $0.title, score: $0.submission?.workflowState == "graded" ? $0.submission?.score : nil,
                           pointsPossible: $0.pointsPossible, status: $0.status().label)
                  })
        }
        return try json(Out(course: course?.cleanName, lmsCurrentScore: course?.studentEnrollment?.computedCurrentScore,
                            lmsCurrentGrade: course?.studentEnrollment?.computedCurrentGrade, calculatedScore: calc.total,
                            weightedGroups: weighted, groups: gs))
    }

    private struct LectureOut: Encodable {
        let itemId: String; let title: String; let week: Int?; let lesson: Int?; let status: String
        let completed: Bool; let dueAt: Date?; let lateUntil: Date?; let remaining: String?; let duration: String?; let url: String
    }

    private static func lecture(_ c: LMSClient, _ i: AttendanceItem) -> LectureOut {
        let s = i.status()
        return LectureOut(itemId: i.itemId, title: i.title, week: i.week, lesson: i.lesson, status: s.label, completed: i.completed,
                          dueAt: i.dueAt, lateUntil: i.lateAt, remaining: s == .pending ? remaining(i.finalDeadline) : nil,
                          duration: i.duration.map { Fmt.duration(seconds: $0) },
                          url: lectureURL(c, courseId: String(i.courseId), moduleItemId: i.moduleItemId))
    }

    private static func getAttendance(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let lx = try await learningX(c, termId: a.int("term_id"))
        var ids = Set(lx.courseNames.keys)
        if let cid = a.int("course_id") { ids = [cid] }
        let att = await attendance(c, courseIds: ids)

        if let cid = a.int("course_id") {
            let items = (att[cid] ?? []).sorted { ($0.week ?? 99, $0.lesson ?? 99) < ($1.week ?? 99, $1.lesson ?? 99) }
            let s = AttendanceSummary(items)
            struct Out: Encodable {
                let course: String; let attendanceRate: Double?; let attended: Int; let late: Int; let absent: Int
                let pending: Int; let lectures: [LectureOut]
            }
            return try json(Out(course: lx.courseNames[cid] ?? "과목 \(cid)", attendanceRate: s.rate, attended: s.attended + s.excused,
                                late: s.late, absent: s.absent, pending: s.pending, lectures: items.map { lecture(c, $0) }))
        }

        struct CourseRow: Encodable {
            let courseId: Int; let course: String; let attendanceRate: Double?; let attended: Int; let late: Int; let absent: Int; let pending: Int
        }
        struct Out: Encodable {
            let term: String?; let overallRate: Double?; let attended: Int; let late: Int; let absent: Int
            let lecturesToWatch: [LectureOut]; let courses: [CourseRow]
        }
        let all = att.values.flatMap { $0 }
        let total = AttendanceSummary(all)
        let rows = att.keys.sorted().map { cid -> CourseRow in
            let s = AttendanceSummary(att[cid] ?? [])
            return CourseRow(courseId: cid, course: lx.courseNames[cid] ?? "과목 \(cid)", attendanceRate: s.rate,
                             attended: s.attended + s.excused, late: s.late, absent: s.absent, pending: s.pending)
        }
        let toWatch = all.filter(\.needsWatching).sorted { ($0.finalDeadline ?? .distantFuture) < ($1.finalDeadline ?? .distantFuture) }
        return try json(Out(term: lx.termName, overallRate: total.rate, attended: total.attended + total.excused, late: total.late,
                            absent: total.absent, lecturesToWatch: toWatch.map { lecture(c, $0) }, courses: rows))
    }

    private static func videoProgress(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), iid = try a.requireString("item_id")
        let data: JSONValue = try await c.lxGet("/courses/\(cid)/attendance_items/\(iid)", cache: false)
        guard data["item_content_type"]?.string == "commons" else { throw MCPToolError("동영상 콘텐츠가 아닙니다.") }
        let duration = data["item_content_data"]?["duration"]?.double ?? 0
        let progress = data["attendance_data"]?["progress"]?.double ?? 0
        let completed = data["attendance_data"]?["completed"]?.bool ?? false
        struct Out: Encodable { let percent: Int; let watched: String; let total: String; let completed: Bool }
        return try json(Out(percent: duration > 0 ? min(100, Int(progress / duration * 100)) : 0,
                            watched: Fmt.duration(seconds: progress), total: Fmt.duration(seconds: duration), completed: completed))
    }

    private static func calendar(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let now = Date()
        let start = now.addingTimeInterval(-Double(a.int("past_days") ?? 0) * 86_400)
        let end = now.addingTimeInterval(Double(a.int("days") ?? 14) * 86_400)
        let list = try await courses(c)
        let names = Dictionary(list.map { ($0.id, $0.cleanName) }, uniquingKeysWith: { a, _ in a })
        let profile: UserProfile? = try? await c.get("/api/v1/users/self/profile")
        var codes = list.map { "course_\($0.id)" }
        if let pid = profile?.id { codes.append("user_\(pid)") }
        var events: [CalendarEventItem] = []
        for chunk in stride(from: 0, to: codes.count, by: 10).map({ Array(codes[$0..<min($0 + 10, codes.count)]) }) {
            for type in ["event", "assignment"] {
                var q = chunk.map { URLQueryItem(name: "context_codes[]", value: $0) }
                q += [.init(name: "type", value: type), .init(name: "start_date", value: Fmt.isoString(start)),
                      .init(name: "end_date", value: Fmt.isoString(end))]
                events += (try await c.getAll("/api/v1/calendar_events", q, maxPages: 10) as [CalendarEventItem])
            }
        }
        struct Out: Encodable { let title: String?; let type: String; let course: String?; let startAt: Date?; let endAt: Date?; let allDay: Bool?; let location: String?; let url: String? }
        let out = events.compactMap { e -> Out? in
            guard let date = e.startAt ?? e.assignment?.dueAt else { return nil }
            return Out(title: e.title, type: e.type == "assignment" ? "과제 마감" : "일정", course: e.courseId.flatMap { names[$0] },
                       startAt: date, endAt: e.endAt, allDay: e.allDay, location: e.locationName, url: e.htmlUrl)
        }.sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
        return try json(["count": out.count]) + "\n" + json(out)
    }

    private static func listConversations(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        var q: [URLQueryItem] = []
        if let scope = a.string("scope"), scope != "inbox" { q.append(.init(name: "scope", value: scope)) }
        let list: [Conversation] = try await c.getAll("/api/v1/conversations", q, maxPages: 2)
        struct Out: Encodable { let id: Int; let subject: String?; let participants: String; let lastMessage: String?; let lastMessageAt: Date?; let unread: Bool; let context: String? }
        let out = list.prefix(a.int("limit") ?? 20).map {
            Out(id: $0.id, subject: $0.subject, participants: ($0.participants ?? []).compactMap(\.name).joined(separator: ", "),
                lastMessage: $0.lastMessage, lastMessageAt: $0.lastMessageAt, unread: $0.isUnread, context: $0.contextName)
        }
        return try json(Array(out))
    }

    private static func getConversation(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let id = try a.requireInt("conversation_id")
        let conv: Conversation = try await c.get("/api/v1/conversations/\(id)", cache: false)
        let names = Dictionary((conv.participants ?? []).map { ($0.id, $0.name ?? "") }, uniquingKeysWith: { a, _ in a })
        struct Msg: Encodable { let from: String; let at: Date?; let body: String?; let attachments: [AttachmentOut]? }
        struct Out: Encodable { let subject: String?; let context: String?; let participants: String; let messages: [Msg] }
        let msgs = (conv.messages ?? []).sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }.map {
            Msg(from: names[$0.authorId ?? -1] ?? "?", at: $0.createdAt, body: $0.body,
                attachments: $0.attachments.flatMap { $0.isEmpty ? nil : $0.map(AttachmentOut.init) })
        }
        return try json(Out(subject: conv.subject, context: conv.contextName,
                            participants: (conv.participants ?? []).compactMap(\.name).joined(separator: ", "), messages: msgs))
    }

    private static func reply(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let id = try a.requireInt("conversation_id")
        let body = try a.requireString("body")
        let _: Conversation = try await c.post("/api/v1/conversations/\(id)/add_message", form: [("body", body)])
        return try json(["sent": "true", "conversation_id": String(id)])
    }

    // MARK: - 강의 영상

    private static func videoItems(_ c: LMSClient, courseId: Int?, termId: Int? = nil) async throws -> (LXData, [Int: [AttendanceItem]]) {
        let lx = try await learningX(c, termId: termId)
        let ids: Set<Int> = courseId.map { [$0] } ?? Set(lx.courseNames.keys)
        let att = await attendance(c, courseIds: ids)
        return (lx, att.mapValues { items in
            items.filter { $0.isVideo && $0.status() != .upcoming }
                .sorted { ($0.week ?? 99, $0.lesson ?? 99) < ($1.week ?? 99, $1.lesson ?? 99) }
        })
    }

    private static func listLectureVideos(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let (lx, videos) = try await videoItems(c, courseId: a.int("course_id"), termId: a.int("term_id"))
        let query = a.string("query")
        struct Video: Encodable {
            let itemId: String; let title: String; let week: Int?; let lesson: Int?; let duration: String?; let size: String?
            let attendance: String; let savedFiles: [String]?; let downloading: String?
        }
        struct CourseVideos: Encodable { let courseId: Int; let course: String; let folder: String; let videos: [Video] }
        var out: [CourseVideos] = []
        for cid in videos.keys.sorted() {
            let name = lx.courseNames[cid] ?? "과목 \(cid)"
            let list = (videos[cid] ?? []).filter { item in query.map { item.title.localizedCaseInsensitiveContains($0) } ?? true }
            guard !list.isEmpty else { continue }
            let rows = await MainActor.run { () -> [Video] in
                let dl = VideoDownloads.shared
                return list.map { item in
                    let saved = dl.existingFiles(for: item, courseName: name).map(\.path)
                    var downloading: String?
                    if case .downloading(_, _, let r, let t)? = dl.job(for: item)?.state, t > 0 { downloading = "\(Int(Double(r) / Double(t) * 100))%" }
                    if case .resolving? = dl.job(for: item)?.state { downloading = "준비 중" }
                    return Video(itemId: item.itemId, title: item.title, week: item.week, lesson: item.lesson,
                                 duration: item.duration.map { Fmt.duration(seconds: $0) }, size: item.fileSize.map { Fmt.bytes(Int($0)) },
                                 attendance: item.status().label, savedFiles: saved.isEmpty ? nil : saved, downloading: downloading)
                }
            }
            out.append(CourseVideos(courseId: cid, course: name, folder: VideoDownloads.folder(courseName: name).path, videos: rows))
        }
        return try json(["courses": out.count]) + "\n" + json(out)
    }

    private static func downloadLectureVideo(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let (lx, videos) = try await videoItems(c, courseId: cid)
        let name = lx.courseNames[cid] ?? "과목 \(cid)"
        let all = videos[cid] ?? []
        guard !all.isEmpty else { throw MCPToolError("이 과목에는 받을 수 있는 강의 영상이 없습니다.") }
        let wanted: [AttendanceItem]
        if a.bool("all") == true {
            wanted = all
        } else {
            let ids = (a.raw["item_ids"] as? [Any])?.compactMap { "\($0)" } ?? a.string("item_id").map { [$0] } ?? []
            guard !ids.isEmpty else { throw MCPToolError("item_ids 를 주거나 all=true 로 호출하세요.") }
            wanted = all.filter { ids.contains($0.itemId) }
            let missing = Set(ids).subtracting(wanted.map(\.itemId))
            if !missing.isEmpty { throw MCPToolError("찾을 수 없는 item_id: \(missing.sorted().joined(separator: ", ")) — list_lecture_videos 로 확인하세요.") }
        }
        struct Row: Encodable { let itemId: String; let title: String; let size: String?; let state: String; let path: String? }
        let rows = await MainActor.run { () -> [Row] in
            let dl = VideoDownloads.shared
            var rows: [Row] = []
            var queue: [AttendanceItem] = []
            for item in wanted {
                let saved = dl.existingFiles(for: item, courseName: name)
                let size = item.fileSize.map { Fmt.bytes(Int($0)) }
                if let f = saved.first {
                    rows.append(Row(itemId: item.itemId, title: item.title, size: size, state: "이미 저장됨", path: f.path))
                } else {
                    queue.append(item)
                    rows.append(Row(itemId: item.itemId, title: item.title, size: size, state: "다운로드 대기열에 추가", path: nil))
                }
            }
            dl.enqueue(queue, courseName: name)
            return rows
        }
        struct Out: Encodable { let course: String; let folder: String; let note: String; let items: [Row] }
        return try json(Out(course: name, folder: VideoDownloads.folder(courseName: name).path,
                            note: "다운로드는 백그라운드에서 하나씩 진행됩니다. get_video_downloads 로 진행 상황을 확인하세요. Claude 앱을 종료하면 진행 중인 다운로드가 멈춥니다.",
                            items: rows))
    }

    private static func videoDownloads() async throws -> String {
        struct Row: Encodable { let title: String; let course: String; let state: String; let progress: String?; let files: [String]? }
        let rows = await MainActor.run { () -> [Row] in
            VideoDownloads.shared.orderedJobs.map { job in
                switch job.state {
                case .resolving:
                    return Row(title: job.title, course: job.courseName, state: "준비 중", progress: nil, files: nil)
                case .downloading(let part, let parts, let r, let t):
                    let pct = t > 0 ? "\(Int(Double(r) / Double(t) * 100))%" : nil
                    let detail = [pct, "\(Fmt.bytes(Int(r))) / \(Fmt.bytes(Int(t)))", parts > 1 ? "파트 \(part)/\(parts)" : nil].compactMap { $0 }.joined(separator: " · ")
                    return Row(title: job.title, course: job.courseName, state: "다운로드 중", progress: detail, files: nil)
                case .done(let files):
                    return Row(title: job.title, course: job.courseName, state: "완료", progress: nil, files: files.map(\.path))
                case .failed(let msg):
                    return Row(title: job.title, course: job.courseName, state: "실패: \(msg)", progress: nil, files: nil)
                case .cancelled:
                    return Row(title: job.title, course: job.courseName, state: "취소됨", progress: nil, files: nil)
                }
            }
        }
        if rows.isEmpty { return "{\n  \"downloads\" : [],\n  \"note\" : \"이 세션에서 시작한 영상 다운로드가 없습니다. 이미 저장된 영상은 list_lecture_videos 의 saved_files 로 확인하세요.\"\n}" }
        return try json(["downloads": rows])
    }

    private static func openLectureVideo(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), iid = try a.requireString("item_id")
        let (lx, videos) = try await videoItems(c, courseId: cid)
        guard let item = videos[cid]?.first(where: { $0.itemId == iid }) else {
            throw MCPToolError("영상을 찾을 수 없습니다. list_lecture_videos 의 item_id 를 확인하세요.")
        }
        let name = lx.courseNames[cid] ?? "과목 \(cid)"
        let mode = a.string("mode") ?? "app"
        let files = await MainActor.run { VideoDownloads.shared.existingFiles(for: item, courseName: name) }
        let url = lectureURL(c, courseId: String(cid), moduleItemId: item.moduleItemId)
        switch mode {
        case "file":
            guard let f = files.first else { throw MCPToolError("저장된 파일이 없습니다. download_lecture_video 로 먼저 받으세요.") }
            await MainActor.run { _ = NSWorkspace.shared.open(f) }
            return try json(["opened": f.path, "mode": "file", "note": "저장된 파일 재생은 출석에 반영되지 않습니다."])
        case "lms":
            if let u = URL(string: url) { await MainActor.run { _ = NSWorkspace.shared.open(u) } }
            return try json(["opened": url, "mode": "lms", "note": "기본 브라우저에서 LMS 공식 플레이어로 열었습니다. 브라우저에 LMS 로그인이 되어 있어야 하며, 시청하면 진도·출석이 기록됩니다."])
        case "app_speed":
            let target: VideoTarget
            if !files.isEmpty {
                target = VideoTarget(title: item.title, urls: files, referer: nil)
            } else {
                let media = try await VideoService.resolve(item)
                target = VideoTarget(title: item.title, urls: media.urls, referer: media.referer)
            }
            let result = try await AppBridge.send(AppRequest(action: .video, video: target))
            return try json(["result": result, "mode": "app_speed",
                             "note": "앱의 배속 플레이어 창으로 열었습니다 (0.75~2배속). 출석에는 반영되지 않습니다."])
        default:
            guard let u = URL(string: url) else { throw MCPToolError("강의 주소를 만들지 못했습니다.") }
            let result = try await AppBridge.send(AppRequest(action: .lecture,
                                                             lecture: LectureTarget(title: item.title, url: u, courseId: cid, itemId: item.itemId)))
            return try json(["result": result, "mode": "app",
                             "note": "LMS View 앱 안의 공식 플레이어 창으로 열었습니다. 시청하면 진도·출석이 기록됩니다."])
        }
    }

    // MARK: - 학기

    private static func listTerms(_ c: LMSClient) async throws -> String {
        let terms = try await lxTerms(c)
        let current = (terms.first { $0.id == selectedTermId } ?? terms.first { $0.isDefault == true } ?? terms.first)?.id
        struct T: Encodable { let termId: Int; let name: String?; let isDefault: Bool; let selected: Bool }
        return try json(terms.map { T(termId: $0.id, name: $0.name, isDefault: $0.isDefault == true, selected: $0.id == current) })
    }

    private static func selectTerm(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let id = try a.requireInt("term_id")
        let terms = try await lxTerms(c)
        guard let t = terms.first(where: { $0.id == id }) else { throw MCPToolError("없는 학기 ID 입니다. list_learningx_terms 로 확인하세요.") }
        selectedTermId = id
        return try json(["selected": t.name ?? String(id), "note": "이 대화에서 LearningX 할 일·출석·영상 도구가 이 학기를 씁니다."])
    }

    // MARK: - 퀴즈

    private struct QuizOut: Encodable {
        let quizId: Int; let title: String?; let dueAt: Date?; let remaining: String?; let unlockAt: Date?; let lockAt: Date?
        let questionCount: Int?; let timeLimitMinutes: Int?; let allowedAttempts: String?; let points: Double?; let locked: Bool?; let url: String?
        init(_ q: Quiz) {
            quizId = q.id; title = q.title; dueAt = q.dueAt; unlockAt = q.unlockAt; lockAt = q.lockAt
            remaining = (q.dueAt ?? .distantPast) > Date() ? q.dueAt.map { Fmt.dday($0) } : nil
            questionCount = q.questionCount; timeLimitMinutes = q.timeLimit; points = q.pointsPossible
            allowedAttempts = q.allowedAttempts.map { $0 < 0 ? "무제한" : "\($0)회" }
            locked = q.lockedForUser == true ? true : nil; url = q.htmlUrl
        }
    }

    private static func listQuizzes(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let list: [Quiz] = try await c.getAll("/api/v1/courses/\(cid)/quizzes")
        let out = list.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }.map(QuizOut.init)
        return try json(["count": out.count]) + "\n" + json(out)
    }

    private static func getQuiz(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), qid = try a.requireInt("quiz_id")
        let q: Quiz = try await c.get("/api/v1/courses/\(cid)/quizzes/\(qid)", cache: false)
        struct Attempt: Encodable { let attempt: Int?; let score: Double?; let keptScore: Double?; let finishedAt: String?; let state: String? }
        var attempts: [Attempt]?
        if let sub: JSONValue = try? await c.get("/api/v1/courses/\(cid)/quizzes/\(qid)/submissions", cache: false),
           case .array(let list)? = sub["quiz_submissions"] {
            attempts = list.map {
                Attempt(attempt: $0["attempt"]?.double.map { Int($0) }, score: $0["score"]?.double, keptScore: $0["kept_score"]?.double,
                        finishedAt: $0["finished_at"]?.string, state: $0["workflow_state"]?.string)
            }
        }
        struct Out: Encodable { let quiz: QuizOut; let quizType: String?; let description: String?; let myAttempts: [Attempt]? }
        return try json(Out(quiz: QuizOut(q), quizType: q.quizType, description: text(q.description), myAttempts: attempts))
    }

    // MARK: - 토론

    private static func listDiscussions(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let list: [DiscussionTopic] = try await c.getAll("/api/v1/courses/\(cid)/discussion_topics")
        struct Out: Encodable { let topicId: Int; let title: String?; let author: String; let postedAt: Date?; let lastReplyAt: Date?; let replies: Int?; let unread: Int?; let url: String? }
        let out = list.map { Out(topicId: $0.id, title: $0.title, author: $0.authorName, postedAt: $0.postedAt, lastReplyAt: $0.lastReplyAt,
                                 replies: $0.discussionSubentryCount, unread: ($0.unreadCount ?? 0) > 0 ? $0.unreadCount : nil, url: $0.htmlUrl) }
        return try json(["count": out.count]) + "\n" + json(out)
    }

    private static func getDiscussion(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), tid = try a.requireInt("topic_id")
        async let topicReq: DiscussionTopic = c.get("/api/v1/courses/\(cid)/discussion_topics/\(tid)", cache: false)
        async let entriesReq: [DiscussionEntry] = (try? c.getAll("/api/v1/courses/\(cid)/discussion_topics/\(tid)/entries")) ?? []
        let (t, entries) = try await (topicReq, entriesReq)
        final class Box: Encodable {
            let author: String?; let at: Date?; let message: String?; let replies: [Box]?
            init(_ e: DiscussionEntry) {
                author = e.userName; at = e.createdAt; message = MCPTools.text(e.message)
                let r = (e.recentReplies ?? []).reversed().map(Box.init)
                replies = r.isEmpty ? nil : r
            }
        }
        struct Out: Encodable { let title: String?; let author: String; let postedAt: Date?; let message: String?; let attachments: [AttachmentOut]?; let entries: [Box]; let url: String? }
        return try json(Out(title: t.title, author: t.authorName, postedAt: t.postedAt, message: text(t.message),
                            attachments: t.attachments.flatMap { $0.isEmpty ? nil : $0.map(AttachmentOut.init) },
                            entries: entries.sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }.map(Box.init),
                            url: t.htmlUrl))
    }

    // MARK: - 페이지 목록

    private static func listPages(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let list: [WikiPage] = try await c.getAll("/api/v1/courses/\(cid)/pages",
                                                 [.init(name: "sort", value: "updated_at"), .init(name: "order", value: "desc")])
        struct Out: Encodable { let pageUrl: String; let title: String?; let updatedAt: Date?; let frontPage: Bool? }
        let out = list.map { Out(pageUrl: $0.url, title: $0.title, updatedAt: $0.updatedAt, frontPage: $0.frontPage == true ? true : nil) }
        return try json(["count": out.count]) + "\n" + json(out)
    }

    // MARK: - 예상 점수

    private static func calculateGrade(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        var overrides: [Int: Double] = [:]
        if let dict = a.raw["what_if"] as? [String: Any] {
            for (k, v) in dict {
                guard let id = Int(k) else { continue }
                if let n = v as? NSNumber { overrides[id] = n.doubleValue } else if let s = v as? String, let d = Double(s) { overrides[id] = d }
            }
        }
        let groups: [AssignmentGroup] = try await c.getAll("/api/v1/courses/\(cid)/assignment_groups",
                                                           [.init(name: "include[]", value: "assignments"), .init(name: "include[]", value: "submission")])
        let course = try await courses(c, includePast: true).first { $0.id == cid }
        let weighted = course?.applyAssignmentGroupWeights == true
        let actual = GradeCalculator.compute(groups, weighted: weighted, overrides: [:])
        let simulated = GradeCalculator.compute(groups, weighted: weighted, overrides: overrides)
        struct Ungraded: Encodable { let assignmentId: Int; let name: String; let pointsPossible: Double?; let group: String?; let whatIf: Double? }
        let ungraded = groups.flatMap { g in
            (g.assignments ?? []).filter { x in
                x.omitFromFinalGrade != true && (x.pointsPossible ?? 0) > 0 && !(x.submission?.workflowState == "graded" && x.submission?.score != nil)
            }.map { Ungraded(assignmentId: $0.id, name: $0.title, pointsPossible: $0.pointsPossible, group: g.name, whatIf: overrides[$0.id]) }
        }
        struct G: Encodable { let name: String?; let weight: Double?; let currentPercent: Double?; let whatIfPercent: Double? }
        struct Out: Encodable {
            let course: String?; let weightedGroups: Bool; let lmsCurrentScore: Double?; let calculatedCurrent: Double?
            let whatIfTotal: Double?; let groups: [G]; let ungradedAssignments: [Ungraded]; let note: String
        }
        return try json(Out(course: course?.cleanName, weightedGroups: weighted, lmsCurrentScore: course?.studentEnrollment?.computedCurrentScore,
                            calculatedCurrent: actual.total, whatIfTotal: overrides.isEmpty ? nil : simulated.total,
                            groups: groups.sorted { ($0.position ?? 0) < ($1.position ?? 0) }.map {
                                G(name: $0.name, weight: weighted ? $0.groupWeight : nil,
                                  currentPercent: actual.groups[$0.id] ?? nil, whatIfPercent: overrides.isEmpty ? nil : (simulated.groups[$0.id] ?? nil))
                            },
                            ungradedAssignments: ungraded,
                            note: "채점된 과제만으로 계산합니다. what_if 에 과제 ID와 가정 점수를 넣으면 whatIfTotal 이 계산됩니다. 최저점 제외 같은 규칙은 반영하지 않습니다."))
    }

    // MARK: - 과목 파일 전체 다운로드

    @MainActor
    private final class FileJobs {
        static let shared = FileJobs()
        struct Job: Encodable {
            var course: String; var folder: String; var total: Int; var done: Int; var skipped: Int
            var failed: [String]; var current: String?; var finished: Bool; var started: Date
        }
        var jobs: [Int: Job] = [:]
    }

    private static func downloadCourseFiles(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        if let j = await MainActor.run(body: { FileJobs.shared.jobs[cid] }), !j.finished {
            return try json(["note": "이 과목 파일을 이미 받는 중입니다. get_file_downloads 로 확인하세요."])
        }
        let name = (await courseNames(c))[cid] ?? "과목 \(cid)"
        async let filesReq: [CanvasFile] = c.getAll("/api/v1/courses/\(cid)/files")
        async let foldersReq: [Folder] = (try? c.getAll("/api/v1/courses/\(cid)/folders")) ?? []
        let (allFiles, folders) = try await (filesReq, foldersReq)
        let folderNames = Dictionary(folders.map { ($0.id, $0.fullName ?? $0.name ?? "") }, uniquingKeysWith: { a, _ in a })
        let query = a.string("query")
        let files = allFiles.filter { file in file.lockedForUser != true && (query.map { file.name.localizedCaseInsensitiveContains($0) } ?? true) }
        guard !files.isEmpty else { throw MCPToolError("받을 파일이 없습니다.") }
        let root = FileLocations.destination(course: name, folderPath: nil, fileName: "x").deletingLastPathComponent()
        let total = files.reduce(0) { $0 + ($1.size ?? 0) }
        await MainActor.run {
            FileJobs.shared.jobs[cid] = .init(course: name, folder: root.path, total: files.count, done: 0, skipped: 0,
                                              failed: [], current: nil, finished: false, started: Date())
        }
        Task.detached {
            for f in files {
                let dest = FileLocations.destination(course: name, folderPath: f.folderId.flatMap { folderNames[$0] }, fileName: f.name)
                await MainActor.run { FileJobs.shared.jobs[cid]?.current = f.name }
                let existing = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int) ?? nil
                if let existing, existing == f.size {
                    await MainActor.run { FileJobs.shared.jobs[cid]?.skipped += 1; FileJobs.shared.jobs[cid]?.done += 1 }
                    continue
                }
                do {
                    try await c.download(f, to: dest)
                    await MainActor.run { FileJobs.shared.jobs[cid]?.done += 1 }
                } catch {
                    await MainActor.run { FileJobs.shared.jobs[cid]?.failed.append("\(f.name): \(error.localizedDescription)"); FileJobs.shared.jobs[cid]?.done += 1 }
                }
            }
            await MainActor.run { FileJobs.shared.jobs[cid]?.finished = true; FileJobs.shared.jobs[cid]?.current = nil }
        }
        struct Out: Encodable { let course: String; let folder: String; let files: Int; let totalSize: String; let note: String }
        return try json(Out(course: name, folder: root.path, files: files.count, totalSize: Fmt.bytes(total),
                            note: "백그라운드에서 하나씩 받습니다. get_file_downloads 로 진행 상황을 확인하세요. Claude 앱을 종료하면 멈춥니다."))
    }

    private static func fileDownloads() async throws -> String {
        let jobs = await MainActor.run { FileJobs.shared.jobs.values.sorted { $0.started > $1.started } }
        if jobs.isEmpty { return "{\n  \"downloads\" : [],\n  \"note\" : \"이 세션에서 시작한 파일 다운로드가 없습니다.\"\n}" }
        return try json(["downloads": jobs])
    }

    // MARK: - 영상 다운로드 취소

    private static func cancelVideoDownload(_ a: MCPArgs) async throws -> String {
        let cancelled: [String] = await MainActor.run {
            let dl = VideoDownloads.shared
            let active = dl.orderedJobs.filter { $0.state.isActive }
            let targets: [VideoDownloads.Job]
            if a.bool("all") == true {
                targets = active
            } else if let cid = a.int("course_id"), let iid = a.string("item_id") {
                targets = active.filter { $0.id == "\(cid)_\(iid)" }
            } else {
                targets = []
            }
            targets.forEach { dl.cancel($0.id) }
            return targets.map(\.title)
        }
        if cancelled.isEmpty, a.bool("all") != true, a.int("course_id") == nil {
            throw MCPToolError("course_id 와 item_id 를 주거나 all=true 로 호출하세요.")
        }
        return try json(["cancelled": cancelled, "note": [cancelled.isEmpty ? "진행 중인 해당 다운로드가 없습니다." : "취소했습니다. 대기 중이던 다음 영상들도 함께 멈춥니다."]])
    }

    // MARK: - 캘린더 내보내기

    private static func exportCalendar(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let mode = a.string("mode") ?? "ics"
        if mode == "subscribe" || mode == "feed_url" {
            let p: UserProfile = try await c.get("/api/v1/users/self/profile", cache: false)
            guard let ics = p.calendar?.ics, var comps = URLComponents(string: ics) else {
                throw MCPToolError("LMS 가 캘린더 피드 주소를 주지 않았습니다.")
            }
            comps.scheme = "webcal"
            let webcal = comps.url?.absoluteString ?? ics
            if mode == "subscribe", let u = URL(string: webcal) {
                await MainActor.run { _ = NSWorkspace.shared.open(u) }
                return try json(["opened": webcal, "note": "Apple 캘린더 구독 창을 열었습니다. 사용자가 [구독]을 누르면 LMS 일정이 자동으로 동기화됩니다."])
            }
            return try json(["feed_url": ics, "webcal_url": webcal, "note": "이 주소를 캘린더 앱에 구독으로 추가하면 LMS 일정이 자동으로 동기화됩니다. 개인 주소이니 공유하지 마세요."])
        }
        let (items, _) = try await deadlineItems(c, days: Double(a.int("days") ?? 60), termId: nil)
        let deadlineItems = items.map { d -> DeadlineItem in
            let source: DeadlineItem.Source
            switch (d.source, d.kind) {
            case ("learningx", "영상"): source = .learningX(.video)
            case ("learningx", "퀴즈"): source = .learningX(.quiz)
            case ("learningx", _): source = .learningX(.assignment)
            default: source = .canvas
            }
            return DeadlineItem(id: "\(d.source).\(d.courseId).\(Int(d.dueAt.timeIntervalSince1970)).\(d.title.utf8.count)", title: d.title, courseId: d.courseId, courseName: d.course,
                                due: d.dueAt, source: source, url: d.url.flatMap(URL.init(string:)))
        }
        let dir = FileLocations.downloadsRoot
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("LearningX-마감.ics")
        try ICSExporter.make(deadlineItems).write(to: file, atomically: true, encoding: .utf8)
        return try json(["saved": file.path, "events": String(deadlineItems.count),
                         "note": "파일을 열면 캘린더 앱에 마감 일정이 추가됩니다. (각 일정 1시간 전 알림 포함)"])
    }

    // MARK: - 앱 설정

    private static let settingSpecs: [(key: String, type: String, description: String)] = [
        ("refreshMinutes", "int", "자동 새로고침 주기(분). 0 = 끄기"),
        ("notifyLX24h", "bool", "24시간 이내 마감 항목 알림 (항목당 1회)"),
        ("notifyReminders", "bool", "마감 전 예약 알림 사용"),
        ("reminderLeadHours", "string", "예약 알림 시점(시간, 쉼표 구분). 예: \"72,24,1,0.5\""),
        ("notifyAnnouncements", "bool", "새 공지 알림"),
        ("notifyGrades", "bool", "새 성적 알림"),
        ("notifyAttendance", "bool", "지각·결석 처리 알림"),
        ("showMenuBar", "bool", "메뉴 막대 위젯 표시"),
        ("showPastCourses", "bool", "지난 학기 과목도 표시"),
        ("downloadFolder", "string", "다운로드 폴더 경로. 빈 문자열 = 기본(~/Downloads/LearningX)")
    ]

    private static func getSettings() throws -> String {
        let d = UserDefaults.standard
        struct S: Encodable { let key: String; let value: String; let type: String; let description: String }
        let out = settingSpecs.map { spec -> S in
            let value: String
            switch spec.type {
            case "bool": value = d.bool(forKey: spec.key) ? "true" : "false"
            case "int": value = String(d.integer(forKey: spec.key))
            default: value = d.string(forKey: spec.key) ?? (spec.key == "downloadFolder" ? "" : "")
            }
            return S(key: spec.key, value: value, type: spec.type, description: spec.description)
        }
        return try json(["settings": out]) + "\n" + json(["download_folder_effective": FileLocations.downloadsRoot.path])
    }

    private static func updateSettings(_ a: MCPArgs) throws -> String {
        guard let changes = a.raw["settings"] as? [String: Any], !changes.isEmpty else {
            throw MCPToolError("settings 에 바꿀 항목을 넣어 주세요. 예: {\"notifyGrades\": false}")
        }
        let d = UserDefaults.standard
        var applied: [String] = []
        for (key, raw) in changes {
            guard let spec = settingSpecs.first(where: { $0.key == key }) else {
                throw MCPToolError("알 수 없는 설정: \(key). get_settings 로 항목을 확인하세요.")
            }
            switch spec.type {
            case "bool":
                let v: Bool? = (raw as? Bool) ?? (raw as? String).map { ["true", "1", "yes"].contains($0.lowercased()) }
                guard let v else { throw MCPToolError("\(key) 는 true/false 여야 합니다.") }
                d.set(v, forKey: key); applied.append("\(key)=\(v)")
            case "int":
                let v: Int? = (raw as? NSNumber)?.intValue ?? (raw as? String).flatMap(Int.init)
                guard let v, v >= 0 else { throw MCPToolError("\(key) 는 0 이상의 정수여야 합니다.") }
                d.set(v, forKey: key); applied.append("\(key)=\(v)")
            default:
                let v = (raw as? String) ?? "\(raw)"
                if key == "reminderLeadHours",
                   v.split(separator: ",").contains(where: { Double($0.trimmingCharacters(in: .whitespaces)) == nil }) {
                    throw MCPToolError("reminderLeadHours 는 \"24,1\" 처럼 숫자를 쉼표로 구분해야 합니다.")
                }
                d.set(v, forKey: key); applied.append("\(key)=\(v)")
            }
        }
        d.synchronize()
        return try json(["applied": applied, "note": ["앱에 저장했습니다. 알림 예약과 자동 새로고침 주기는 앱의 다음 새로고침부터 적용됩니다."]])
    }

    // MARK: - 앱 제어

    private static let tabNames: [String: String] = [
        "overview": "개요", "announcements": "공지", "assignments": "과제", "modules": "모듈", "attendance": "출석",
        "files": "파일", "quizzes": "퀴즈", "discussions": "토론", "pages": "페이지", "grades": "성적"
    ]

    private static func openInApp(_ a: MCPArgs) async throws -> String {
        let screen = try a.requireString("screen")
        if screen == "course", a.int("course_id") == nil { throw MCPToolError("screen=course 에는 course_id 가 필요합니다.") }
        let request = AppRequest(action: .show, screen: screen, courseId: a.int("course_id"), tab: a.string("tab").flatMap { tabNames[$0] })
        let result = try await AppBridge.send(request)
        return try json(["result": result, "screen": screen])
    }

    private static func openLogin() async throws -> String {
        let result = try await AppBridge.send(AppRequest(action: .lxLogin))
        invalidateLXToken()
        return try json(["result": result,
                         "note": "앱에 LMS 로그인 창을 띄웠습니다. 사용자가 로그인을 마치면 1분 안에 MCP 도구들도 새 세션을 씁니다."])
    }

    private static func search(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let query = try a.requireString("query")
        let list = try await courses(c)
        let targets = a.int("course_id").map { id in list.filter { $0.id == id } } ?? list
        struct Hit: Encodable { let type: String; let course: String; let courseId: Int; let title: String; let id: Int?; let date: Date?; let url: String? }
        let since = Date().addingTimeInterval(-180 * 86_400)
        var hits: [Hit] = []
        await withTaskGroup(of: [Hit].self) { group in
            for course in targets {
                group.addTask {
                    var out: [Hit] = []
                    func match(_ s: String?) -> Bool { s?.localizedCaseInsensitiveContains(query) ?? false }
                    if let asg: [Assignment] = try? await c.getAll("/api/v1/courses/\(course.id)/assignments") {
                        out += asg.filter { match($0.name) }.map {
                            Hit(type: "과제", course: course.cleanName, courseId: course.id, title: $0.title, id: $0.id, date: $0.dueAt, url: $0.htmlUrl)
                        }
                    }
                    if let anns: [DiscussionTopic] = try? await c.getAll("/api/v1/courses/\(course.id)/discussion_topics",
                                                                        [.init(name: "only_announcements", value: "true")]) {
                        out += anns.filter { ($0.postedAt ?? .distantPast) > since && (match($0.title) || match(text($0.message))) }.map {
                            Hit(type: "공지", course: course.cleanName, courseId: course.id, title: $0.title ?? "", id: $0.id, date: $0.postedAt, url: $0.htmlUrl)
                        }
                    }
                    if let files: [CanvasFile] = try? await c.getAll("/api/v1/courses/\(course.id)/files",
                                                                    [.init(name: "search_term", value: query)]) {
                        out += files.map {
                            Hit(type: "파일", course: course.cleanName, courseId: course.id, title: $0.name, id: $0.id, date: $0.updatedAt, url: nil)
                        }
                    }
                    if let mods: [CourseModule] = try? await c.getAll("/api/v1/courses/\(course.id)/modules",
                                                                     [.init(name: "include[]", value: "items")]) {
                        for m in mods {
                            out += (m.items ?? []).filter { match($0.title) }.map {
                                Hit(type: "모듈 항목(\($0.type ?? ""))", course: course.cleanName, courseId: course.id, title: $0.title ?? "",
                                    id: $0.contentId, date: nil, url: $0.htmlUrl)
                            }
                        }
                    }
                    return out
                }
            }
            for await part in group { hits += part }
        }
        hits.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return try json(["count": hits.count]) + "\n" + json(hits)
    }
}
