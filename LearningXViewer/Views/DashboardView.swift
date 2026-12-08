import SwiftUI

struct DashboardView: View {
    @Environment(AppState.self) private var app
    @Binding var selection: SidebarItem?

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12: return L("좋은 아침이에요")
        case 12..<18: return L("좋은 오후예요")
        default: return L("좋은 저녁이에요")
        }
    }

    var body: some View {
        ScrollView {
            // LazyVStack: 화면 밖 섹션(과목 카드 등)은 레이아웃하지 않는다. 사이드바를 여닫는 동안
            // 매 프레임 대시보드 전체를 다시 재던 비용이 프레임 저하의 원인이었다 (Time Profiler 측정).
            LazyVStack(alignment: .leading, spacing: 18) {
                header
                stats
                if app.lxConnected && app.lxTodoCount > 0 { lxSummary }
                EqualColumns(spacing: 16) {
                    upcomingCard
                    announcementsCard
                }
                if !app.overdueAssignments.isEmpty { overdueCard }
                coursesGrid
            }
            .padding(20)
        }
        .navigationTitle(L("대시보드"))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("{0}, {1}님", greeting, app.profile?.shortName ?? app.profile?.name ?? ""))
                .font(.largeTitle.bold())
            Text(Fmt.dayHeader.string(from: Date()) + (app.lxStudentId.map { L(" · 학번 {0}", $0) } ?? ""))
                .foregroundStyle(.secondary)
        }
    }

    private var stats: some View {
        let now = Date()
        let deadlines = app.upcomingDeadlines
        let today = deadlines.filter { $0.due.timeIntervalSince(now) < 86_400 }.count
        let week = deadlines.filter { $0.due.timeIntervalSince(now) < 7 * 86_400 }.count
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        let newAnn = app.announcements.filter { ($0.postedAt ?? .distantPast) > weekAgo }.count
            + app.boardFeed.filter { ($0.post.postedAt ?? .distantPast) > weekAgo }.count
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
            StatTile(title: L("24시간 내 마감"), value: "\(today)", systemImage: "alarm.fill", color: .red)
            StatTile(title: L("7일 내 마감"), value: "\(week)", systemImage: "calendar.badge.clock", color: .orange)
            StatTile(title: L("미제출 (지난 30일)"), value: "\(app.overdueAssignments.count)", systemImage: "exclamationmark.circle.fill", color: .pink)
            StatTile(title: L("새 공지·게시판 글 (7일)"), value: "\(newAnn)", systemImage: "megaphone.fill", color: .blue)
            if !app.boardsByCourse.isEmpty {
                StatTile(title: L("게시판 안 읽은 글"), value: "\(app.boardUnreadTotal)", systemImage: "list.bullet.rectangle.fill", color: .teal)
            }
            StatTile(title: L("수강 과목"), value: "\(app.courses.count)", systemImage: "books.vertical.fill", color: .purple)
            if !app.attendance.isEmpty {
                let att = app.attendanceSummary
                Button {
                    selection = .attendance
                } label: {
                    StatTile(title: L("출석률 · 결석 {0} · 지각 {1}", att.absent, att.late), value: Fmt.percent(att.rate),
                             systemImage: "person.badge.clock.fill", color: att.absent > 0 ? .red : .lxAssignment)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 확장 프로그램 팝업 상단의 동영상/과제/퀴즈 요약
    /// Windows 버전과 같은 동영상/과제/퀴즈 통계 카드. 누르면 할 일 화면으로.
    private var lxSummary: some View {
        LXSummaryRow { selection = .todos }
    }

    private var upcomingCard: some View {
        SectionCard(title: L("다가오는 마감"), systemImage: "clock") {
            let items = Array(app.upcomingDeadlines.prefix(12))
            if items.isEmpty {
                Text(L("예정된 마감이 없습니다 🎉")).foregroundStyle(.secondary).padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        DeadlineRow(item: item)
                        if item.id != items.last?.id { Divider() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var feed: [FeedEntry] {
        (app.announcements.map(FeedEntry.canvas) + app.boardFeed.map(FeedEntry.board))
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    private var announcementsCard: some View {
        SectionCard(title: L("최근 공지 · 게시판"), systemImage: "megaphone") {
            let items = Array(feed.prefix(10))
            if items.isEmpty {
                Text(L("최근 공지가 없습니다.")).foregroundStyle(.secondary).padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(items) { entry in
                        switch entry {
                        case .canvas(let a):
                            NavigationLink {
                                AnnouncementDetail(topic: a, course: app.course(a.courseId))
                            } label: {
                                AnnouncementRow(topic: a, course: app.course(a.courseId))
                            }
                            .buttonStyle(.plain)
                        case .board(let r):
                            let course = app.course(r.courseId)
                            NavigationLink {
                                BoardPostDetailView(courseId: r.courseId, courseName: course?.cleanName ?? app.lxCourseNames[r.courseId],
                                                    board: r.board, post: r.post)
                            } label: {
                                BoardPostRow(post: r.post, unread: app.isUnread(r.post),
                                             subtitlePrefix: [course?.cleanName ?? app.lxCourseNames[r.courseId], r.board.title].compactMap { $0 })
                                    .padding(.vertical, 2)
                            }
                            .buttonStyle(.plain)
                        }
                        if entry.id != items.last?.id { Divider() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var overdueCard: some View {
        SectionCard(title: L("기한이 지난 미제출 과제"), systemImage: "exclamationmark.triangle") {
            VStack(spacing: 0) {
                ForEach(app.overdueAssignments.prefix(8), id: \.1.id) { pair in
                    NavigationLink {
                        AssignmentDetailView(course: pair.0, assignment: pair.1)
                    } label: {
                        HStack {
                            CourseDot(id: pair.0.id)
                            VStack(alignment: .leading) {
                                Text(pair.1.title).lineLimit(1)
                                Text(pair.0.cleanName).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Fmt.date(pair.1.dueAt)).font(.caption).foregroundStyle(.red)
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var coursesGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("수강 과목")).font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                ForEach(app.courses) { course in
                    Button {
                        selection = .course(course.id)
                    } label: {
                        CourseCard(course: course)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct CourseCard: View {
    @Environment(AppState.self) private var app
    let course: Course

    var body: some View {
        let assignments = app.assignmentsByCourse[course.id] ?? []
        let upcoming = assignments.filter { $0.status() == .upcoming }.count
        let lxCount = app.lxTodos.first { $0.courseId.int == course.id }?.todoList.count ?? 0
        VStack(alignment: .leading, spacing: 8) {
            Rectangle().fill(Color.course(course.id).gradient).frame(height: 6).clipShape(Capsule())
            Text(course.cleanName).font(.headline).lineLimit(2, reservesSpace: true)
            Text(course.teacherNames).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack {
                if let score = course.studentEnrollment?.computedCurrentScore {
                    Badge(text: L("현재 {0}", Fmt.percent(score)), color: .blue)
                }
                if upcoming > 0 { Badge(text: L("과제 {0}", upcoming), color: .orange) }
                if lxCount > 0 { Badge(text: L("할 일 {0}", lxCount), color: .lxVideo) }
                Spacer()
            }
        }
        .padding(12)
        .cardSurface()
        .contentShape(Rectangle())
    }
}

struct DeadlineRow: View {
    let item: DeadlineItem

    var body: some View {
        Button {
            if let url = item.url { NSWorkspace.shared.open(url) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .foregroundStyle(iconColor)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).lineLimit(1)
                    HStack(spacing: 4) {
                        CourseDot(id: item.courseId, size: 6)
                        Text("\(item.courseName) · \(Fmt.date(item.due))")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                DDayBadge(due: item.due)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.url?.absoluteString ?? "")
    }

    private var iconColor: Color {
        if case .learningX(let t) = item.source { return .lx(t) }
        return .lxAssignment
    }
}

struct AnnouncementRow: View {
    let topic: DiscussionTopic
    var course: Course?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(topic.isUnread ? Color.blue : Color.clear)
                .frame(width: 7, height: 7)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(topic.title ?? L("제목 없음")).lineLimit(1).fontWeight(topic.isUnread ? .semibold : .regular)
                HStack(spacing: 4) {
                    if let course {
                        CourseDot(id: course.id, size: 6)
                        Text(course.cleanName)
                        Text("·")
                    }
                    Text(topic.authorName)
                    Text("·")
                    Text(topic.postedAt.map(Fmt.relative) ?? "")
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if !(topic.attachments ?? []).isEmpty {
                Image(systemName: "paperclip").foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct AnnouncementDetail: View {
    let topic: DiscussionTopic
    var course: Course?

    var body: some View {
        HTMLDetailView(
            title: topic.title ?? L("공지"),
            subtitle: [course?.cleanName, topic.authorName, Fmt.date(topic.postedAt)].compactMap { $0 }.joined(separator: " · "),
            html: topic.message ?? "",
            url: topic.htmlUrl?.url,
            attachments: topic.attachments ?? [],
            courseName: course?.cleanName)
    }
}

/// 대시보드의 최근 공지 목록: Canvas 공지 + LearningX 게시판 글
enum FeedEntry: Identifiable {
    case canvas(DiscussionTopic)
    case board(LXBoardPostRef)

    var id: String {
        switch self {
        case .canvas(let t): return "c\(t.id)"
        case .board(let r): return "b\(r.id)"
        }
    }

    var date: Date? {
        switch self {
        case .canvas(let t): return t.postedAt
        case .board(let r): return r.post.postedAt
        }
    }
}
