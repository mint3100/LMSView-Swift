import Foundation

// MARK: - Canvas REST API 모델
// Canvas 응답은 snake_case 이므로 convertFromSnakeCase 디코더로 읽는다.
// 오프라인 캐시는 같은 구조체를 기본 키(camelCase)로 다시 저장/로드한다.

struct CalendarLink: Codable, Hashable {
    let ics: String?
}

struct UserProfile: Codable, Hashable {
    let id: Int
    let name: String?
    let shortName: String?
    let primaryEmail: String?
    let loginId: String?
    let avatarUrl: String?
    let calendar: CalendarLink?
}

struct Term: Codable, Hashable {
    let id: Int?
    let name: String?
    let startAt: Date?
    let endAt: Date?
}

struct Teacher: Codable, Hashable {
    let id: Int?
    let displayName: String?
}

struct Enrollment: Codable, Hashable {
    let type: String?
    let role: String?
    let enrollmentState: String?
    let computedCurrentScore: Double?
    let computedCurrentGrade: String?
    let computedFinalScore: Double?
    let computedFinalGrade: String?
}

struct Course: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let courseCode: String?
    let workflowState: String?
    let term: Term?
    let teachers: [Teacher]?
    let enrollments: [Enrollment]?
    let imageDownloadUrl: String?
    let syllabusBody: String?
    let startAt: Date?
    let endAt: Date?
    let accessRestrictedByDate: Bool?
    let applyAssignmentGroupWeights: Bool?

    var displayName: String { name ?? courseCode ?? L("과목 {0}", id) }

    /// 확장 프로그램과 같은 규칙: "(2026-1) 과목명" 처럼 괄호로 시작하면 괄호 부분을 잘라낸다.
    var cleanName: String { Course.clean(displayName) }

    static func clean(_ raw: String) -> String {
        guard raw.hasPrefix("("), let close = raw.firstIndex(of: ")") else { return raw }
        let rest = raw[raw.index(after: close)...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? raw : rest
    }

    var studentEnrollment: Enrollment? {
        enrollments?.first { $0.type == "student" || $0.type == "StudentEnrollment" } ?? enrollments?.first
    }

    var teacherNames: String {
        let names = (teachers ?? []).compactMap(\.displayName)
        return names.isEmpty ? "-" : names.joined(separator: ", ")
    }
}

struct Submission: Codable, Hashable {
    let id: Int?
    let assignmentId: Int?
    let score: Double?
    let grade: String?
    let submittedAt: Date?
    let gradedAt: Date?
    let workflowState: String?
    let late: Bool?
    let missing: Bool?
    let excused: Bool?
    let attempt: Int?
}

struct Assignment: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let description: String?
    let dueAt: Date?
    let unlockAt: Date?
    let lockAt: Date?
    let pointsPossible: Double?
    let htmlUrl: String?
    let courseId: Int?
    let assignmentGroupId: Int?
    let submissionTypes: [String]?
    let lockedForUser: Bool?
    let isQuizAssignment: Bool?
    let omitFromFinalGrade: Bool?
    let submission: Submission?

    var title: String { name ?? L("제목 없음") }
}

enum SubmissionStatus: Hashable {
    case graded, submitted, excused, missing, upcoming, noDue, notRequired

    var label: String {
        switch self {
        case .graded: return L("채점 완료")
        case .submitted: return L("제출 완료")
        case .excused: return L("면제")
        case .missing: return L("미제출")
        case .upcoming: return L("제출 전")
        case .noDue: return L("기한 없음")
        case .notRequired: return L("제출 불필요")
        }
    }
}

extension Assignment {
    var needsSubmission: Bool {
        let types = submissionTypes ?? []
        if types.isEmpty { return false }
        return !types.allSatisfy { ["none", "on_paper", "not_graded"].contains($0) }
    }

    var isDone: Bool {
        guard let s = submission else { return false }
        if s.excused == true || s.submittedAt != nil { return true }
        switch s.workflowState {
        case "submitted", "pending_review": return true
        case "graded": return s.score != nil
        default: return false
        }
    }

    func status(now: Date = Date()) -> SubmissionStatus {
        if submission?.excused == true { return .excused }
        if let s = submission, s.workflowState == "graded", s.score != nil { return .graded }
        if isDone { return .submitted }
        if !needsSubmission { return .notRequired }
        guard let due = dueAt else { return .noDue }
        return due < now ? .missing : .upcoming
    }
}

struct Author: Codable, Hashable {
    let id: Int?
    let displayName: String?
    let avatarImageUrl: String?
}

struct Attachment: Codable, Hashable, Identifiable {
    let id: Int
    let displayName: String?
    let filename: String?
    let url: String?
    let size: Int?
    let contentType: String?

    enum CodingKeys: String, CodingKey {
        case id, displayName, filename, url, size
        case contentType = "content-type"
    }

    var name: String { displayName ?? filename ?? L("첨부파일") }
}

struct DiscussionTopic: Codable, Identifiable, Hashable {
    let id: Int
    let title: String?
    let message: String?
    let postedAt: Date?
    let lastReplyAt: Date?
    let htmlUrl: String?
    let author: Author?
    let userName: String?
    let readState: String?
    let unreadCount: Int?
    let discussionSubentryCount: Int?
    let contextCode: String?
    let attachments: [Attachment]?
    let pinned: Bool?
    let locked: Bool?

    var courseId: Int? {
        guard let c = contextCode, c.hasPrefix("course_") else { return nil }
        return Int(c.dropFirst("course_".count))
    }
    var authorName: String { author?.displayName ?? userName ?? "-" }
    var isUnread: Bool { readState == "unread" }
}

struct DiscussionEntry: Codable, Identifiable, Hashable {
    let id: Int
    let userName: String?
    let message: String?
    let createdAt: Date?
    let recentReplies: [DiscussionEntry]?
    let hasMoreReplies: Bool?
}

struct ModuleItemCompletion: Codable, Hashable {
    let type: String?
    let completed: Bool?
}

struct ModuleItemDetails: Codable, Hashable {
    let dueAt: Date?
    let pointsPossible: Double?
    let lockedForUser: Bool?
    let unlockAt: Date?
    let lockAt: Date?
}

struct ModuleItem: Codable, Identifiable, Hashable {
    let id: Int
    let title: String?
    let type: String?
    let htmlUrl: String?
    let url: String?
    let contentId: Int?
    let pageUrl: String?
    let externalUrl: String?
    let indent: Int?
    let completionRequirement: ModuleItemCompletion?
    let contentDetails: ModuleItemDetails?
}

struct CourseModule: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let position: Int?
    let unlockAt: Date?
    let state: String?
    let completedAt: Date?
    let itemsCount: Int?
    let itemsUrl: String?
    var items: [ModuleItem]?
}

struct CanvasFile: Codable, Identifiable, Hashable {
    let id: Int
    let displayName: String?
    let filename: String?
    let size: Int?
    let url: String?
    let createdAt: Date?
    let updatedAt: Date?
    let contentType: String?
    let folderId: Int?
    let lockedForUser: Bool?
    let mimeClass: String?

    enum CodingKeys: String, CodingKey {
        case id, displayName, filename, size, url, createdAt, updatedAt, folderId, lockedForUser, mimeClass
        case contentType = "content-type"
    }

    var name: String { displayName ?? filename ?? L("파일 {0}", id) }
}

struct Folder: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let fullName: String?
    let parentFolderId: Int?
}

struct Quiz: Codable, Identifiable, Hashable {
    let id: Int
    let title: String?
    let htmlUrl: String?
    let description: String?
    let dueAt: Date?
    let unlockAt: Date?
    let lockAt: Date?
    let pointsPossible: Double?
    let questionCount: Int?
    let timeLimit: Int?
    let allowedAttempts: Int?
    let quizType: String?
    let lockedForUser: Bool?
}

struct WikiPage: Codable, Identifiable, Hashable {
    let url: String
    let title: String?
    let body: String?
    let createdAt: Date?
    let updatedAt: Date?
    let htmlUrl: String?
    let frontPage: Bool?

    var id: String { url }
}

struct AssignmentGroup: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let position: Int?
    let groupWeight: Double?
    let assignments: [Assignment]?
}

struct CalendarEventItem: Codable, Identifiable, Hashable {
    let id: FlexibleID
    let title: String?
    let startAt: Date?
    let endAt: Date?
    let allDay: Bool?
    let description: String?
    let locationName: String?
    let contextCode: String?
    let htmlUrl: String?
    let type: String?
    let assignment: Assignment?

    var courseId: Int? {
        guard let c = contextCode, c.hasPrefix("course_") else { return nil }
        return Int(c.dropFirst("course_".count))
    }
}

struct Participant: Codable, Hashable, Identifiable {
    let id: Int
    let name: String?
    let fullName: String?
}

struct ConversationMessage: Codable, Hashable, Identifiable {
    let id: Int
    let createdAt: Date?
    let body: String?
    let authorId: Int?
    let attachments: [Attachment]?
}

struct Conversation: Codable, Hashable, Identifiable {
    let id: Int
    let subject: String?
    let lastMessage: String?
    let lastMessageAt: Date?
    let workflowState: String?
    let messageCount: Int?
    let contextName: String?
    let starred: Bool?
    let participants: [Participant]?
    let messages: [ConversationMessage]?

    var isUnread: Bool { workflowState == "unread" }
}

/// 숫자/문자열 어느 쪽으로 와도 받아들이는 ID
struct FlexibleID: Codable, Hashable, CustomStringConvertible {
    let value: String

    init(_ value: String) { self.value = value }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { value = String(i) }
        else if let s = try? c.decode(String.self) { value = s }
        else if let d = try? c.decode(Double.self) { value = String(Int(d)) }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: L("ID 형식 오류")) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }

    var int: Int? { Int(value) }
    var description: String { value }
}
