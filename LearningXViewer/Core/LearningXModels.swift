import Foundation

// MARK: - LearningX 전용 API (/learningx/api/v1) 모델
// 기존 크롬 확장 프로그램(LMS 요약)이 사용하던 엔드포인트와 같은 구조.
// 키를 명시적으로 지정하므로 기본 디코더(키 변환 없음)로 읽고 캐시에도 그대로 저장한다.

struct LXTermsResponse: Codable {
    let enrollmentTerms: [LXTerm]
    enum CodingKeys: String, CodingKey { case enrollmentTerms = "enrollment_terms" }
}

struct LXTerm: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let isDefault: Bool?
    enum CodingKeys: String, CodingKey {
        case id, name
        case isDefault = "default"
    }
}

struct LXCourse: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    var termId: Int? = nil
    enum CodingKeys: String, CodingKey { case id, name, termId = "term_id" }
}

struct LXTodosResponse: Codable {
    let toDos: [LXTodoGroup]
    enum CodingKeys: String, CodingKey { case toDos = "to_dos" }
}

struct LXTodoGroup: Codable, Hashable {
    let courseId: FlexibleID
    let todoList: [LXTodoItem]
    enum CodingKeys: String, CodingKey {
        case courseId = "course_id"
        case todoList = "todo_list"
    }
}

enum LXItemType: String, CaseIterable, Identifiable {
    case video = "commons", assignment = "assignment", quiz = "quiz", other = "other"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .video: return L("영상")
        case .assignment: return L("과제")
        case .quiz: return L("퀴즈")
        case .other: return L("기타")
        }
    }
    var summaryLabel: String { self == .video ? L("동영상") : label }

    var icon: String {
        switch self {
        case .video: return "play.rectangle.fill"
        case .assignment: return "doc.text.fill"
        case .quiz: return "questionmark.circle.fill"
        case .other: return "pin.fill"
        }
    }
}

struct LXTodoItem: Codable, Hashable {
    let id: FlexibleID?
    let componentId: FlexibleID?
    let componentType: String?
    let title: String?
    let dueDate: String?
    let htmlUrl: String?

    enum CodingKeys: String, CodingKey {
        case id, title
        case componentId = "component_id"
        case componentType = "component_type"
        case dueDate = "due_date"
        case htmlUrl = "html_url"
    }

    var kind: LXItemType { LXItemType(rawValue: componentType ?? "") ?? .other }
    var due: Date? { Fmt.parseLooseDate(dueDate) }
    /// 확장 프로그램과 동일: component_id 가 우선, 없으면 id
    var targetId: String? { (componentId ?? id)?.value }
    var displayTitle: String { title ?? L("제목 없음") }
}

/// 동영상 진도율 (attendance_items/{id}) — 필드 구성이 학교마다 달라질 수 있어 느슨하게 읽는다.
struct LXProgress: Hashable {
    let duration: Double
    let progress: Double
    let completed: Bool

    var percent: Int { duration > 0 ? min(100, Int((progress / duration) * 100)) : 0 }
}

enum LXProgressState: Hashable {
    case loading
    case loaded(LXProgress)
    case failed(String)
}

/// 기간이 있는 할 일 하나를 화면/알림에서 공통으로 다루기 위한 형태
struct DeadlineItem: Identifiable, Hashable {
    enum Source: Hashable { case learningX(LXItemType), canvas }
    let id: String
    let title: String
    let courseId: Int
    let courseName: String
    let due: Date
    let source: Source
    let url: URL?

    var kindLabel: String {
        switch source {
        case .learningX(let t): return t.label
        case .canvas: return L("과제")
        }
    }
    var icon: String {
        switch source {
        case .learningX(let t): return t.icon
        case .canvas: return "doc.text.fill"
        }
    }
}

// MARK: - 범용 JSON 값

enum JSONValue: Codable, Hashable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: L("알 수 없는 JSON")) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var string: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() ? String(Int(n)) : String(n)
        case .bool(let b): return String(b)
        default: return nil
        }
    }

    var double: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }

    var bool: Bool? {
        switch self {
        case .bool(let b): return b
        case .number(let n): return n != 0
        case .string(let s): return ["true", "1", "y", "yes"].contains(s.lowercased())
        default: return nil
        }
    }

    var isNull: Bool { if case .null = self { return true }; return false }
}

// MARK: - JWT (xn_api_token)

enum JWT {
    static func payload(_ token: String) -> JSONValue? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }

    /// 확장 프로그램과 동일하게 토큰 안의 user_login(학번)을 꺼낸다.
    static func userLogin(_ token: String) -> String? { payload(token)?["user_login"]?.string }

    static func expiry(_ token: String) -> Date? {
        guard let exp = payload(token)?["exp"]?.double else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    static func isExpired(_ token: String) -> Bool {
        guard let e = expiry(token) else { return false }
        return e < Date()
    }
}

// MARK: - 출석 (modules?include_detail=true 의 attendance_item)

enum AttendanceStatus: Hashable {
    case attended, late, absent, excused
    case pending      // 수강 기간 중, 아직 미완료
    case upcoming     // 공개 전
    case undecided    // 기간 종료 후 판정 없음
    case notTracked   // 출석 미반영 콘텐츠
    case other(String)

    var label: String {
        switch self {
        case .attended: return L("출석")
        case .late: return L("지각")
        case .absent: return L("결석")
        case .excused: return L("공결")
        case .pending: return L("수강 필요")
        case .upcoming: return L("공개 전")
        case .undecided: return L("미판정")
        case .notTracked: return L("출석 미반영")
        case .other(let s): return s
        }
    }

    /// 주차 요약에서 더 나쁜 상태가 우선하도록 하는 순위
    var severity: Int {
        switch self {
        case .absent: return 6
        case .late: return 5
        case .pending: return 4
        case .undecided: return 3
        case .other: return 3
        case .excused: return 2
        case .attended: return 1
        case .upcoming: return 0
        case .notTracked: return -1
        }
    }

    /// 출석률 계산에 들어가는 판정 완료 상태인지
    var isJudged: Bool {
        switch self {
        case .attended, .late, .absent, .excused: return true
        default: return false
        }
    }
}

struct AttendanceItem: Identifiable, Hashable, Codable {
    let courseId: Int
    let itemId: String
    let moduleItemId: String?
    let moduleTitle: String?
    let title: String
    let week: Int?
    let lesson: Int?
    let unlockAt: Date?
    let dueAt: Date?
    let lateAt: Date?
    let periodStatus: String?
    let rawStatus: String?
    let completed: Bool
    let useAttendance: Bool
    let contentType: String?
    let duration: Double?
    /// 강의 콘텐츠 종류 (commons = 동영상 등 Commons 콘텐츠)
    let itemContentType: String?
    /// Commons 콘텐츠 ID 와 뷰어 주소 (영상 재생/다운로드용)
    let mediaContentId: String?
    let viewUrl: String?
    let fileSize: Double?

    var id: String { "\(courseId)_\(itemId)" }

    var isVideo: Bool { itemContentType == "commons" && mediaContentId != nil && viewUrl != nil }

    /// 저장 파일 이름: "03주차 2차시 - 제목"
    var fileBaseName: String {
        var prefix = ""
        if let w = week { prefix = String(format: "%02d주차", w) + (lesson.map { " \($0)차시" } ?? "") + " - " }   // 파일 이름이라 번역하지 않음
        return FileLocations.sanitize(prefix + title)
    }

    func status(now: Date = Date()) -> AttendanceStatus {
        if !useAttendance { return .notTracked }
        switch rawStatus {
        case "attendance": return .attended
        case "late", "tardy": return .late
        case "absent", "absence": return .absent
        case "excused", "official": return .excused
        case nil, "none", "": break
        case let s?: return .other(s)
        }
        if let u = unlockAt, u > now { return .upcoming }
        switch periodStatus {
        case "open", "late": return completed ? .undecided : .pending
        case "before", "not_open", "unopened", "ready": return .upcoming
        default:
            if let late = lateAt ?? dueAt, late > now { return completed ? .undecided : .pending }
            return .undecided
        }
    }

    var periodLabel: String {
        switch periodStatus {
        case "open": return "출석 인정 기간"
        case "late": return "지각 인정 기간"
        case "late_after": return "기간 종료"
        case "before", "not_open", "unopened", "ready": return "공개 전"
        case let s?: return s
        case nil: return "-"
        }
    }

    /// 지금 들어야 하는 강의인지 (수강/지각 기간 중이고 미완료)
    var needsWatching: Bool { status() == .pending }

    /// 출석으로 인정받을 수 있는 마지막 시각 (지각 기간 포함)
    var finalDeadline: Date? { lateAt ?? dueAt }

    /// modules?include_detail=true 응답의 한 항목에서 만든다.
    static func parse(courseId: Int, moduleTitle: String?, item: JSONValue) -> AttendanceItem? {
        guard item["content_type"]?.string == "attendance_item" else { return nil }
        let data = item["content_data"]
        guard let itemId = item["content_id"]?.string ?? data?["item_id"]?.string else { return nil }
        let contentData = data?["item_content_data"]
        func int(_ v: JSONValue?) -> Int? { v?.double.map { Int($0) } }
        return AttendanceItem(
            courseId: courseId,
            itemId: itemId,
            moduleItemId: item["module_item_id"]?.string,
            moduleTitle: moduleTitle,
            title: item["title"]?.string ?? data?["title"]?.string ?? L("제목 없음"),
            week: int(data?["week_position"]),
            lesson: int(data?["lesson_position"]),
            unlockAt: Fmt.parseLooseDate(data?["unlock_at"]?.string),
            dueAt: Fmt.parseLooseDate(data?["due_at"]?.string),
            lateAt: Fmt.parseLooseDate(data?["late_at"]?.string),
            periodStatus: data?["lecture_period_status"]?.string,
            rawStatus: item["attendance_status"]?.string,
            completed: item["completed"]?.bool ?? false,
            useAttendance: data?["use_attendance"]?.bool ?? true,
            contentType: contentData?["content_type"]?.string ?? data?["item_content_type"]?.string,
            duration: contentData?["duration"]?.double,
            itemContentType: data?["item_content_type"]?.string,
            mediaContentId: contentData?["content_id"]?.string,
            viewUrl: contentData?["view_url"]?.string,
            fileSize: contentData?["total_file_size"]?.double)
    }
}

struct AttendanceSummary {
    var attended = 0, late = 0, absent = 0, excused = 0, pending = 0, upcoming = 0, undecided = 0, tracked = 0

    init(_ items: [AttendanceItem], now: Date = Date()) {
        for item in items {
            let s = item.status(now: now)
            if s != .notTracked { tracked += 1 }
            switch s {
            case .attended: attended += 1
            case .late: late += 1
            case .absent: absent += 1
            case .excused: excused += 1
            case .pending: pending += 1
            case .upcoming: upcoming += 1
            case .undecided, .other: undecided += 1
            case .notTracked: break
            }
        }
    }

    var judged: Int { attended + late + absent + excused }

    /// 출석 + 공결을 출석으로, 지각은 출석으로 세지 않은 비율 (판정된 항목 기준)
    var rate: Double? { judged > 0 ? Double(attended + excused) / Double(judged) * 100 : nil }
}
