import Foundation

// MARK: - LearningX 게시판 (/learningx/api/v1/learningx_board)
//
// 과목 메뉴의 "게시판"은 Canvas 기본 공지·토론이 아니라 LearningX 외부 도구다.
// 많은 과목이 Canvas 공지 메뉴를 숨기고 이 게시판에 공지를 올린다.
// LearningX 세션 토큰(xn_api_token)으로 읽는다. 글 상세를 GET 으로 읽어도 읽음 처리되지 않으며,
// 웹 화면처럼 읽음으로 표시하려면 view_count 를 따로 POST 한다.

struct LXBoard: Codable, Identifiable, Hashable {
    let id: Int
    let title: String
    let type: String?
    let description: String?
    let position: Int?
    let totalPostCount: Int?
    let unreadPostCount: Int?
    let latestPostCreatedAt: String?
    let useComment: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, type, description, position
        case totalPostCount = "total_post_count"
        case unreadPostCount = "unread_post_count"
        case latestPostCreatedAt = "latest_post_created_at"
        case useComment = "use_comment"
    }

    var latestPostAt: Date? { LXDate.parse(latestPostCreatedAt) }
    var unread: Int { unreadPostCount ?? 0 }
    var postCount: Int { totalPostCount ?? 0 }
    /// 게시판 종류 (notice / qna / normal 등 API 값 그대로)
    var kind: String { type ?? "normal" }
    var isNoticeBoard: Bool { kind == "notice" }
}

struct LXBoardPost: Codable, Identifiable, Hashable {
    let id: Int
    let idx: Int?
    let depth: Int?
    let userName: String?
    let title: String
    let isNotice: Bool?
    let isSecret: Bool?
    let viewCount: Int?
    let userViewCount: Int?
    let attachmentCount: Int?
    let commentCount: Int?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, idx, depth, title
        case userName = "user_name"
        case isNotice = "is_notice"
        case isSecret = "is_secret"
        case viewCount = "view_count"
        case userViewCount = "user_view_count"
        case attachmentCount = "attachment_count"
        case commentCount = "comment_count"
        case createdAt = "created_at"
    }

    var postedAt: Date? { LXDate.parse(createdAt) }
    /// 내가 한 번도 열어 보지 않은 글
    var unread: Bool { (userViewCount ?? 0) == 0 }
}

struct LXBoardPostPage: Codable {
    let items: [LXBoardPost]
    let pagination: Pagination?

    struct Pagination: Codable {
        let total: Int?
        let currentPage: Int?
        let lastPage: Int?

        enum CodingKeys: String, CodingKey {
            case total
            case currentPage = "current_page"
            case lastPage = "last_page"
        }
    }

    var lastPage: Int { max(pagination?.lastPage ?? 1, 1) }
}

struct LXBoardAttachment: Codable, Hashable {
    let id: Int
    let filename: String?
    let filesize: Int?
    let url: String?
    let canvasFileId: Int?

    enum CodingKeys: String, CodingKey {
        case id, filename, filesize, url
        case canvasFileId = "canvas_file_id"
    }

    /// 앱의 첨부파일 목록·저장 기능에 그대로 쓰도록 Canvas 첨부 형태로
    var asAttachment: Attachment {
        Attachment(id: canvasFileId ?? id, displayName: filename, filename: filename, url: url, size: filesize, contentType: nil)
    }
}

struct LXBoardComment: Hashable {
    let author: String
    let html: String
    let createdAt: Date?
    let deleted: Bool
    let replies: [LXBoardComment]

    init?(_ v: JSONValue) {
        guard case .object = v else { return nil }
        author = v["nickname"]?.string ?? v["user_name"]?.string ?? "?"
        html = v["content"]?.string ?? ""
        createdAt = LXDate.parse(v["created_at"]?.string)
        deleted = v["is_deleted"]?.bool ?? false
        if case .array(let list)? = v["children"] { replies = list.compactMap(LXBoardComment.init) } else { replies = [] }
    }
}

struct LXBoardPostDetail: Codable {
    let id: Int
    let title: String
    let content: String?
    let userName: String?
    let isNotice: Bool?
    let isSecret: Bool?
    let viewCount: Int?
    let commentCount: Int?
    let createdAt: String?
    let updatedAt: String?
    let postUrl: String?
    let attachments: [LXBoardAttachment]?
    let comments: [JSONValue]?

    enum CodingKeys: String, CodingKey {
        case id, title, content, attachments, comments
        case userName = "user_name"
        case isNotice = "is_notice"
        case isSecret = "is_secret"
        case viewCount = "view_count"
        case commentCount = "comment_count"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case postUrl = "post_url"
    }

    var postedAt: Date? { LXDate.parse(createdAt) }
    var commentList: [LXBoardComment] { (comments ?? []).compactMap(LXBoardComment.init) }
    var attachmentList: [Attachment] { (attachments ?? []).map(\.asAttachment) }

    /// 본문 아래에 댓글을 붙인 HTML (앱 화면용)
    var htmlWithComments: String {
        let list = commentList
        guard !list.isEmpty else { return content ?? "" }
        func render(_ c: LXBoardComment, level: Int) -> String {
            let body = c.deleted ? "<em>\(L("삭제된 댓글입니다."))</em>" : c.html
            let date = c.createdAt.map { Fmt.date($0) } ?? ""
            let replies = c.replies.map { render($0, level: level + 1) }.joined()
            return "<div style=\"margin:8px 0 8px \(level * 18)px;padding-left:10px;border-left:2px solid #8884\">"
                + "<div style=\"font-size:12px;opacity:.7\">\(c.author.htmlEscaped) · \(date)</div>\(body)</div>\(replies)"
        }
        return (content ?? "") + "<hr><h4>\(L("댓글 {0}", list.count))</h4>" + list.map { render($0, level: 0) }.joined()
    }
}

/// 게시판 글 하나를 가리키는 값 (여러 과목·게시판의 글을 한 목록으로 모을 때)
struct LXBoardPostRef: Identifiable, Hashable {
    let courseId: Int
    let board: LXBoard
    let post: LXBoardPost
    var id: String { "\(courseId).\(board.id).\(post.id)" }
}

enum LXDate {
    /// "2026-12-07T15:27:23.000000Z" 처럼 소수점 6자리 초가 붙은 값도 읽는다.
    static func parse(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        let trimmed = s.replacingOccurrences(of: "\\.\\d+", with: "", options: .regularExpression)
        return Fmt.parseLooseDate(trimmed) ?? Fmt.parseLooseDate(s)
    }
}

/// 글 검색 대상 (LearningX 게시판 API 의 filter 값)
enum LXBoardSearchField: String, CaseIterable {
    case title, content, writer
}

extension LMSClient {
    private static func boardPath(_ courseId: Int) -> String { "/learningx_board/courses/\(courseId)/boards" }

    func boards(courseId: Int, cache: Bool = true) async throws -> [LXBoard] {
        let list: [LXBoard] = try await lxGet(Self.boardPath(courseId), cache: cache)
        return list.sorted { ($0.position ?? 0) < ($1.position ?? 0) }
    }

    /// 글 목록 한 페이지 (서버가 정한 크기, 보통 20개). 공지로 고정된 글이 앞에 온다.
    func boardPosts(courseId: Int, boardId: Int, page: Int = 1, keyword: String? = nil,
                    field: LXBoardSearchField = .title, unreadOnly: Bool = false, cache: Bool = true) async throws -> LXBoardPostPage {
        var q: [URLQueryItem] = [.init(name: "page", value: String(max(page, 1)))]
        if let keyword, !keyword.isEmpty {
            q += [.init(name: "filter", value: field.rawValue), .init(name: "keyword", value: keyword)]
        }
        if unreadOnly { q.append(.init(name: "unread", value: "1")) }
        return try await lxGet("\(Self.boardPath(courseId))/\(boardId)/posts", q, cache: cache)
    }

    func boardPost(courseId: Int, boardId: Int, postId: Int) async throws -> LXBoardPostDetail {
        try await lxGet("\(Self.boardPath(courseId))/\(boardId)/posts/\(postId)", cache: false)
    }

    /// 웹 화면에서 글을 열 때처럼 조회수를 올리고 읽음으로 표시한다.
    func markBoardPostRead(courseId: Int, boardId: Int, postId: Int) async throws {
        try await lxPost("\(Self.boardPath(courseId))/\(boardId)/posts/\(postId)/view_count")
    }

    /// 과목의 게시판 화면 주소 (게시판 외부 도구 탭을 찾지 못하면 과목 홈)
    func boardWebURL(courseId: Int) async -> URL {
        struct Tab: Codable { let id: String; let label: String?; let type: String? }
        if let tabs: [Tab] = try? await get("/api/v1/courses/\(courseId)/tabs"),
           let tab = tabs.first(where: { $0.type == "external" && Self.isBoardLabel($0.label) }),
           let toolId = tab.id.split(separator: "_").last {
            return webURL("/courses/\(courseId)/external_tools/\(toolId)")
        }
        return webURL("/courses/\(courseId)")
    }

    private static func isBoardLabel(_ label: String?) -> Bool {
        guard let l = label?.lowercased() else { return false }
        return l.contains("게시판") || l.contains("board") || l.contains("掲示板") || l.contains("公告板")
    }
}
