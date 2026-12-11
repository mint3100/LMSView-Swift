import Foundation
import AppKit

/// MCP 로 노출하는 LMS 도구들. 모든 시간은 이 Mac 의 시간대(ISO 8601, 예: +09:00)로 돌려준다.
enum MCPTools {

    static var instructions: String {
        L("""
        LMS View: 사용자의 LearningX 2.0(Canvas 기반) LMS 계정에 연결된 도구입니다.
        - 과목, 마감(과제·동영상·퀴즈), 공지, 게시판, 모듈, 파일, 성적, 출석, 캘린더, 메시지를 조회할 수 있습니다.
        - 무엇을 해야 하는지 물으면 get_upcoming_deadlines 와 get_learningx_todos 를 먼저 쓰세요.
        - course_id 는 list_courses 로 확인합니다. 과목 이름으로 요청받으면 list_courses 로 ID를 찾으세요.
        - 많은 과목이 공지를 Canvas 공지가 아니라 LearningX 게시판에 올립니다. list_announcements 는 게시판의 공지도 함께 모으며, 게시판 글 전체는 list_boards → list_board_posts → get_board_post 로 읽습니다.
        - 시간은 모두 사용자 현지 시간대(ISO 8601)입니다. remaining 필드는 남은 시간을 사람이 읽기 쉽게 적은 것입니다.
        - 강의 동영상은 '파일' 메뉴가 아니라 LearningX 강의 콘텐츠에 있습니다. 영상 관련 요청에는 list_lecture_videos, download_lecture_video, get_video_downloads, open_lecture_video 를 쓰세요.
        - 과목 페이지·공지·과제·게시판 본문에 링크된 파일은 linked_files 에 file_id 로 나옵니다. 파일 메뉴가 닫힌 과목이어도 download_file 로 받거나 get_file_text 로 내용을 바로 읽을 수 있습니다.
        - 할 일·출석·영상 도구는 현재 학기와 함께 상시 과목 학기(Default Term: 교육·워크숍 등)도 봅니다. 지난 학기 과목은 list_courses(include_past=true) 로 확인합니다.
        - 다운로드는 LMS View 앱이 받으며 도구는 시작만 하고 바로 응답합니다. 진행 상황은 get_video_downloads / get_file_downloads 로 확인하세요. 받은 영상은 개인 학습용이며, 다운로드한 영상 시청은 출석에 반영되지 않습니다.
        - reply_conversation 은 실제로 메시지를 보내고, 다운로드 도구는 이 Mac 에 파일을 저장합니다. 사용자가 원할 때만 쓰세요.
        - 동영상 진도·출석·게시판은 LearningX 세션이 필요합니다. 만료되었다는 오류가 나면 사용자에게 LMS View 앱에서 LMS에 다시 로그인해 달라고 안내하세요.
        """)
    }

    // MARK: - 도구 정의

    private static func tool(_ name: String, _ title: String, _ description: String,
                             _ properties: [String: [String: Any]] = [:], required: [String] = [],
                             readOnly: Bool = true, destructive: Bool = false) -> [String: Any] {
        [
            "name": name,
            "title": title,
            "description": description,
            "inputSchema": ["type": "object", "properties": properties, "required": required],
            // 모든 도구는 JSON 객체 하나를 돌려준다 (structuredContent 로도 보냄)
            "outputSchema": ["type": "object"],
            "annotations": ["title": title, "readOnlyHint": readOnly, "destructiveHint": destructive,
                            "idempotentHint": readOnly, "openWorldHint": true]
        ]
    }

    private static func int(_ d: String) -> [String: Any] { ["type": "integer", "description": d] }
    private static func str(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
    private static func bool(_ d: String) -> [String: Any] { ["type": "boolean", "description": d] }
    private static func enumStr(_ d: String, _ values: [String]) -> [String: Any] { ["type": "string", "description": d, "enum": values] }

    private static var courseId: [String: Any] { int(L("과목 ID (list_courses 로 확인)")) }

    static var definitions: [[String: Any]] {
        [
            tool("get_profile", L("내 정보"), L("LMS 사용자 정보와 연결 상태(Canvas 토큰, LearningX 세션)를 확인합니다.")),
            tool("list_courses", L("수강 과목"),
                 L("수강 중인 과목 목록(ID, 이름, 학기, 교수, 현재 점수)을 가져옵니다. 수강 기간이 끝난 지난 학기 과목은 LMS 가 내용 조회를 막아 restricted 로 표시되며 이름·학기만 나옵니다."),
                 ["include_past": bool(L("지난 학기 과목 포함 (기본 false)")),
                  "term_id": int(L("이 LearningX 학기의 과목만 (list_learningx_terms, 선택)"))]),
            tool("get_upcoming_deadlines", L("다가오는 마감"),
                 L("아직 하지 않은 과제·동영상 강의·퀴즈의 마감을 가까운 순으로 모아 보여줍니다. (LearningX 할 일 + Canvas 미제출 과제)"),
                 ["days": int(L("앞으로 며칠까지 볼지 (기본 14)")), "term_id": int(L("LearningX 학기 ID (list_learningx_terms, 생략하면 현재 학기)")),
                  "include_default_term": bool(L("상시 과목 학기(Default Term·기본 학기: 교육·워크숍 등)도 함께 보기 (기본 true)"))]),
            tool("get_learningx_todos", L("LearningX 할 일"),
                 L("LearningX 할 일 목록(동영상/과제/퀴즈)을 과목별로 가져옵니다. 동영상은 바로 열 수 있는 링크를 포함합니다."),
                 ["term_id": int(L("LearningX 학기 ID (list_learningx_terms, 생략하면 현재 학기)")), "include_default_term": bool(L("상시 과목 학기(Default Term·기본 학기: 교육·워크숍 등)도 함께 보기 (기본 true)"))]),
            tool("list_assignments", L("과제 목록"), L("과목의 과제 목록과 제출 상태·점수를 가져옵니다."),
                 ["course_id": courseId,
                  "status": enumStr(L("상태 필터 (기본 all)"), ["all", "upcoming", "missing", "submitted", "graded"])],
                 required: ["course_id"]),
            tool("get_assignment", L("과제 상세"), L("과제 설명(본문), 마감, 배점, 제출 방식, 내 제출 상태를 가져옵니다."),
                 ["course_id": courseId, "assignment_id": int(L("과제 ID"))], required: ["course_id", "assignment_id"]),
            tool("list_announcements", L("공지 목록"),
                 L("최근 공지를 가져옵니다. Canvas 공지와 LearningX 게시판의 공지를 함께 모으며, course_id 를 빼면 모든 과목의 공지를 모읍니다."),
                 ["course_id": int(L("과목 ID (생략하면 전체 과목)")), "days": int(L("최근 며칠 (기본 30)")),
                  "limit": int(L("최대 개수 (기본 20). 넘치면 고정 공지와 Canvas 공지에 먼저 자리를 줍니다.")),
                  "include_body": bool(L("본문·첨부·본문 속 파일 링크 포함 (기본 false). 게시판 글은 글마다 따로 불러와 조금 느립니다.")),
                  "query": str(L("제목·본문 검색어 (선택). \"기말|시험\" 은 둘 중 하나, \"기말 리포트\" 는 두 단어 모두")),
                  "boards": enumStr(L("LearningX 게시판 글 포함 범위 (기본 notice: 공지 게시판과 공지로 고정된 글, all: 모든 게시판 글, none: 제외)"),
                                    ["notice", "all", "none"]),
                  "include_qna": bool(L("boards=all 일 때 Q&A·질문·토론 게시판 글도 포함 (기본 false)"))]),
            tool("list_boards", L("게시판 목록"),
                 L("과목의 LearningX 게시판 목록(공지·Q&A·자료실 등)과 게시판별 글 수, 안 읽은 글 수를 가져옵니다. course_id 를 빼면 수강 중인 전체 과목."),
                 ["course_id": int(L("과목 ID (선택)"))]),
            tool("list_board_posts", L("게시판 글 목록"),
                 L("LearningX 게시판의 글 목록을 가져옵니다. 한 페이지에 보통 20개이며 공지로 고정된 글이 앞에 옵니다."),
                 ["course_id": courseId, "board_id": int(L("게시판 ID (list_boards)")), "page": int(L("페이지 (기본 1)")),
                  "query": str(L("검색어 (선택)")), "search_in": enumStr(L("검색 대상 (기본 title)"), ["title", "content", "writer"]),
                  "unread_only": bool(L("안 읽은 글만 (기본 false)"))],
                 required: ["course_id", "board_id"]),
            tool("get_board_post", L("게시판 글 읽기"),
                 L("LearningX 게시판 글의 본문(텍스트), 첨부파일(download_file 의 file_id), 댓글을 가져옵니다. 기본으로는 LMS 에서 읽음 처리하지 않습니다."),
                 ["course_id": courseId, "board_id": int(L("게시판 ID")), "post_id": int(L("글 ID (list_board_posts)")),
                  "mark_read": bool(L("true 면 LMS 에서도 읽음으로 표시하고 조회수를 올림 (기본 false)"))],
                 required: ["course_id", "board_id", "post_id"]),
            tool("get_announcement", L("공지 상세"), L("공지 본문(텍스트)과 첨부파일을 가져옵니다."),
                 ["course_id": courseId, "announcement_id": int(L("공지 ID"))], required: ["course_id", "announcement_id"]),
            tool("list_modules", L("모듈"), L("과목의 주차별 모듈과 학습 항목(완료 여부, 마감)을 가져옵니다."),
                 ["course_id": courseId], required: ["course_id"]),
            tool("get_page", L("페이지"), L("과목 페이지 본문을 가져옵니다. page_url 을 빼면 과목 홈(첫 페이지)을 가져옵니다."),
                 ["course_id": courseId, "page_url": str(L("페이지 URL 이름(slug)"))], required: ["course_id"]),
            tool("get_syllabus", L("강의계획서"), L("과목 강의계획서 본문을 가져옵니다."), ["course_id": courseId], required: ["course_id"]),
            tool("list_files", L("파일 목록"), L("과목 파일(강의자료) 목록을 가져옵니다."),
                 ["course_id": courseId, "query": str(L("파일 이름 검색어"))], required: ["course_id"]),
            tool("download_file", L("파일 다운로드"),
                 L("LMS 파일을 이 Mac 의 다운로드 폴더(~/Downloads/LearningX/<과목>/)에 저장하고 경로를 돌려줍니다."),
                 ["file_id": int(L("파일 ID")), "course_id": int(L("과목 ID (폴더 이름에 사용, 선택)"))],
                 required: ["file_id"], readOnly: false),
            tool("get_file_text", L("파일 내용 읽기"),
                 L("LMS 파일을 저장하지 않고 내용을 텍스트로 읽습니다. PDF, Word(.docx), PowerPoint(.pptx), Excel(.xlsx), 한글(.hwpx, .hwp), 텍스트·HTML·CSV 를 지원합니다. 길면 offset 으로 이어서 읽습니다."),
                 ["file_id": int(L("파일 ID (list_files, 첨부파일, linked_files)")), "course_id": int(L("과목 ID (선택)")),
                  "offset": int(L("몇 번째 글자부터 (기본 0, 이전 결과의 next_offset)")),
                  "max_chars": int(L("최대 글자 수 (기본 20000, 최대 100000)"))],
                 required: ["file_id"]),
            tool("get_grades", L("성적"),
                 L("성적을 가져옵니다. course_id 를 빼면 과목별 현재 점수, 넣으면 과제 그룹별 비중과 과제별 점수를 보여줍니다."),
                 ["course_id": int(L("과목 ID (선택)"))]),
            tool("get_attendance", L("출석 현황"),
                 L("LearningX 동영상 강의 출석 현황을 가져옵니다. course_id 를 빼면 과목별 출석률·지각·결석과 지금 들어야 할 강의, 넣으면 주차별 강의 목록을 보여줍니다."),
                 ["course_id": int(L("과목 ID (선택)")), "term_id": int(L("LearningX 학기 ID (list_learningx_terms, 생략하면 현재 학기)")), "include_default_term": bool(L("상시 과목 학기(Default Term·기본 학기: 교육·워크숍 등)도 함께 보기 (기본 true)"))]),
            tool("get_video_progress", L("동영상 진도율"), L("동영상 강의 하나의 시청 진도율을 조회합니다."),
                 ["course_id": courseId, "item_id": str(L("출석 항목 ID (get_attendance 의 item_id)"))],
                 required: ["course_id", "item_id"]),
            tool("list_calendar_events", L("캘린더"), L("과목 일정과 과제 마감 일정을 가져옵니다."),
                 ["days": int(L("앞으로 며칠 (기본 14)")), "past_days": int(L("지난 며칠도 포함 (기본 0)"))]),
            tool("list_conversations", L("받은 메시지"), L("LMS 받은 편지함의 대화 목록을 가져옵니다."),
                 ["scope": enumStr(L("범위 (기본 inbox)"), ["inbox", "unread", "starred", "sent"]), "limit": int(L("최대 개수 (기본 20)"))]),
            tool("get_conversation", L("메시지 내용"), L("대화 하나의 모든 메시지를 가져옵니다."),
                 ["conversation_id": int(L("대화 ID"))], required: ["conversation_id"]),
            tool("reply_conversation", L("메시지 답장"),
                 L("대화에 답장을 보냅니다. 실제로 상대방(교수·조교 등)에게 메시지가 전송되므로 사용자가 내용을 확인한 뒤에만 사용하세요."),
                 ["conversation_id": int(L("대화 ID")), "body": str(L("보낼 내용"))],
                 required: ["conversation_id", "body"], readOnly: false, destructive: false),
            tool("list_lecture_videos", L("강의 영상 목록"),
                 L("LearningX 동영상 강의 목록을 가져옵니다. 출석이 끝난 영상도 포함하며, 이미 이 Mac 에 저장된 영상은 경로를 함께 보여줍니다. course_id 를 빼면 이번 학기 전체 과목."),
                 ["course_id": int(L("과목 ID (선택)")), "query": str(L("제목 검색어 (선택)")), "term_id": int(L("LearningX 학기 ID (list_learningx_terms, 생략하면 현재 학기)")),
                  "include_default_term": bool(L("상시 과목 학기(Default Term·기본 학기: 교육·워크숍 등)도 함께 보기 (기본 true)"))]),
            tool("download_lecture_video", L("강의 영상 다운로드"),
                 L("강의 영상을 ~/Downloads/LearningX/<과목>/강의 영상/ 에 저장하기 시작합니다. LMS View 앱이 백그라운드에서 받으므로 바로 응답하며, get_video_downloads 로 확인하세요. 이미 저장된 영상은 건너뜁니다. 개인 학습용으로만 사용해야 합니다."),
                 ["course_id": courseId,
                  "item_ids": ["type": "array", "items": ["type": "string"], "description": L("받을 영상의 item_id 목록 (list_lecture_videos 의 item_id)")],
                  "all": bool(L("true 면 이 과목의 공개된 영상을 모두 받음"))],
                 required: ["course_id"], readOnly: false),
            tool("get_video_downloads", L("영상 다운로드 상태"), L("진행 중이거나 끝난 강의 영상 다운로드의 상태(진행률, 저장 경로)를 보여줍니다.")),
            tool("open_lecture_video", L("강의 영상 열기"),
                 L("강의 영상을 엽니다. mode=app: LMS View 앱 안 공식 플레이어 창(진도·출석 기록), mode=lms: 기본 브라우저의 공식 플레이어(진도·출석 기록), mode=app_speed: 앱의 배속 플레이어(출석 미반영, 저장된 파일이 있으면 그것을 재생), mode=file: 저장된 파일을 기본 영상 앱으로 엽니다."),
                 ["course_id": courseId, "item_id": str(L("영상 item_id")),
                  "mode": enumStr(L("열기 방식 (기본 app)"), ["app", "lms", "app_speed", "file"])],
                 required: ["course_id", "item_id"], readOnly: false),
            tool("list_learningx_terms", L("LearningX 학기 목록"), L("LearningX 학기 목록과 현재 선택된 학기를 보여줍니다.")),
            tool("select_learningx_term", L("LearningX 학기 선택"),
                 L("이 대화에서 LearningX 할 일·출석·영상 도구가 기본으로 쓸 학기를 바꿉니다."),
                 ["term_id": int(L("학기 ID (list_learningx_terms)"))], required: ["term_id"]),
            tool("list_quizzes", L("퀴즈 목록"), L("과목의 퀴즈 목록(마감, 문항 수, 제한 시간, 응시 횟수, 배점)을 가져옵니다."),
                 ["course_id": courseId], required: ["course_id"]),
            tool("get_quiz", L("퀴즈 상세"), L("퀴즈 안내문과 설정, 내 응시 기록(점수)을 가져옵니다."),
                 ["course_id": courseId, "quiz_id": int(L("퀴즈 ID"))], required: ["course_id", "quiz_id"]),
            tool("list_discussions", L("토론 목록"), L("과목의 토론 게시판 글 목록을 가져옵니다. (공지 제외)"),
                 ["course_id": courseId], required: ["course_id"]),
            tool("get_discussion", L("토론 상세"), L("토론 글 본문과 댓글·답글을 가져옵니다."),
                 ["course_id": courseId, "topic_id": int(L("토론 ID"))], required: ["course_id", "topic_id"]),
            tool("list_pages", L("페이지 목록"), L("과목의 페이지 목록을 가져옵니다. 본문은 get_page 로 읽습니다."),
                 ["course_id": courseId], required: ["course_id"]),
            tool("calculate_grade", L("예상 점수 계산"),
                 L("아직 채점되지 않은 과제에 가정 점수를 넣어 최종 점수를 계산합니다. (과제 그룹 비중 반영, 최저점 제외 규칙은 미반영)"),
                 ["course_id": courseId,
                  "what_if": ["type": "object", "additionalProperties": ["type": "number"],
                              "description": L("과제 ID → 가정 점수. 예: {\"275112\": 9}")]],
                 required: ["course_id"]),
            tool("download_course_files", L("과목 파일 전체 다운로드"),
                 L("과목 파일(강의자료)을 폴더 구조 그대로 ~/Downloads/LearningX/<과목>/ 에 저장하기 시작합니다. LMS View 앱이 백그라운드에서 받으므로 바로 응답하며, get_file_downloads 로 확인하세요. 같은 크기의 파일이 이미 있으면 건너뜁니다."),
                 ["course_id": courseId, "query": str(L("파일 이름 검색어 (일부만 받을 때)"))],
                 required: ["course_id"], readOnly: false),
            tool("get_file_downloads", L("파일 다운로드 상태"), L("download_course_files 로 시작한 파일 다운로드의 진행 상황을 보여줍니다.")),
            tool("cancel_video_download", L("다운로드 취소"),
                 L("진행 중이거나 대기 중인 강의 영상 다운로드를 취소합니다. item_id 없이 course_id 만 주면 그 과목의 파일 일괄 다운로드를 취소합니다."),
                 ["course_id": int(L("과목 ID")), "item_id": str(L("영상 item_id")), "all": bool(L("true 면 모든 영상·파일 다운로드 취소"))],
                 readOnly: false),
            tool("export_calendar", L("캘린더 내보내기"),
                 L("mode=ics: 다가오는 마감을 .ics 파일로 ~/Downloads/LearningX/ 에 저장합니다. mode=subscribe: LMS 캘린더 피드를 Apple 캘린더 구독 창으로 엽니다. mode=feed_url: 구독 주소만 돌려줍니다."),
                 ["mode": enumStr(L("방식 (기본 ics)"), ["ics", "subscribe", "feed_url"]), "days": int(L("ics 에 넣을 기간(일, 기본 60)"))],
                 readOnly: false),
            tool("get_settings", L("앱 설정 보기"), L("LMS View 앱 설정(알림, 자동 새로고침, 다운로드 폴더 등)을 보여줍니다.")),
            tool("update_settings", L("앱 설정 바꾸기"),
                 L("LMS View 앱 설정을 바꿉니다. 바꿀 항목만 settings 에 넣으세요. 항목 이름과 의미는 get_settings 로 확인합니다."),
                 ["settings": ["type": "object", "description": L("예: {\"notifyReminders\": true, \"reminderLeadHours\": \"24,3,1\"}")]],
                 required: ["settings"], readOnly: false),
            tool("open_in_app", L("앱에서 열기"),
                 L("LMS View 앱을 앞으로 가져와 특정 화면을 엽니다. (앱이 꺼져 있으면 실행)"),
                 ["screen": enumStr(L("화면"), ["dashboard", "todos", "attendance", "videos", "calendar", "grades", "inbox", "course"]),
                  "course_id": int(L("screen=course 일 때 과목 ID")),
                  "tab": enumStr(L("screen=course 일 때 탭"), ["overview", "announcements", "boards", "assignments", "modules", "attendance",
                                                          "files", "quizzes", "discussions", "pages", "grades"])],
                 required: ["screen"], readOnly: false),
            tool("open_learningx_login", L("LearningX 로그인 열기"),
                 L("LearningX 세션이 만료되었을 때 LMS View 앱의 LMS 로그인 창을 엽니다. 사용자가 직접 로그인해야 하며, 로그인하면 이 MCP 도구들도 자동으로 새 세션을 씁니다."), readOnly: false),
            tool("search", L("LMS 검색"),
                 L("과목들의 과제·공지·게시판 글·파일·모듈 항목에서 검색어를 찾습니다. 공지와 게시판 글은 본문도 찾습니다. 여러 검색어를 한 번에 찾을 수 있습니다."),
                 ["query": str(L("검색어. \"기말|시험|리포트\" 처럼 | 나 쉼표로 나누면 그중 하나라도, \"기말 리포트\" 처럼 띄어 쓰면 두 단어 모두 들어간 항목")), "course_id": int(L("과목 ID (생략하면 수강 중인 전체 과목)"))], required: ["query"])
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
        case "list_boards": return try await listBoards(c, args)
        case "list_board_posts": return try await listBoardPosts(c, args)
        case "get_board_post": return try await getBoardPost(c, args)
        case "list_modules": return try await listModules(c, args)
        case "get_page": return try await getPage(c, args)
        case "get_syllabus": return try await getSyllabus(c, args)
        case "list_files": return try await listFiles(c, args)
        case "download_file": return try await downloadFile(c, args)
        case "get_file_text": return try await getFileText(c, args)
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
        default: throw MCPToolError(L("알 수 없는 도구: {0}", name), unknownTool: true)
        }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case LMSError.lxExpired, LMSError.noLXToken:
            return L("LearningX 세션이 없거나 만료되었습니다. LMS View 앱을 열고 [설정 → LearningX]에서 LMS에 다시 로그인해 주세요. (open_learningx_login 도구로 로그인 창을 열 수 있습니다)")
        case LMSError.invalidToken:
            return L("Canvas API 토큰이 유효하지 않습니다. LMS View 앱에서 토큰을 다시 등록해 주세요.")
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
        guard let url = LMSClient.normalize(base) else { throw MCPToolError(L("LMS View 앱에서 먼저 학교 LMS 주소와 API 토큰을 등록해 주세요.")) }
        if cachedCanvasToken == nil { cachedCanvasToken = SecretStore.get("canvasToken") }
        guard let token = cachedCanvasToken else {
            throw MCPToolError(L("LMS View 앱에서 먼저 LMS 주소와 API 토큰을 등록해 주세요."))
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

    /// 목록 결과: {"count": n, "<key>": [...], ...extra}
    private struct Listing<T: Encodable>: Encodable {
        let key: String
        let items: [T]
        let extra: [String: String]

        struct Key: CodingKey {
            let stringValue: String
            init(_ s: String) { stringValue = s }
            init?(stringValue: String) { self.stringValue = stringValue }
            var intValue: Int? { nil }
            init?(intValue: Int) { nil }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Key.self)
            try c.encode(items.count, forKey: Key("count"))
            try c.encode(items, forKey: Key(key))
            for (k, v) in extra { try c.encode(v, forKey: Key(k)) }
        }
    }

    private static func listing<T: Encodable>(_ key: String, _ items: [T], extra: [String: String] = [:]) throws -> String {
        try json(Listing(key: key, items: items, extra: extra))
    }

    /// HTML 본문을 읽기 좋은 텍스트로
    static func text(_ html: String?) -> String? {
        guard var s = html, !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</(p|div|h[1-6]|tr|li|blockquote)>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<li[^>]*>", with: "• ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<img[^>]*>", with: L("[이미지]"), options: .regularExpression)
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

    /// 본문 HTML 에 링크로 걸린 LMS 파일 (예: <a href=".../files/123/download">자료.pdf</a>)
    struct LinkedFile: Encodable, Hashable { let fileId: Int; let name: String }

    private static let fileLinkRegex = try! NSRegularExpression(
        pattern: "<a\\b([^>]*?)href\\s*=\\s*[\"']([^\"']*?/files/(\\d+)[^\"']*)[\"']([^>]*)>(.*?)</a>",
        options: [.caseInsensitive, .dotMatchesLineSeparators])
    private static let titleAttrRegex = try! NSRegularExpression(pattern: "title\\s*=\\s*[\"']([^\"']+)[\"']", options: .caseInsensitive)

    static func linkedFiles(_ html: String?, excluding: Set<Int> = []) -> [LinkedFile] {
        guard let html, html.contains("/files/") else { return [] }
        let ns = html as NSString
        var seen = excluding
        var out: [LinkedFile] = []
        for m in fileLinkRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            guard let id = Int(ns.substring(with: m.range(at: 3))), !seen.contains(id) else { continue }
            seen.insert(id)
            var name = text(ns.substring(with: m.range(at: 5)))?.replacingOccurrences(of: "\n", with: " ") ?? ""
            if name.isEmpty || name == L("[이미지]") {
                let attrs = ns.substring(with: m.range(at: 1)) + ns.substring(with: m.range(at: 4))
                let a = attrs as NSString
                name = titleAttrRegex.firstMatch(in: attrs, range: NSRange(location: 0, length: a.length))
                    .map { a.substring(with: $0.range(at: 1)) } ?? ""
            }
            out.append(LinkedFile(fileId: id, name: name.isEmpty ? L("파일 {0}", id) : name))
        }
        return out
    }

    private static func linkedOrNil(_ html: String?, excluding: Set<Int> = []) -> [LinkedFile]? {
        let l = linkedFiles(html, excluding: excluding)
        return l.isEmpty ? nil : l
    }

    private static var linkedNote: String {
        L("linked_files 는 본문에 링크로 걸린 파일입니다. 파일 메뉴가 닫힌 과목에서도 file_id 로 download_file(저장) 또는 get_file_text(내용 읽기)를 쓸 수 있습니다.")
    }

    /// 검색어: "기말|시험" 또는 "기말, 시험" 은 둘 중 하나, "기말 리포트" 는 두 단어가 모두 있으면 일치 (대소문자·띄어쓰기 무시)
    struct QueryMatcher {
        let groups: [[String]]

        init?(_ query: String?) {
            guard let query else { return nil }
            let g = query.components(separatedBy: CharacterSet(charactersIn: "|,"))
                .map { $0.split(whereSeparator: \.isWhitespace).map { $0.lowercased() } }
                .filter { !$0.isEmpty }
            guard !g.isEmpty else { return nil }
            groups = g
        }

        func matches(_ fields: String?...) -> Bool {
            let hay = fields.compactMap { $0 }.joined(separator: "\n").lowercased()
            let compact = hay.filter { !$0.isWhitespace }
            return groups.contains { words in words.allSatisfy { hay.contains($0) || compact.contains($0) } }
        }

        /// 서버 검색에 넘길 단어 (묶음마다 가장 긴 단어)
        var serverTerms: [String] { groups.compactMap { $0.max { $0.count < $1.count } } }
    }

    private static func remaining(_ d: Date?) -> String? { d.map { Fmt.dday($0) } }

    private static func typeCode(_ t: LXItemType) -> String {
        switch t {
        case .video: return "video"
        case .assignment: return "assignment"
        case .quiz: return "quiz"
        case .other: return "other"
        }
    }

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

    /// 정규 학기가 아닌 상시 과목(교육·워크숍 등)이 들어 있는 학기. LMS 에 따라 "Default Term" / "기본 학기".
    private static func isCatchAllTerm(_ t: LXTerm) -> Bool {
        t.isDefault != true && (t.name ?? "").range(of: "default|기본", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// includeCatchAll 이면 고른 학기에 상시 과목 학기(Default Term)를 더해 함께 본다.
    private static func learningX(_ c: LMSClient, termId: Int? = nil, includeCatchAll: Bool = true) async throws -> LXData {
        let terms = try await lxTerms(c)
        let wanted = termId ?? selectedTermId
        guard let term = terms.first(where: { $0.id == wanted }) ?? terms.first(where: { $0.isDefault == true }) ?? terms.first else {
            return LXData(termName: nil, courseNames: [:], todos: [])
        }
        var picked = [term]
        if includeCatchAll { picked += terms.filter { isCatchAllTerm($0) && $0.id != term.id } }
        let q = picked.map { URLQueryItem(name: "term_ids[]", value: String($0.id)) }
        async let cs: [LXCourse] = c.lxGet("/learn_activities/courses", q)
        async let td: LXTodosResponse = c.lxGet("/learn_activities/to_dos", q)
        let (lxCourses, todos) = try await (cs, td)
        let names = Dictionary(lxCourses.map { ($0.id, Course.clean($0.name ?? L("과목 {0}", $0.id))) }, uniquingKeysWith: { a, _ in a })
        return LXData(termName: picked.compactMap(\.name).joined(separator: " + "), courseNames: names, todos: todos.toDos)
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
        let id: Int; let name: String; let code: String?; let term: String?; let teachers: String?
        let currentScore: Double?; let currentGrade: String?; let finalScore: Double?
        var restricted: Bool? = nil
        init(_ c: Course) {
            id = c.id; name = c.cleanName; code = c.courseCode; term = c.term?.name; teachers = c.teacherNames
            currentScore = c.studentEnrollment?.computedCurrentScore
            currentGrade = c.studentEnrollment?.computedCurrentGrade
            finalScore = c.studentEnrollment?.computedFinalScore
        }
        init(restricted c: LXCourse, term: String?) {
            id = c.id; name = Course.clean(c.name ?? L("과목 {0}", c.id)); code = nil; self.term = term; teachers = nil
            currentScore = nil; currentGrade = nil; finalScore = nil; restricted = true
        }
    }

    private static func listCourses(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let termId = a.int("term_id")
        let past = (a.bool("include_past") ?? false) || termId != nil
        var list = try await courses(c, includePast: past).map(CourseOut.init)
        guard past else { return try listing("courses", list) }
        // Canvas 는 수강 기간이 끝난 과목의 이름조차 주지 않으므로 LearningX 의 학기별 과목 목록으로 채운다.
        var extra: [String: String] = [:]
        do {
            let terms = try await withLXRetry { try await lxTerms($0) }
            let wanted = termId.map { id in terms.filter { $0.id == id } } ?? terms
            guard !wanted.isEmpty else { throw MCPToolError(L("없는 학기 ID 입니다. list_learningx_terms 로 확인하세요.")) }
            let termNames = Dictionary(terms.map { ($0.id, $0.name ?? String($0.id)) }, uniquingKeysWith: { a, _ in a })
            let lxCourses: [LXCourse] = try await withLXRetry {
                try await $0.lxGet("/learn_activities/courses", wanted.map { URLQueryItem(name: "term_ids[]", value: String($0.id)) })
            }
            if termId != nil {
                let ids = Set(lxCourses.map(\.id))
                list = list.filter { ids.contains($0.id) }
            }
            let known = Set(list.map(\.id))
            let added = lxCourses.filter { !known.contains($0.id) }.map { CourseOut(restricted: $0, term: $0.termId.flatMap { termNames[$0] }) }
            list += added
            if !added.isEmpty {
                extra["note"] = L("restricted 과목은 수강 기간이 끝나 LMS 가 내용 조회를 막고 있어 이름과 학기만 보여줍니다.")
            }
        } catch let e as MCPToolError {
            throw e
        } catch {
            extra["note"] = L("LearningX 세션이 없어 수강 기간이 끝난 과목은 빠졌을 수 있습니다. LMS View 앱에서 다시 로그인하면 포함됩니다.")
        }
        return try listing("courses", list, extra: extra)
    }

    private struct DeadlineOut: Encodable {
        /// type: video / assignment / quiz / other (기계용), kind: 사람이 읽는 이름
        let title: String; let type: String; let kind: String; let course: String; let courseId: Int
        let dueAt: Date; let remaining: String; let url: String?; let source: String
    }

    private static func upcomingDeadlines(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let days = Double(a.int("days") ?? 14)
        let (items, notes) = try await deadlineItems(c, days: days, termId: a.int("term_id"), includeCatchAll: a.bool("include_default_term") ?? true)
        struct Out: Encodable { let now: Date; let days: Int; let count: Int; let notes: [String]?; let deadlines: [DeadlineOut] }
        return try json(Out(now: Date(), days: Int(days), count: items.count, notes: notes.isEmpty ? nil : notes, deadlines: items))
    }

    private static func deadlineItems(_ c: LMSClient, days: Double, termId: Int?, includeCatchAll: Bool = true) async throws -> ([DeadlineOut], [String]) {
        let now = Date(), limit = now.addingTimeInterval(days * 86_400)
        let list = try await courses(c)
        var items: [DeadlineOut] = []
        var notes: [String] = []

        // LearningX 할 일
        if let lx = try? await learningX(c, termId: termId, includeCatchAll: includeCatchAll) {
            let att = await attendance(c, courseIds: Set(lx.todos.filter { !$0.todoList.isEmpty }.compactMap { $0.courseId.int }))
            for g in lx.todos {
                let cid = g.courseId.int ?? 0
                let name = lx.courseNames[cid] ?? list.first { $0.id == cid }?.cleanName ?? L("과목 {0}", cid)
                for t in g.todoList {
                    guard let due = t.due, due > now, due <= limit else { continue }
                    var url = t.htmlUrl
                    if t.kind == .video, let tid = t.targetId {
                        url = lectureURL(c, courseId: g.courseId.value, moduleItemId: att[cid]?.first { $0.itemId == tid }?.moduleItemId)
                    }
                    items.append(DeadlineOut(title: t.displayTitle, type: typeCode(t.kind), kind: t.kind.label, course: name, courseId: cid,
                                             dueAt: due, remaining: Fmt.dday(due), url: url, source: "learningx"))
                }
            }
        } else if c.lxToken != nil {
            notes.append(L("LearningX 세션이 만료되어 동영상 할 일은 빠졌습니다. 앱에서 다시 로그인하면 포함됩니다."))
        } else {
            notes.append(L("LearningX 가 연결되지 않아 동영상 할 일은 빠졌습니다."))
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
                        let quiz = x.isQuizAssignment == true
                        return DeadlineOut(title: x.title, type: quiz ? "quiz" : "assignment", kind: quiz ? L("퀴즈") : L("과제"), course: course.cleanName,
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
        let lx = try await learningX(c, termId: a.int("term_id"), includeCatchAll: a.bool("include_default_term") ?? true)
        let active = lx.todos.filter { !$0.todoList.isEmpty }
        let att = await attendance(c, courseIds: Set(active.compactMap { $0.courseId.int }))
        struct Item: Encodable { let type: String; let kind: String; let title: String; let dueAt: Date?; let remaining: String?; let url: String?; let itemId: String? }
        struct Group: Encodable { let course: String; let courseId: String; let items: [Item] }
        struct Out: Encodable { let term: String?; let counts: [String: Int]; let groups: [Group] }
        var counts: [String: Int] = [L("동영상"): 0, L("과제"): 0, L("퀴즈"): 0]
        let groups = active.map { g -> Group in
            let cid = g.courseId.int ?? 0
            let items = g.todoList.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }.map { t -> Item in
                counts[t.kind.summaryLabel, default: 0] += 1
                var url = t.htmlUrl
                if t.kind == .video, let tid = t.targetId {
                    url = lectureURL(c, courseId: g.courseId.value, moduleItemId: att[cid]?.first { $0.itemId == tid }?.moduleItemId)
                }
                return Item(type: typeCode(t.kind), kind: t.kind.label, title: t.displayTitle, dueAt: t.due, remaining: remaining(t.due), url: url, itemId: t.targetId)
            }
            return Group(course: lx.courseNames[cid] ?? L("과목 {0}", g.courseId.value), courseId: g.courseId.value, items: items)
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
        return try listing("assignments", filtered.map(AssignmentOut.init))
    }

    private static func getAssignment(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), aid = try a.requireInt("assignment_id")
        let x: Assignment = try await c.get("/api/v1/courses/\(cid)/assignments/\(aid)", [.init(name: "include[]", value: "submission")], cache: false)
        struct Out: Encodable {
            let assignment: AssignmentOut; let unlockAt: Date?; let lockAt: Date?; let submissionTypes: [String]?
            let grade: String?; let attempt: Int?; let description: String?; let linkedFiles: [LinkedFile]?; let note: String?
        }
        let linked = linkedOrNil(x.description)
        return try json(Out(assignment: AssignmentOut(x), unlockAt: x.unlockAt, lockAt: x.lockAt, submissionTypes: x.submissionTypes,
                            grade: x.submission?.grade, attempt: x.submission?.attempt, description: text(x.description),
                            linkedFiles: linked, note: linked == nil ? nil : linkedNote))
    }

    private struct AttachmentOut: Encodable {
        let fileId: Int; let name: String; let size: String
        init(_ a: Attachment) { fileId = a.id; name = a.name; size = Fmt.bytes(a.size) }
    }

    private struct AnnouncementOut: Encodable {
        /// source: canvas (Canvas 공지) / learningx_board (LearningX 게시판 글)
        let source: String
        let id: Int; let courseId: Int?; let course: String?; let title: String; let author: String
        let postedAt: Date?; let unread: Bool; var attachments: [AttachmentOut]?; var body: String?; let url: String?
        var boardId: Int? = nil; var board: String? = nil; var pinned: Bool? = nil; var attachmentCount: Int? = nil
        var linkedFiles: [LinkedFile]? = nil
    }

    private static func listAnnouncements(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let days = Double(a.int("days") ?? 30), limit = max(1, a.int("limit") ?? 20), includeBody = a.bool("include_body") ?? false
        let boardMode = a.string("boards") ?? "notice"
        let matcher = QueryMatcher(a.string("query"))
        let names = await courseNames(c)
        let ids: [Int]
        if let cid = a.int("course_id") { ids = [cid] } else { ids = try await courses(c).map(\.id) }
        let since = Date().addingTimeInterval(-days * 86_400)
        let start = Fmt.isoString(since), end = Fmt.isoString(Date().addingTimeInterval(86_400))
        var all: [DiscussionTopic] = []
        for chunk in stride(from: 0, to: ids.count, by: 10).map({ Array(ids[$0..<min($0 + 10, ids.count)]) }) {
            var q = chunk.map { URLQueryItem(name: "context_codes[]", value: "course_\($0)") }
            q += [.init(name: "start_date", value: start), .init(name: "end_date", value: end)]
            all += (try await c.getAll("/api/v1/announcements", q, maxPages: 5) as [DiscussionTopic])
        }
        var out = all.compactMap { t -> AnnouncementOut? in
            guard matcher?.matches(t.title, text(t.message)) ?? true else { return nil }
            let atts = t.attachments ?? []
            var o = AnnouncementOut(source: "canvas", id: t.id, courseId: t.courseId, course: t.courseId.flatMap { names[$0] }, title: t.title ?? "",
                                    author: t.authorName, postedAt: t.postedAt, unread: t.isUnread,
                                    attachments: atts.isEmpty ? nil : atts.map(AttachmentOut.init),
                                    body: includeBody ? text(t.message) : nil, url: t.htmlUrl)
            if includeBody { o.linkedFiles = linkedOrNil(t.message, excluding: Set(atts.map(\.id))) }
            return o
        }
        var extra: [String: String] = [:]
        var notes: [String] = []
        if boardMode != "none" {
            do {
                let refs = try await withLXRetry { cl in
                    try await recentBoardPosts(cl, courseIds: ids, since: since, all: boardMode == "all",
                                               includeDiscussion: a.bool("include_qna") ?? false)
                }
                out += refs.filter { matcher?.matches($0.post.title, $0.board.title) ?? true }.map { r in
                    AnnouncementOut(source: "learningx_board", id: r.post.id, courseId: r.courseId, course: names[r.courseId], title: r.post.title,
                                    author: r.post.userName ?? "", postedAt: r.post.postedAt, unread: r.post.unread, attachments: nil,
                                    body: nil, url: nil, boardId: r.board.id, board: r.board.title,
                                    pinned: r.post.isNotice == true ? true : nil,
                                    attachmentCount: (r.post.attachmentCount ?? 0) > 0 ? r.post.attachmentCount : nil)
                }
                if !includeBody { notes.append(L("게시판 글 본문은 include_body=true 로 함께 받거나 get_board_post(course_id, board_id, post_id)로 읽습니다.")) }
                if matcher != nil { notes.append(L("게시판 글은 제목으로만 query 를 찾습니다. 본문까지 찾으려면 search 를 쓰세요.")) }
            } catch {
                notes.append(L("LearningX 세션이 없거나 만료되어 게시판 글은 빠졌습니다. LMS View 앱에서 다시 로그인하면 포함됩니다."))
            }
        }
        out.sort { ($0.postedAt ?? .distantPast) > ($1.postedAt ?? .distantPast) }
        var picked = pickWithQuotas(out, limit: limit)
        if includeBody { await fillBoardBodies(&picked) }
        if out.count > picked.count {
            extra["total_matched"] = String(out.count)
            notes.append(L("조건에 맞는 글이 {0}개 더 있습니다. limit 을 늘리거나 query·course_id 로 좁히세요.", out.count - picked.count))
        }
        if !notes.isEmpty { extra["note"] = notes.joined(separator: " ") }
        return try listing("announcements", picked, extra: extra)
    }

    /// 최신순 목록에서 limit 개 고르기. 고정 공지와 Canvas 공지가 게시판 글에 밀려나지 않게 몫을 먼저 잡고,
    /// 게시판 하나가 결과를 다 채우지 않도록 게시판마다 상한을 둔다 (자리가 남으면 상한 없이 채움).
    private static func pickWithQuotas(_ sorted: [AnnouncementOut], limit: Int) -> [AnnouncementOut] {
        guard sorted.count > limit else { return sorted }
        var chosen = Set<Int>()
        var perBoard: [String: Int] = [:]
        let boardCap = max(3, limit / 4)
        func boardKey(_ x: AnnouncementOut) -> String? { x.boardId.map { "\(x.courseId ?? 0)|\($0)" } }
        func take(_ n: Int, capped: Bool = true, _ pred: (AnnouncementOut) -> Bool) {
            var k = 0
            for (i, x) in sorted.enumerated() where k < n && chosen.count < limit && !chosen.contains(i) && pred(x) {
                if capped, let key = boardKey(x), perBoard[key, default: 0] >= boardCap { continue }
                chosen.insert(i)
                if let key = boardKey(x) { perBoard[key, default: 0] += 1 }
                k += 1
            }
        }
        take(max(1, limit / 4)) { $0.pinned == true }
        take(max(1, limit / 3)) { $0.source == "canvas" }
        take(limit) { _ in true }
        take(limit, capped: false) { _ in true }
        return sorted.indices.filter(chosen.contains).map { sorted[$0] }
    }

    /// 고른 게시판 글의 본문·첨부를 채운다 (글마다 요청 1번)
    private static func fillBoardBodies(_ items: inout [AnnouncementOut]) async {
        let targets = items.indices.compactMap { i -> (Int, Int, Int, Int)? in
            let x = items[i]
            guard x.source == "learningx_board", let cid = x.courseId, let bid = x.boardId else { return nil }
            return (i, cid, bid, x.id)
        }
        guard !targets.isEmpty, let c = try? client() else { return }
        let details = await withTaskGroup(of: (Int, LXBoardPostDetail?).self) { group in
            for (i, cid, bid, pid) in targets {
                group.addTask { (i, try? await c.boardPost(courseId: cid, boardId: bid, postId: pid)) }
            }
            var r: [Int: LXBoardPostDetail] = [:]
            for await (i, d) in group { if let d { r[i] = d } }
            return r
        }
        for (i, d) in details {
            let atts = d.attachmentList.map(AttachmentOut.init)
            items[i].body = text(d.content)
            items[i].attachments = atts.isEmpty ? nil : atts
            items[i].linkedFiles = linkedOrNil(d.content, excluding: Set(atts.map(\.fileId)))
        }
    }

    /// 과목들의 게시판에서 최근 글 모으기 (각 게시판 첫 페이지). all 이 false 면 공지 게시판 글과 공지로 고정된 글만.
    private static func isDiscussionBoard(_ b: LXBoard) -> Bool {
        b.kind == "qna" || b.title.range(of: "q\\s*&\\s*a|질문|토론|discussion", options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func recentBoardPosts(_ c: LMSClient, courseIds: [Int], since: Date, all: Bool,
                                         includeDiscussion: Bool = false) async throws -> [LXBoardPostRef] {
        try requireLX(c)
        let perCourse = try await perCourse(courseIds) { cid -> [LXBoardPostRef] in
            let boards = try await c.boards(courseId: cid)
            var refs: [LXBoardPostRef] = []
            for b in boards where b.postCount > 0 && (b.latestPostAt ?? .distantFuture) >= since {
                guard let page = try? await c.boardPosts(courseId: cid, boardId: b.id) else { continue }
                let wholeBoard = b.isNoticeBoard || (all && (includeDiscussion || !isDiscussionBoard(b)))
                for p in page.items where (p.postedAt ?? .distantPast) >= since && (wholeBoard || p.isNotice == true) {
                    refs.append(LXBoardPostRef(courseId: cid, board: b, post: p))
                }
            }
            return refs
        }
        return perCourse.values.flatMap { $0 }
    }

    // MARK: - LearningX 게시판

    private static func requireLX(_ c: LMSClient) throws {
        guard let t = c.lxToken else { throw LMSError.noLXToken }
        if JWT.isExpired(t) { throw LMSError.lxExpired }
    }

    /// LearningX 세션이 만료됐으면 앱에 갱신을 부탁하고 한 번 더 시도
    private static func withLXRetry<T>(_ work: (LMSClient) async throws -> T) async throws -> T {
        do {
            return try await work(try client())
        } catch LMSError.lxExpired {
            invalidateLXToken()
            guard await renewViaApp() else { throw LMSError.lxExpired }
            return try await work(try client())
        }
    }

    /// 과목마다 병렬로 실행. 모든 과목이 실패하면 첫 오류를 던진다.
    private static func perCourse<T: Sendable>(_ ids: [Int], _ work: @escaping @Sendable (Int) async throws -> T) async throws -> [Int: T] {
        var out: [Int: T] = [:]
        var firstError: Error?
        await withTaskGroup(of: (Int, Result<T, Error>).self) { group in
            for id in ids {
                group.addTask {
                    do { return (id, .success(try await work(id))) } catch { return (id, .failure(error)) }
                }
            }
            for await (id, result) in group {
                switch result {
                case .success(let v): out[id] = v
                case .failure(let e): if firstError == nil { firstError = e }
                }
            }
        }
        if out.isEmpty, let firstError { throw firstError }
        return out
    }

    private static func listBoards(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        try requireLX(c)
        let names = await courseNames(c)
        let ids: [Int]
        if let cid = a.int("course_id") { ids = [cid] } else { ids = try await courses(c).map(\.id) }
        let result = try await perCourse(ids) { cid in try await c.boards(courseId: cid, cache: false) }
        struct Board: Encodable {
            let boardId: Int; let title: String; let type: String; let posts: Int; let unread: Int; let latestPostAt: Date?; let description: String?
        }
        struct CourseBoards: Encodable { let courseId: Int; let course: String; let unread: Int; let boards: [Board] }
        let rows = result.keys.sorted().compactMap { cid -> CourseBoards? in
            guard let list = result[cid], !list.isEmpty else { return nil }
            let boards = list.map {
                Board(boardId: $0.id, title: $0.title, type: $0.kind, posts: $0.postCount, unread: $0.unread, latestPostAt: $0.latestPostAt,
                      description: text($0.description))
            }
            return CourseBoards(courseId: cid, course: names[cid] ?? L("과목 {0}", cid), unread: list.reduce(0) { $0 + $1.unread }, boards: boards)
        }
        return try listing("courses", rows, extra: ["total_unread": String(rows.reduce(0) { $0 + $1.unread })])
    }

    private static func listBoardPosts(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        try requireLX(c)
        let cid = try a.requireInt("course_id"), bid = try a.requireInt("board_id")
        let page = max(a.int("page") ?? 1, 1)
        let field = a.string("search_in").flatMap(LXBoardSearchField.init(rawValue:)) ?? .title
        async let boardsReq = try? c.boards(courseId: cid)
        let data = try await c.boardPosts(courseId: cid, boardId: bid, page: page, keyword: a.string("query"), field: field,
                                          unreadOnly: a.bool("unread_only") ?? false, cache: false)
        let board = await boardsReq?.first { $0.id == bid }
        struct Post: Encodable {
            let postId: Int; let title: String; let author: String?; let postedAt: Date?; let unread: Bool
            let pinned: Bool?; let reply: Bool?; let secret: Bool?; let views: Int?; let comments: Int?; let attachments: Int?
        }
        let posts = data.items.map {
            Post(postId: $0.id, title: $0.title, author: $0.userName, postedAt: $0.postedAt, unread: $0.unread,
                 pinned: $0.isNotice == true ? true : nil, reply: ($0.depth ?? 0) > 0 ? true : nil, secret: $0.isSecret == true ? true : nil,
                 views: $0.viewCount, comments: $0.commentCount, attachments: $0.attachmentCount)
        }
        var extra = ["page": String(page), "last_page": String(data.lastPage)]
        if let board { extra["board"] = board.title; extra["board_type"] = board.kind }
        return try listing("posts", posts, extra: extra)
    }

    private static func getBoardPost(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        try requireLX(c)
        let cid = try a.requireInt("course_id"), bid = try a.requireInt("board_id"), pid = try a.requireInt("post_id")
        let d = try await c.boardPost(courseId: cid, boardId: bid, postId: pid)
        var marked = false
        if a.bool("mark_read") == true {
            try await c.markBoardPostRead(courseId: cid, boardId: bid, postId: pid)
            marked = true
        }
        final class CommentOut: Encodable {
            let author: String; let at: Date?; let body: String?; let replies: [CommentOut]?
            init(_ c: LXBoardComment) {
                author = c.author; at = c.createdAt
                body = c.deleted ? L("삭제된 댓글입니다.") : MCPTools.text(c.html)
                let r = c.replies.map(CommentOut.init)
                replies = r.isEmpty ? nil : r
            }
        }
        struct Out: Encodable {
            let postId: Int; let title: String; let author: String?; let postedAt: Date?; let pinned: Bool?; let views: Int?
            let body: String?; let attachments: [AttachmentOut]?; let linkedFiles: [LinkedFile]?; let comments: [CommentOut]?; let url: String?
            let markedRead: Bool; let note: String?
        }
        let atts = d.attachmentList.map(AttachmentOut.init)
        let linked = linkedOrNil(d.content, excluding: Set(atts.map(\.fileId)))
        let comments = d.commentList.map(CommentOut.init)
        return try json(Out(postId: d.id, title: d.title, author: d.userName, postedAt: d.postedAt, pinned: d.isNotice == true ? true : nil,
                            views: d.viewCount, body: text(d.content), attachments: atts.isEmpty ? nil : atts, linkedFiles: linked,
                            comments: comments.isEmpty ? nil : comments, url: d.postUrl, markedRead: marked,
                            note: atts.isEmpty && linked == nil ? nil : L("첨부파일은 download_file(저장) 또는 get_file_text(내용 읽기)에 file_id 와 course_id 를 넣어 쓸 수 있습니다.")))
    }

    private static func getAnnouncement(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), tid = try a.requireInt("announcement_id")
        let t: DiscussionTopic = try await c.get("/api/v1/courses/\(cid)/discussion_topics/\(tid)", cache: false)
        let names = await courseNames(c)
        let atts = t.attachments ?? []
        var out = AnnouncementOut(source: "canvas", id: t.id, courseId: cid, course: names[cid], title: t.title ?? "", author: t.authorName,
                                  postedAt: t.postedAt, unread: t.isUnread,
                                  attachments: atts.map(AttachmentOut.init), body: text(t.message), url: t.htmlUrl)
        out.linkedFiles = linkedOrNil(t.message, excluding: Set(atts.map(\.id)))
        return try json(out)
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
        return try listing("modules", out)
    }

    private static func getPage(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let path = a.string("page_url").map { "/api/v1/courses/\(cid)/pages/\($0)" } ?? "/api/v1/courses/\(cid)/front_page"
        let p: WikiPage = try await c.get(path, cache: false)
        struct Out: Encodable { let title: String?; let updatedAt: Date?; let url: String?; let body: String?; let linkedFiles: [LinkedFile]?; let note: String? }
        let linked = linkedOrNil(p.body)
        return try json(Out(title: p.title, updatedAt: p.updatedAt, url: p.htmlUrl, body: text(p.body), linkedFiles: linked,
                            note: linked == nil ? nil : linkedNote))
    }

    private static func getSyllabus(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let course: Course = try await c.get("/api/v1/courses/\(cid)", [.init(name: "include[]", value: "syllabus_body")], cache: false)
        struct Out: Encodable { let course: String; let syllabus: String; let linkedFiles: [LinkedFile]?; let note: String? }
        let linked = linkedOrNil(course.syllabusBody)
        return try json(Out(course: course.cleanName, syllabus: text(course.syllabusBody) ?? L("(강의계획서가 비어 있습니다)"),
                            linkedFiles: linked, note: linked == nil ? nil : linkedNote))
    }

    private static func listFiles(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        var query: [URLQueryItem] = [.init(name: "sort", value: "updated_at"), .init(name: "order", value: "desc")]
        if let s = a.string("query") { query.append(.init(name: "search_term", value: s)) }
        let q = query
        async let files: [CanvasFile] = c.getAll("/api/v1/courses/\(cid)/files", q)
        async let folders: [Folder] = (try? c.getAll("/api/v1/courses/\(cid)/folders")) ?? []
        let (fs, ds) = try await (files, folders)
        let folderNames = Dictionary(ds.map { ($0.id, ($0.fullName ?? $0.name ?? "").replacingOccurrences(of: "course files", with: L("파일"))) },
                                     uniquingKeysWith: { a, _ in a })
        struct Out: Encodable { let fileId: Int; let name: String; let folder: String?; let size: String; let updatedAt: Date?; let locked: Bool? }
        let out = fs.map { Out(fileId: $0.id, name: $0.name, folder: $0.folderId.flatMap { folderNames[$0] }, size: Fmt.bytes($0.size),
                               updatedAt: $0.updatedAt, locked: $0.lockedForUser == true ? true : nil) }
        return try listing("files", out)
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

    /// 최근에 읽은 파일 텍스트 (offset 으로 이어 읽을 때 다시 받지 않도록)
    private static let fileTextLock = NSLock()
    private static var fileTextCache: [(key: String, text: String)] = []

    private static func getFileText(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let fid = try a.requireInt("file_id")
        let offset = max(0, a.int("offset") ?? 0)
        let maxChars = min(max(a.int("max_chars") ?? 20_000, 1), 100_000)
        let file: CanvasFile = try await c.get("/api/v1/files/\(fid)", cache: false)
        if file.lockedForUser == true { throw MCPToolError(L("이 파일은 아직 열리지 않았거나 잠겨 있어 읽을 수 없습니다.")) }
        if let size = file.size, size > 60 * 1024 * 1024 {
            throw MCPToolError(L("파일이 너무 큽니다 ({0}). download_file 로 저장한 뒤 여세요.", Fmt.bytes(size)))
        }
        let key = "\(fid)|\(file.updatedAt?.timeIntervalSince1970 ?? 0)"
        var text = fileTextLock.withLock { fileTextCache.first { $0.key == key }?.text }
        if text == nil {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LMSView-text-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let ext = (file.name as NSString).pathExtension
            let tmp = dir.appendingPathComponent("file" + (ext.isEmpty ? "" : "." + ext))
            try await c.download(file, to: tmp)
            let extracted = try FileTextExtractor.extract(from: tmp, fileName: file.name)
            text = extracted
            fileTextLock.withLock {
                fileTextCache.removeAll { $0.key == key }
                fileTextCache.append((key, extracted))
                if fileTextCache.count > 5 { fileTextCache.removeFirst() }
            }
        }
        let all = text ?? ""
        let total = all.count
        let startIdx = all.index(all.startIndex, offsetBy: min(offset, total))
        let endIdx = all.index(startIdx, offsetBy: maxChars, limitedBy: all.endIndex) ?? all.endIndex
        let next = all.distance(from: all.startIndex, to: endIdx)
        struct Out: Encodable {
            let fileId: Int; let name: String; let size: String; let totalChars: Int; let offset: Int; let truncated: Bool
            let nextOffset: Int?; let text: String
        }
        return try json(Out(fileId: fid, name: file.name, size: Fmt.bytes(file.size), totalChars: total, offset: min(offset, total),
                            truncated: next < total, nextOffset: next < total ? next : nil, text: String(all[startIdx..<endIdx])))
    }

    private static func getGrades(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        guard let cid = a.int("course_id") else {
            return try listing("courses", try await courses(c).map(CourseOut.init))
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
        let lx = try await learningX(c, termId: a.int("term_id"), includeCatchAll: a.bool("include_default_term") ?? true)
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
            return try json(Out(course: lx.courseNames[cid] ?? L("과목 {0}", cid), attendanceRate: s.rate, attended: s.attended + s.excused,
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
            return CourseRow(courseId: cid, course: lx.courseNames[cid] ?? L("과목 {0}", cid), attendanceRate: s.rate,
                             attended: s.attended + s.excused, late: s.late, absent: s.absent, pending: s.pending)
        }
        let toWatch = all.filter(\.needsWatching).sorted { ($0.finalDeadline ?? .distantFuture) < ($1.finalDeadline ?? .distantFuture) }
        return try json(Out(term: lx.termName, overallRate: total.rate, attended: total.attended + total.excused, late: total.late,
                            absent: total.absent, lecturesToWatch: toWatch.map { lecture(c, $0) }, courses: rows))
    }

    private static func videoProgress(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), iid = try a.requireString("item_id")
        let data: JSONValue = try await c.lxGet("/courses/\(cid)/attendance_items/\(iid)", cache: false)
        guard data["item_content_type"]?.string == "commons" else { throw MCPToolError(L("동영상 콘텐츠가 아닙니다.")) }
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
            return Out(title: e.title, type: e.type == "assignment" ? L("과제 마감") : L("일정"), course: e.courseId.flatMap { names[$0] },
                       startAt: date, endAt: e.endAt, allDay: e.allDay, location: e.locationName, url: e.htmlUrl)
        }.sorted { ($0.startAt ?? .distantFuture) < ($1.startAt ?? .distantFuture) }
        return try listing("events", out)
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
        return try listing("conversations", Array(out))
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

    private static func videoItems(_ c: LMSClient, courseId: Int?, termId: Int? = nil, includeCatchAll: Bool = true) async throws -> (LXData, [Int: [AttendanceItem]]) {
        let lx = try await learningX(c, termId: termId, includeCatchAll: includeCatchAll)
        let ids: Set<Int> = courseId.map { [$0] } ?? Set(lx.courseNames.keys)
        let att = await attendance(c, courseIds: ids)
        return (lx, att.mapValues { items in
            items.filter { $0.isVideo && $0.status() != .upcoming }
                .sorted { ($0.week ?? 99, $0.lesson ?? 99) < ($1.week ?? 99, $1.lesson ?? 99) }
        })
    }

    private static func listLectureVideos(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let (lx, videos) = try await videoItems(c, courseId: a.int("course_id"), termId: a.int("term_id"),
                                                includeCatchAll: a.bool("include_default_term") ?? true)
        let query = a.string("query")
        struct Video: Encodable {
            let itemId: String; let title: String; let week: Int?; let lesson: Int?; let duration: String?; let size: String?
            let attendance: String; let savedFiles: [String]?; let downloading: String?
        }
        struct CourseVideos: Encodable { let courseId: Int; let course: String; let folder: String; let videos: [Video] }
        var out: [CourseVideos] = []
        for cid in videos.keys.sorted() {
            let name = lx.courseNames[cid] ?? L("과목 {0}", cid)
            let list = (videos[cid] ?? []).filter { item in query.map { item.title.localizedCaseInsensitiveContains($0) } ?? true }
            guard !list.isEmpty else { continue }
            let rows = await MainActor.run { () -> [Video] in
                let dl = VideoDownloads.shared
                return list.map { item in
                    let saved = dl.existingFiles(for: item, courseName: name).map(\.path)
                    var downloading: String?
                    if case .downloading(_, _, let r, let t)? = dl.job(for: item)?.state, t > 0 { downloading = "\(Int(Double(r) / Double(t) * 100))%" }
                    if case .resolving? = dl.job(for: item)?.state { downloading = L("준비 중") }
                    return Video(itemId: item.itemId, title: item.title, week: item.week, lesson: item.lesson,
                                 duration: item.duration.map { Fmt.duration(seconds: $0) }, size: item.fileSize.map { Fmt.bytes(Int($0)) },
                                 attendance: item.status().label, savedFiles: saved.isEmpty ? nil : saved, downloading: downloading)
                }
            }
            out.append(CourseVideos(courseId: cid, course: name, folder: VideoDownloads.folder(courseName: name).path, videos: rows))
        }
        return try listing("courses", out)
    }

    private static func downloadLectureVideo(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let (lx, videos) = try await videoItems(c, courseId: cid)
        let name = lx.courseNames[cid] ?? L("과목 {0}", cid)
        let all = videos[cid] ?? []
        guard !all.isEmpty else { throw MCPToolError(L("이 과목에는 받을 수 있는 강의 영상이 없습니다.")) }
        let wanted: [AttendanceItem]
        if a.bool("all") == true {
            wanted = all
        } else {
            let ids = (a.raw["item_ids"] as? [Any])?.compactMap { "\($0)" } ?? a.string("item_id").map { [$0] } ?? []
            guard !ids.isEmpty else { throw MCPToolError(L("item_ids 를 주거나 all=true 로 호출하세요.")) }
            wanted = all.filter { ids.contains($0.itemId) }
            let missing = Set(ids).subtracting(wanted.map(\.itemId))
            if !missing.isEmpty { throw MCPToolError(L("찾을 수 없는 item_id: {0} — list_lecture_videos 로 확인하세요.", missing.sorted().joined(separator: ", "))) }
        }
        struct Row: Encodable { let itemId: String; let title: String; let size: String?; let state: String; let path: String? }
        let (rows, queue) = await MainActor.run { () -> ([Row], [AttendanceItem]) in
            let dl = VideoDownloads.shared
            var rows: [Row] = []
            var queue: [AttendanceItem] = []
            for item in wanted {
                let size = item.fileSize.map { Fmt.bytes(Int($0)) }
                if let f = dl.existingFiles(for: item, courseName: name).first {
                    rows.append(Row(itemId: item.itemId, title: item.title, size: size, state: L("이미 저장됨"), path: f.path))
                } else {
                    queue.append(item)
                    rows.append(Row(itemId: item.itemId, title: item.title, size: size, state: L("다운로드 대기열에 추가"), path: nil))
                }
            }
            return (rows, queue)
        }
        var note = L("받을 영상이 모두 이미 저장되어 있습니다.")
        if !queue.isEmpty {
            if await delegateToApp(AppRequest(action: .downloadVideos, courseName: name, videos: queue)) {
                note = L("LMS View 앱이 백그라운드에서 하나씩 받습니다. 에이전트 앱을 닫아도 계속됩니다. get_video_downloads 로 진행 상황을 확인하세요.")
            } else {
                await MainActor.run { VideoDownloads.shared.enqueue(queue, courseName: name) }
                note = L("LMS View 앱에 연결하지 못해 이 MCP 서버가 직접 받습니다. MCP 클라이언트(에이전트 앱)를 종료하면 멈춥니다. get_video_downloads 로 확인하세요.")
            }
        }
        struct Out: Encodable { let course: String; let folder: String; let note: String; let items: [Row] }
        return try json(Out(course: name, folder: VideoDownloads.folder(courseName: name).path, note: note, items: rows))
    }

    // MARK: - 다운로드 (LMS View 앱에 맡김)

    /// 다운로드를 LMS View 앱에 맡긴다. 앱이 꺼져 있으면 창을 앞으로 가져오지 않고 실행한다. 실패하면 false.
    private static func delegateToApp(_ request: AppRequest) async -> Bool {
        (try? await AppBridge.send(request, activate: false)) != nil
    }

    /// 앱이 남긴 다운로드 상태 + 이 프로세스에서 직접 받은 것 (앱이 꺼져 있으면 진행 중이던 항목은 중단됨으로)
    private static func downloadStatus() async -> (status: DownloadStatus, appRunning: Bool) {
        let (local, running) = await MainActor.run { (DownloadStatus.snapshot(), AppBridge.runningApp != nil) }
        var merged = local
        if let app = DownloadStatus.read() {
            merged.videos = app.videos + local.videos
            merged.files = app.files + local.files
            if !running {
                merged.videos = app.videos.map { v in
                    guard v.state == "resolving" || v.state == "downloading" else { return v }
                    return DownloadStatus.Video(id: v.id, title: v.title, course: v.course, state: "interrupted", percent: v.percent,
                                                received: v.received, total: v.total, part: v.part, parts: v.parts, files: nil, error: nil)
                } + local.videos
                merged.files = app.files.map { f in
                    var f = f
                    if !f.finished { f.finished = true; f.cancelled = true; f.current = nil }
                    return f
                } + local.files
            }
        }
        return (merged, running)
    }

    private static func stateLabel(_ code: String) -> String {
        switch code {
        case "resolving": return L("준비 중")
        case "downloading": return L("다운로드 중")
        case "done": return L("완료")
        case "failed": return L("실패")
        case "cancelled": return L("취소됨")
        case "interrupted": return L("중단됨 (LMS View 앱이 종료됨)")
        default: return code
        }
    }

    private static func videoDownloads() async throws -> String {
        let (status, running) = await downloadStatus()
        struct Row: Encodable {
            let title: String; let course: String; let state: String; let stateCode: String; let progress: String?
            let files: [String]?; let error: String?; let reason: String?; let lmsUrl: String?
        }
        let rows = status.videos.map { v -> Row in
            var progress: String?
            if v.state == "downloading" {
                progress = [v.percent.map { "\($0)%" },
                            v.received.flatMap { r in v.total.map { "\(Fmt.bytes(Int(r))) / \(Fmt.bytes(Int($0)))" } },
                            (v.parts ?? 1) > 1 ? L("파트 {0}/{1}", v.part ?? 1, v.parts ?? 1) : nil].compactMap { $0 }.joined(separator: " · ")
            }
            return Row(title: v.title, course: v.course, state: stateLabel(v.state), stateCode: v.state, progress: progress,
                       files: v.files, error: v.error, reason: v.reason, lmsUrl: v.lmsURL)
        }
        var extra = ["app_running": running ? "true" : "false"]
        if rows.isEmpty {
            extra["note"] = L("진행 중이거나 최근에 받은 영상이 없습니다. 이미 저장된 영상은 list_lecture_videos 의 saved_files 로 확인하세요.")
        } else if rows.contains(where: { $0.stateCode == "failed" }) {
            extra["note"] = L("실패한 영상은 reason 을 보고 안내하세요. not_commons_video·unsupported_format·no_media_url 은 다시 시도해도 같으므로 lms_url 로 LMS 에서 열도록 안내하고, network_*·http_5xx 만 다시 시도할 만합니다.")
        }
        return try listing("downloads", rows, extra: extra)
    }

    private static func openLectureVideo(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id"), iid = try a.requireString("item_id")
        let (lx, videos) = try await videoItems(c, courseId: cid)
        guard let item = videos[cid]?.first(where: { $0.itemId == iid }) else {
            throw MCPToolError(L("영상을 찾을 수 없습니다. list_lecture_videos 의 item_id 를 확인하세요."))
        }
        let name = lx.courseNames[cid] ?? L("과목 {0}", cid)
        let mode = a.string("mode") ?? "app"
        let files = await MainActor.run { VideoDownloads.shared.existingFiles(for: item, courseName: name) }
        let url = lectureURL(c, courseId: String(cid), moduleItemId: item.moduleItemId)
        switch mode {
        case "file":
            guard let f = files.first else { throw MCPToolError(L("저장된 파일이 없습니다. download_lecture_video 로 먼저 받으세요.")) }
            await MainActor.run { _ = NSWorkspace.shared.open(f) }
            return try json(["opened": f.path, "mode": "file", "note": L("저장된 파일 재생은 출석에 반영되지 않습니다.")])
        case "lms":
            if let u = URL(string: url) { await MainActor.run { _ = NSWorkspace.shared.open(u) } }
            return try json(["opened": url, "mode": "lms", "note": L("기본 브라우저에서 LMS 공식 플레이어로 열었습니다. 브라우저에 LMS 로그인이 되어 있어야 하며, 시청하면 진도·출석이 기록됩니다.")])
        case "app_speed":
            let target: VideoTarget
            if !files.isEmpty {
                target = VideoTarget(title: item.title, urls: files, referer: nil)
            } else {
                do {
                    let media = try await VideoService.resolve(item)
                    target = VideoTarget(title: item.title, urls: media.urls, referer: media.referer)
                } catch let e as VideoError {
                    throw MCPToolError(L("{0} (reason: {1}, LMS: {2})", e.localizedDescription, e.reason, url))
                }
            }
            let result = try await AppBridge.send(AppRequest(action: .video, video: target))
            return try json(["result": result, "mode": "app_speed",
                             "note": L("앱의 배속 플레이어 창으로 열었습니다 (0.75~2배속). 출석에는 반영되지 않습니다.")])
        default:
            guard let u = URL(string: url) else { throw MCPToolError(L("강의 주소를 만들지 못했습니다.")) }
            let result = try await AppBridge.send(AppRequest(action: .lecture,
                                                             lecture: LectureTarget(title: item.title, url: u, courseId: cid, itemId: item.itemId)))
            return try json(["result": result, "mode": "app",
                             "note": L("LMS View 앱 안의 공식 플레이어 창으로 열었습니다. 시청하면 진도·출석이 기록됩니다.")])
        }
    }

    // MARK: - 학기

    private static func listTerms(_ c: LMSClient) async throws -> String {
        let terms = try await lxTerms(c)
        let current = (terms.first { $0.id == selectedTermId } ?? terms.first { $0.isDefault == true } ?? terms.first)?.id
        struct T: Encodable { let termId: Int; let name: String?; let isDefault: Bool; let selected: Bool }
        return try listing("terms", terms.map { T(termId: $0.id, name: $0.name, isDefault: $0.isDefault == true, selected: $0.id == current) })
    }

    private static func selectTerm(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let id = try a.requireInt("term_id")
        let terms = try await lxTerms(c)
        guard let t = terms.first(where: { $0.id == id }) else { throw MCPToolError(L("없는 학기 ID 입니다. list_learningx_terms 로 확인하세요.")) }
        selectedTermId = id
        return try json(["selected": t.name ?? String(id), "note": L("이 대화에서 LearningX 할 일·출석·영상 도구가 이 학기를 씁니다.")])
    }

    // MARK: - 퀴즈

    private struct QuizOut: Encodable {
        let quizId: Int; let title: String?; let dueAt: Date?; let remaining: String?; let unlockAt: Date?; let lockAt: Date?
        let questionCount: Int?; let timeLimitMinutes: Int?; let allowedAttempts: String?; let points: Double?; let locked: Bool?; let url: String?
        init(_ q: Quiz) {
            quizId = q.id; title = q.title; dueAt = q.dueAt; unlockAt = q.unlockAt; lockAt = q.lockAt
            remaining = (q.dueAt ?? .distantPast) > Date() ? q.dueAt.map { Fmt.dday($0) } : nil
            questionCount = q.questionCount; timeLimitMinutes = q.timeLimit; points = q.pointsPossible
            allowedAttempts = q.allowedAttempts.map { $0 < 0 ? L("무제한") : L("{0}회", $0) }
            locked = q.lockedForUser == true ? true : nil; url = q.htmlUrl
        }
    }

    private static func listQuizzes(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let list: [Quiz] = try await c.getAll("/api/v1/courses/\(cid)/quizzes")
        let out = list.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }.map(QuizOut.init)
        return try listing("quizzes", out)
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
        struct Out: Encodable { let quiz: QuizOut; let quizType: String?; let description: String?; let linkedFiles: [LinkedFile]?; let myAttempts: [Attempt]? }
        return try json(Out(quiz: QuizOut(q), quizType: q.quizType, description: text(q.description), linkedFiles: linkedOrNil(q.description),
                            myAttempts: attempts))
    }

    // MARK: - 토론

    private static func listDiscussions(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let list: [DiscussionTopic] = try await c.getAll("/api/v1/courses/\(cid)/discussion_topics")
        struct Out: Encodable { let topicId: Int; let title: String?; let author: String; let postedAt: Date?; let lastReplyAt: Date?; let replies: Int?; let unread: Int?; let url: String? }
        let out = list.map { Out(topicId: $0.id, title: $0.title, author: $0.authorName, postedAt: $0.postedAt, lastReplyAt: $0.lastReplyAt,
                                 replies: $0.discussionSubentryCount, unread: ($0.unreadCount ?? 0) > 0 ? $0.unreadCount : nil, url: $0.htmlUrl) }
        return try listing("discussions", out)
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
        struct Out: Encodable {
            let title: String?; let author: String; let postedAt: Date?; let message: String?; let attachments: [AttachmentOut]?
            let linkedFiles: [LinkedFile]?; let entries: [Box]; let url: String?
        }
        return try json(Out(title: t.title, author: t.authorName, postedAt: t.postedAt, message: text(t.message),
                            attachments: t.attachments.flatMap { $0.isEmpty ? nil : $0.map(AttachmentOut.init) },
                            linkedFiles: linkedOrNil(t.message, excluding: Set((t.attachments ?? []).map(\.id))),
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
        return try listing("pages", out)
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
                            note: L("채점된 과제만으로 계산합니다. what_if 에 과제 ID와 가정 점수를 넣으면 whatIfTotal 이 계산됩니다. 최저점 제외 같은 규칙은 반영하지 않습니다.")))
    }

    // MARK: - 과목 파일 전체 다운로드

    private static func downloadCourseFiles(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let cid = try a.requireInt("course_id")
        let (status, _) = await downloadStatus()
        if status.files.contains(where: { $0.courseId == cid && !$0.finished }) {
            return try json(["note": L("이 과목 파일을 이미 받는 중입니다. get_file_downloads 로 확인하세요.")])
        }
        let name = (await courseNames(c))[cid] ?? L("과목 {0}", cid)
        async let filesReq: [CanvasFile] = c.getAll("/api/v1/courses/\(cid)/files")
        async let foldersReq: [Folder] = (try? c.getAll("/api/v1/courses/\(cid)/folders")) ?? []
        let (allFiles, folders) = try await (filesReq, foldersReq)
        let folderNames = Dictionary(folders.map { ($0.id, $0.fullName ?? $0.name ?? "") }, uniquingKeysWith: { a, _ in a })
        let query = a.string("query")
        let targets = allFiles
            .filter { file in file.lockedForUser != true && (query.map { file.name.localizedCaseInsensitiveContains($0) } ?? true) }
            .map { FileDownloadTarget(file: $0, folderPath: $0.folderId.flatMap { folderNames[$0] }) }
        guard !targets.isEmpty else { throw MCPToolError(L("받을 파일이 없습니다.")) }
        let total = targets.reduce(0) { $0 + ($1.file.size ?? 0) }
        let note: String
        if await delegateToApp(AppRequest(action: .downloadFiles, courseId: cid, courseName: name, files: targets)) {
            note = L("LMS View 앱이 백그라운드에서 하나씩 받습니다. 에이전트 앱을 닫아도 계속됩니다. get_file_downloads 로 진행 상황을 확인하세요.")
        } else {
            await MainActor.run { CourseFileDownloads.shared.start(courseId: cid, course: name, targets: targets) }
            note = L("LMS View 앱에 연결하지 못해 이 MCP 서버가 직접 받습니다. MCP 클라이언트(에이전트 앱)를 종료하면 멈춥니다. get_file_downloads 로 확인하세요.")
        }
        struct Out: Encodable { let course: String; let folder: String; let files: Int; let totalSize: String; let note: String }
        return try json(Out(course: name, folder: CourseFileDownloads.rootFolder(course: name).path, files: targets.count,
                            totalSize: Fmt.bytes(total), note: note))
    }

    private static func fileDownloads() async throws -> String {
        let (status, running) = await downloadStatus()
        var extra = ["app_running": running ? "true" : "false"]
        if status.files.isEmpty { extra["note"] = L("진행 중이거나 최근에 받은 파일 다운로드가 없습니다.") }
        return try listing("downloads", status.files, extra: extra)
    }

    // MARK: - 다운로드 취소

    private static func cancelVideoDownload(_ a: MCPArgs) async throws -> String {
        let all = a.bool("all") == true
        let cid = a.int("course_id"), iid = a.string("item_id")
        guard all || cid != nil else { throw MCPToolError(L("course_id(와 item_id)를 주거나 all=true 로 호출하세요.")) }
        let (status, running) = await downloadStatus()
        let activeVideos = status.videos.filter { $0.state == "resolving" || $0.state == "downloading" }
        let activeFiles = status.files.filter { !$0.finished }
        var cancelled: [String] = []
        var request = AppRequest(action: .cancelDownloads)
        if all {
            request.cancelAll = true
            cancelled = activeVideos.map(\.title) + activeFiles.map { L("{0} 파일", $0.course) }
        } else if let cid, let iid {
            let id = "\(cid)_\(iid)"
            request.cancelIds = [id]
            cancelled = activeVideos.filter { $0.id == id }.map(\.title)
        } else if let cid {
            request.courseId = cid
            cancelled = activeFiles.filter { $0.courseId == cid }.map { L("{0} 파일", $0.course) }
        }
        if running { _ = await delegateToApp(request) }
        let sent = request
        await MainActor.run {
            let videos = VideoDownloads.shared, files = CourseFileDownloads.shared
            if all {
                videos.orderedJobs.filter { $0.state.isActive }.forEach { videos.cancel($0.id) }
                files.cancelAll()
            } else {
                sent.cancelIds?.forEach { videos.cancel($0) }
                if let cid = sent.courseId { files.cancel(cid) }
            }
        }
        let note = cancelled.isEmpty ? L("진행 중인 해당 다운로드가 없습니다.") : L("취소했습니다. 대기 중이던 다음 항목들도 함께 멈춥니다.")
        return try listing("cancelled", cancelled, extra: ["note": note])
    }

    // MARK: - 캘린더 내보내기

    private static func exportCalendar(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let mode = a.string("mode") ?? "ics"
        if mode == "subscribe" || mode == "feed_url" {
            let p: UserProfile = try await c.get("/api/v1/users/self/profile", cache: false)
            guard let ics = p.calendar?.ics, var comps = URLComponents(string: ics) else {
                throw MCPToolError(L("LMS 가 캘린더 피드 주소를 주지 않았습니다."))
            }
            comps.scheme = "webcal"
            let webcal = comps.url?.absoluteString ?? ics
            if mode == "subscribe", let u = URL(string: webcal) {
                await MainActor.run { _ = NSWorkspace.shared.open(u) }
                return try json(["opened": webcal, "note": L("Apple 캘린더 구독 창을 열었습니다. 사용자가 [구독]을 누르면 LMS 일정이 자동으로 동기화됩니다.")])
            }
            return try json(["feed_url": ics, "webcal_url": webcal, "note": L("이 주소를 캘린더 앱에 구독으로 추가하면 LMS 일정이 자동으로 동기화됩니다. 개인 주소이니 공유하지 마세요.")])
        }
        let (items, _) = try await deadlineItems(c, days: Double(a.int("days") ?? 60), termId: nil)
        let deadlineItems = items.map { d -> DeadlineItem in
            let source: DeadlineItem.Source
            switch (d.source, d.type) {
            case ("learningx", "video"): source = .learningX(.video)
            case ("learningx", "quiz"): source = .learningX(.quiz)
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
                         "note": L("파일을 열면 캘린더 앱에 마감 일정이 추가됩니다. (각 일정 1시간 전 알림 포함)")])
    }

    // MARK: - 앱 설정

    private static var settingSpecs: [(key: String, type: String, description: String)] { [
        ("refreshMinutes", "int", L("자동 새로고침 주기(분). 0 = 끄기")),
        ("notifyLX24h", "bool", L("24시간 이내 마감 항목 알림 (항목당 1회)")),
        ("notifyReminders", "bool", L("마감 전 예약 알림 사용")),
        ("reminderLeadHours", "string", L("예약 알림 시점(시간, 쉼표 구분). 예: \"72,24,1,0.5\"")),
        ("notifyAnnouncements", "bool", L("새 공지 알림")),
        ("notifyGrades", "bool", L("새 성적 알림")),
        ("notifyAttendance", "bool", L("지각·결석 처리 알림")),
        ("showMenuBar", "bool", L("메뉴 막대 위젯 표시")),
        ("showPastCourses", "bool", L("지난 학기 과목도 표시")),
        ("downloadFolder", "string", L("다운로드 폴더 경로. 빈 문자열 = 기본(~/Downloads/LearningX)"))
    ] }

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
        return try listing("settings", out, extra: ["download_folder_effective": FileLocations.downloadsRoot.path])
    }

    private static func updateSettings(_ a: MCPArgs) throws -> String {
        guard let changes = a.raw["settings"] as? [String: Any], !changes.isEmpty else {
            throw MCPToolError(L("settings 에 바꿀 항목을 넣어 주세요. 예: {\"notifyGrades\": false}"))
        }
        let d = UserDefaults.standard
        var applied: [String] = []
        for (key, raw) in changes {
            guard let spec = settingSpecs.first(where: { $0.key == key }) else {
                throw MCPToolError(L("알 수 없는 설정: {0}. get_settings 로 항목을 확인하세요.", key))
            }
            switch spec.type {
            case "bool":
                let v: Bool? = (raw as? Bool) ?? (raw as? String).map { ["true", "1", "yes"].contains($0.lowercased()) }
                guard let v else { throw MCPToolError(L("{0} 는 true/false 여야 합니다.", key)) }
                d.set(v, forKey: key); applied.append("\(key)=\(v)")
            case "int":
                let v: Int? = (raw as? NSNumber)?.intValue ?? (raw as? String).flatMap(Int.init)
                guard let v, v >= 0 else { throw MCPToolError(L("{0} 는 0 이상의 정수여야 합니다.", key)) }
                d.set(v, forKey: key); applied.append("\(key)=\(v)")
            default:
                let v = (raw as? String) ?? "\(raw)"
                if key == "reminderLeadHours",
                   v.split(separator: ",").contains(where: { Double($0.trimmingCharacters(in: .whitespaces)) == nil }) {
                    throw MCPToolError(L("reminderLeadHours 는 \"24,1\" 처럼 숫자를 쉼표로 구분해야 합니다."))
                }
                d.set(v, forKey: key); applied.append("\(key)=\(v)")
            }
        }
        d.synchronize()
        return try json(["applied": applied, "note": [L("앱에 저장했습니다. 알림 예약과 자동 새로고침 주기는 앱의 다음 새로고침부터 적용됩니다.")]])
    }

    // MARK: - 앱 제어

    private static let tabNames: [String: String] = [
        "overview": "개요", "announcements": "공지", "boards": "게시판", "assignments": "과제", "modules": "모듈", "attendance": "출석",
        "files": "파일", "quizzes": "퀴즈", "discussions": "토론", "pages": "페이지", "grades": "성적"
    ]

    private static func openInApp(_ a: MCPArgs) async throws -> String {
        let screen = try a.requireString("screen")
        if screen == "course", a.int("course_id") == nil { throw MCPToolError(L("screen=course 에는 course_id 가 필요합니다.")) }
        let request = AppRequest(action: .show, screen: screen, courseId: a.int("course_id"), tab: a.string("tab").flatMap { tabNames[$0] })
        let result = try await AppBridge.send(request)
        return try json(["result": result, "screen": screen])
    }

    private static func openLogin() async throws -> String {
        let result = try await AppBridge.send(AppRequest(action: .lxLogin))
        invalidateLXToken()
        return try json(["result": result,
                         "note": L("앱에 LMS 로그인 창을 띄웠습니다. 사용자가 로그인을 마치면 1분 안에 MCP 도구들도 새 세션을 씁니다.")])
    }

    private static func search(_ c: LMSClient, _ a: MCPArgs) async throws -> String {
        let query = try a.requireString("query")
        guard let matcher = QueryMatcher(query) else { throw MCPToolError(L("검색어가 비어 있습니다.")) }
        let terms = matcher.serverTerms
        let list = try await courses(c)
        let targets = a.int("course_id").map { id in list.filter { $0.id == id } } ?? list
        struct Hit: Encodable {
            let type: String; let course: String; let courseId: Int; let title: String; let id: Int?; let date: Date?; let url: String?
            var boardId: Int? = nil
        }
        let lxReady = c.lxToken.map { !JWT.isExpired($0) } ?? false
        let since = Date().addingTimeInterval(-180 * 86_400)
        var hits: [Hit] = []
        await withTaskGroup(of: [Hit].self) { group in
            for course in targets {
                group.addTask {
                    var out: [Hit] = []
                    if let asg: [Assignment] = try? await c.getAll("/api/v1/courses/\(course.id)/assignments") {
                        out += asg.filter { matcher.matches($0.name) }.map {
                            Hit(type: L("과제"), course: course.cleanName, courseId: course.id, title: $0.title, id: $0.id, date: $0.dueAt, url: $0.htmlUrl)
                        }
                    }
                    if let anns: [DiscussionTopic] = try? await c.getAll("/api/v1/courses/\(course.id)/discussion_topics",
                                                                        [.init(name: "only_announcements", value: "true")]) {
                        out += anns.filter { ($0.postedAt ?? .distantPast) > since && matcher.matches($0.title, text($0.message)) }.map {
                            Hit(type: L("공지"), course: course.cleanName, courseId: course.id, title: $0.title ?? "", id: $0.id, date: $0.postedAt, url: $0.htmlUrl)
                        }
                    }
                    if lxReady, let boards = try? await c.boards(courseId: course.id) {
                        for b in boards where b.postCount > 0 {
                            // 서버는 단어 하나씩 찾으므로 단어마다 제목·본문으로 찾은 뒤 전체 조건으로 다시 거른다
                            var found: [Int: LXBoardPost] = [:]
                            for term in terms {
                                for field in [LXBoardSearchField.title, .content] {
                                    guard let page = try? await c.boardPosts(courseId: course.id, boardId: b.id, keyword: term, field: field) else { continue }
                                    for p in page.items { found[p.id] = p }
                                }
                            }
                            let singleWord = matcher.groups.allSatisfy { $0.count == 1 }
                            out += found.values.filter { singleWord || matcher.matches($0.title) }.map {
                                Hit(type: L("게시판 글 ({0})", b.title), course: course.cleanName, courseId: course.id, title: $0.title,
                                    id: $0.id, date: $0.postedAt, url: nil, boardId: b.id)
                            }
                        }
                    }
                    var files: [Int: CanvasFile] = [:]
                    for term in terms where term.count >= 2 {
                        let part: [CanvasFile] = (try? await c.getAll("/api/v1/courses/\(course.id)/files",
                                                                      [.init(name: "search_term", value: term)])) ?? []
                        for f in part where matcher.matches(f.name) { files[f.id] = f }
                    }
                    out += files.values.map {
                        Hit(type: L("파일"), course: course.cleanName, courseId: course.id, title: $0.name, id: $0.id, date: $0.updatedAt, url: nil)
                    }
                    if let mods: [CourseModule] = try? await c.getAll("/api/v1/courses/\(course.id)/modules",
                                                                     [.init(name: "include[]", value: "items")]) {
                        for m in mods {
                            out += (m.items ?? []).filter { matcher.matches($0.title) }.map {
                                Hit(type: L("모듈 항목({0})", $0.type ?? ""), course: course.cleanName, courseId: course.id, title: $0.title ?? "",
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
        return try listing("results", hits, extra: lxReady ? [:] : ["note": L("LearningX 세션이 없어 게시판 글은 검색하지 않았습니다.")])
    }
}
