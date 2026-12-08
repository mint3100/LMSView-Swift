import SwiftUI

enum CourseTab: String, CaseIterable, Identifiable {
    case overview = "개요", announcements = "공지", boards = "게시판", assignments = "과제", modules = "모듈", attendance = "출석", files = "파일"
    case quizzes = "퀴즈", discussions = "토론", pages = "페이지", grades = "성적"
    var id: String { rawValue }
}

struct CourseDetailView: View {
    let course: Course
    @AppStorage("lastCourseTab") private var tabRaw = CourseTab.overview.rawValue

    private var tab: Binding<CourseTab> {
        Binding(get: { CourseTab(rawValue: tabRaw) ?? .overview }, set: { tabRaw = $0.rawValue })
    }

    var body: some View {
        VStack(spacing: 0) {
            CourseHeader(course: course)
            Picker("", selection: tab) {
                ForEach(CourseTab.allCases) { Text(L($0.rawValue)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(course.cleanName)
    }

    @ViewBuilder private var content: some View {
        switch tab.wrappedValue {
        case .overview: CourseOverviewTab(course: course)
        case .announcements: AnnouncementsTab(course: course)
        case .boards: BoardsTab(course: course)
        case .assignments: AssignmentsTab(course: course)
        case .modules: ModulesTab(course: course)
        case .attendance: AttendanceTab(course: course)
        case .files: FilesTab(course: course)
        case .quizzes: QuizzesTab(course: course)
        case .discussions: DiscussionsTab(course: course)
        case .pages: PagesTab(course: course)
        case .grades: GradesTab(course: course)
        }
    }
}

struct CourseHeader: View {
    @Environment(AppState.self) private var app
    let course: Course

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            RoundedRectangle(cornerRadius: 4).fill(Color.course(course.id).gradient).frame(width: 6, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(course.cleanName).font(.title2.bold()).lineLimit(1)
                Text([course.courseCode, course.term?.name, course.teacherNames].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let e = course.studentEnrollment, e.computedCurrentScore != nil || e.computedCurrentGrade != nil {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(e.computedCurrentGrade ?? Fmt.percent(e.computedCurrentScore)).font(.title3.bold())
                    Text(L("현재 성적")).font(.caption2).foregroundStyle(.secondary)
                }
            }
            OpenInBrowserButton(url: app.webURL("/courses/\(course.id)"), title: L("LMS에서 열기"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

// MARK: - 개요

struct CourseOverviewTab: View {
    @Environment(AppState.self) private var app
    let course: Course

    struct Overview: Codable {
        let course: Course
        let frontPage: WikiPage?
    }

    var body: some View {
        AsyncContent(key: "overview-\(course.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            async let detail: Course = client.get("/api/v1/courses/\(course.id)", [.init(name: "include[]", value: "syllabus_body")])
            async let front: WikiPage? = try? client.get("/api/v1/courses/\(course.id)/front_page")
            return Overview(course: try await detail, frontPage: await front)
        } content: { overview in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    lxSection
                    upcomingSection
                    recentAnnouncements
                    HStack(spacing: 12) {
                        if let syllabus = overview.course.syllabusBody, !syllabus.strippedHTML.isEmpty {
                            NavigationLink {
                                HTMLDetailView(title: L("강의계획서"), subtitle: course.cleanName, html: syllabus,
                                               url: app.webURL("/courses/\(course.id)/assignments/syllabus"))
                            } label: {
                                Label(L("강의계획서 보기"), systemImage: "doc.richtext")
                            }
                        }
                        if let page = overview.frontPage {
                            NavigationLink {
                                HTMLDetailView(title: page.title ?? L("홈"), subtitle: course.cleanName, html: page.body ?? "",
                                               url: page.htmlUrl?.url)
                            } label: {
                                Label(L("과목 홈 페이지 보기"), systemImage: "house")
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    infoSection
                }
                .padding(20)
            }
        }
    }

    @ViewBuilder private var lxSection: some View {
        if let group = app.lxTodos.first(where: { $0.courseId.int == course.id }), !group.todoList.isEmpty {
            SectionCard(title: L("LearningX 할 일"), systemImage: "checklist") {
                VStack(spacing: 0) {
                    ForEach(Array(group.todoList.enumerated()), id: \.offset) { _, item in
                        TodoItemRow(courseId: group.courseId, item: item)
                        Divider()
                    }
                }
            }
        }
    }

    private var upcomingSection: some View {
        let items = (app.assignmentsByCourse[course.id] ?? [])
            .filter { $0.status() == .upcoming }
            .sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
        return SectionCard(title: L("다가오는 과제"), systemImage: "clock") {
            if items.isEmpty {
                Text(L("제출할 과제가 없습니다.")).foregroundStyle(.secondary)
            } else {
                ForEach(items.prefix(6)) { a in
                    NavigationLink {
                        AssignmentDetailView(course: course, assignment: a)
                    } label: {
                        AssignmentRow(assignment: a)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var recentAnnouncements: some View {
        let items = app.announcements.filter { $0.courseId == course.id }.prefix(5)
        return SectionCard(title: L("최근 공지"), systemImage: "megaphone") {
            if items.isEmpty {
                Text(L("최근 공지가 없습니다.")).foregroundStyle(.secondary)
            } else {
                ForEach(Array(items)) { a in
                    NavigationLink {
                        AnnouncementDetail(topic: a, course: course)
                    } label: {
                        AnnouncementRow(topic: a)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var infoSection: some View {
        SectionCard(title: L("과목 정보"), systemImage: "info.circle") {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                InfoRow(label: L("과목명"), value: course.displayName)
                InfoRow(label: L("과목 코드"), value: course.courseCode ?? "-")
                InfoRow(label: L("학기"), value: course.term?.name ?? "-")
                InfoRow(label: L("교수자"), value: course.teacherNames)
                InfoRow(label: L("현재 점수"), value: Fmt.percent(course.studentEnrollment?.computedCurrentScore))
                InfoRow(label: L("최종 점수"), value: Fmt.percent(course.studentEnrollment?.computedFinalScore))
                InfoRow(label: L("과목 ID"), value: String(course.id))
            }
        }
    }
}

// MARK: - 공지

struct AnnouncementsTab: View {
    @Environment(AppState.self) private var app
    let course: Course
    @State private var search = ""

    var body: some View {
        AsyncContent(key: "ann-\(course.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let list: [DiscussionTopic] = try await client.getAll(
                "/api/v1/courses/\(course.id)/discussion_topics", [.init(name: "only_announcements", value: "true")])
            return list
        } content: { list in
            let filtered = search.isEmpty ? list : list.filter {
                ($0.title ?? "").localizedCaseInsensitiveContains(search) || ($0.message ?? "").strippedHTML.localizedCaseInsensitiveContains(search)
            }
            if list.isEmpty {
                EmptyStateView(title: L("공지가 없습니다"), systemImage: "megaphone")
            } else {
                List(filtered) { a in
                    NavigationLink {
                        AnnouncementDetail(topic: a, course: course)
                    } label: {
                        AnnouncementRow(topic: a)
                    }
                }
                .searchable(text: $search, prompt: L("공지 검색"))
            }
        }
    }
}

// MARK: - 과제

struct AssignmentRow: View {
    let assignment: Assignment

    var body: some View {
        let status = assignment.status()
        HStack(spacing: 10) {
            Image(systemName: assignment.isQuizAssignment == true ? "questionmark.circle" : "doc.text")
                .foregroundStyle(status.color)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(assignment.title).lineLimit(1)
                HStack(spacing: 6) {
                    Text(assignment.dueAt.map { L("마감 {0}", Fmt.date($0)) } ?? L("마감일 없음"))
                    if let p = assignment.pointsPossible { Text(L("· {0}점", Fmt.score(p))) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let s = assignment.submission?.score, status == .graded {
                Text("\(Fmt.score(s)) / \(Fmt.score(assignment.pointsPossible))").font(.callout.monospacedDigit())
            }
            if status == .upcoming, let due = assignment.dueAt { DDayBadge(due: due) }
            Badge(text: status.label, color: status.color)
            if assignment.submission?.late == true { Badge(text: L("지각"), color: .orange) }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct AssignmentsTab: View {
    @Environment(AppState.self) private var app
    let course: Course
    @State private var search = ""

    var body: some View {
        AsyncContent(key: "asg-\(course.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let list: [Assignment] = try await client.getAll(
                "/api/v1/courses/\(course.id)/assignments",
                [.init(name: "include[]", value: "submission"), .init(name: "order_by", value: "due_at")])
            return list
        } content: { list in
            let filtered = search.isEmpty ? list : list.filter { $0.title.localizedCaseInsensitiveContains(search) }
            let upcoming = filtered.filter { $0.status() == .upcoming }.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
            let missing = filtered.filter { $0.status() == .missing }
            let done = filtered.filter { [.graded, .submitted, .excused].contains($0.status()) }
            let other = filtered.filter { [.noDue, .notRequired].contains($0.status()) }
            if list.isEmpty {
                EmptyStateView(title: L("과제가 없습니다"), systemImage: "doc.text")
            } else {
                List {
                    section(L("다가오는 과제"), upcoming)
                    section(L("기한 지남 · 미제출"), missing)
                    section(L("제출 완료"), done)
                    section(L("기타"), other)
                }
                .searchable(text: $search, prompt: L("과제 검색"))
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Assignment]) -> some View {
        if !items.isEmpty {
            Section("\(title) (\(items.count))") {
                ForEach(items) { a in
                    NavigationLink {
                        AssignmentDetailView(course: course, assignment: a)
                    } label: {
                        AssignmentRow(assignment: a)
                    }
                }
            }
        }
    }
}

struct AssignmentDetailView: View {
    let course: Course
    let assignment: Assignment

    private static let typeNames: [String: String] = [
        "online_upload": L("파일 업로드"), "online_text_entry": L("텍스트 입력"), "online_url": L("웹사이트 URL"),
        "media_recording": L("미디어 녹화"), "online_quiz": L("퀴즈"), "discussion_topic": L("토론"),
        "external_tool": L("외부 도구"), "on_paper": L("오프라인 제출"), "none": L("제출 없음"), "not_graded": L("채점 안 함")
    ]

    var body: some View {
        let status = assignment.status()
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(assignment.title).font(.title2.bold()).textSelection(.enabled)
                    Badge(text: status.label, color: status.color)
                    Spacer()
                }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                    InfoRow(label: L("과목"), value: course.cleanName)
                    InfoRow(label: L("마감"), value: Fmt.date(assignment.dueAt) + (assignment.dueAt.map { "  (\(Fmt.dday($0)))" } ?? ""))
                    if assignment.unlockAt != nil { InfoRow(label: L("시작"), value: Fmt.date(assignment.unlockAt)) }
                    if assignment.lockAt != nil { InfoRow(label: L("제출 종료"), value: Fmt.date(assignment.lockAt)) }
                    InfoRow(label: L("배점"), value: assignment.pointsPossible.map { L("{0}점", Fmt.score($0)) } ?? "-")
                    InfoRow(label: L("제출 방식"), value: (assignment.submissionTypes ?? []).map { Self.typeNames[$0] ?? $0 }.joined(separator: ", "))
                    if let s = assignment.submission {
                        InfoRow(label: L("제출 시각"), value: Fmt.date(s.submittedAt) + (s.late == true ? L(" (지각)") : ""))
                        InfoRow(label: L("점수"), value: s.score.map { "\(Fmt.score($0)) / \(Fmt.score(assignment.pointsPossible))" } ?? (s.grade ?? "-"))
                        if let attempt = s.attempt { InfoRow(label: L("시도"), value: L("{0}회", attempt)) }
                    }
                }
                .font(.callout)
                HStack {
                    OpenInBrowserButton(url: assignment.htmlUrl?.url,
                                        title: status == .upcoming || status == .missing ? L("LMS에서 제출하기") : L("LMS에서 보기"))
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            Divider()
            HTMLView(html: assignment.description ?? "")
        }
        .navigationTitle(assignment.title)
    }
}

/// 모듈에서 과제를 열 때 ID 로 불러오기
struct AssignmentLoader: View {
    @Environment(AppState.self) private var app
    let course: Course
    let assignmentId: Int

    var body: some View {
        AsyncContent(key: "asg-one-\(assignmentId)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let a: Assignment = try await client.get("/api/v1/courses/\(course.id)/assignments/\(assignmentId)",
                                                     [.init(name: "include[]", value: "submission")])
            return a
        } content: { a in
            AssignmentDetailView(course: course, assignment: a)
        }
    }
}
