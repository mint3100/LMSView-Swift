import SwiftUI

extension AttendanceStatus {
    var color: Color {
        switch self {
        case .attended: return .lxAssignment
        case .late: return .orange
        case .absent: return .red
        case .excused: return .blue
        case .pending: return .lxVideo
        case .upcoming: return Color.gray.opacity(0.35)
        case .undecided, .other: return .gray
        case .notTracked: return Color.gray.opacity(0.2)
        }
    }

    var icon: String {
        switch self {
        case .attended: return "checkmark.circle.fill"
        case .late: return "clock.badge.exclamationmark.fill"
        case .absent: return "xmark.circle.fill"
        case .excused: return "checkmark.shield.fill"
        case .pending: return "play.circle.fill"
        case .upcoming: return "lock.circle"
        case .undecided, .other: return "questionmark.circle"
        case .notTracked: return "minus.circle"
        }
    }
}

// MARK: - 전체 출석 현황

struct AttendanceView: View {
    @Environment(AppState.self) private var app
    @Binding var selection: SidebarItem?
    @State private var showLogin = false

    private var courseIds: [Int] {
        app.attendance.keys.sorted { app.attendanceCourseName($0) < app.attendanceCourseName($1) }
    }

    var body: some View {
        Group {
            if !app.lxConnected {
                LXConnectPrompt(showLogin: $showLogin)
            } else if app.attendance.isEmpty {
                if app.lxLoading {
                    ProgressView(L("출석 정보를 불러오는 중…")).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    EmptyStateView(title: L("출석 정보가 없습니다"), systemImage: "person.badge.clock",
                                   message: app.lxError ?? L("이번 학기 과목에 출석이 반영되는 강의 콘텐츠가 없습니다."))
                }
            } else {
                content
            }
        }
        .navigationTitle(L("출석 현황"))
        .sheet(isPresented: $showLogin) { LXLoginSheet() }
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await app.refreshLearningX() }
                } label: {
                    if app.lxLoading { ProgressView().controlSize(.small) } else { Label(L("출석 새로고침"), systemImage: "arrow.triangle.2.circlepath") }
                }
                .help(L("출석 정보만 다시 불러오기"))
            }
        }
    }

    private var content: some View {
        let total = AttendanceSummary(app.allAttendanceItems)
        let toWatch = app.lecturesToWatch
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                    StatTile(title: L("전체 출석률"), value: Fmt.percent(total.rate), systemImage: "chart.pie.fill", color: .lxAssignment)
                    StatTile(title: L("출석"), value: "\(total.attended + total.excused)", systemImage: "checkmark.circle.fill", color: .lxAssignment)
                    StatTile(title: L("지각"), value: "\(total.late)", systemImage: "clock.badge.exclamationmark.fill", color: .orange)
                    StatTile(title: L("결석"), value: "\(total.absent)", systemImage: "xmark.circle.fill", color: .red)
                    StatTile(title: L("지금 들어야 할 강의"), value: "\(toWatch.count)", systemImage: "play.circle.fill", color: .lxVideo)
                }

                if !toWatch.isEmpty {
                    SectionCard(title: L("지금 들어야 할 강의"), systemImage: "play.rectangle") {
                        VStack(spacing: 0) {
                            ForEach(toWatch) { item in
                                AttendanceRow(item: item, showCourse: true)
                                if item.id != toWatch.last?.id { Divider() }
                            }
                        }
                    }
                }

                SectionCard(title: L("과목별 출석"), systemImage: "list.bullet.rectangle") {
                    VStack(spacing: 0) {
                        ForEach(courseIds, id: \.self) { cid in
                            Button {
                                selection = .course(cid)
                                UserDefaults.standard.set(CourseTab.attendance.rawValue, forKey: "lastCourseTab")
                            } label: {
                                CourseAttendanceRow(courseId: cid)
                            }
                            .buttonStyle(.plain)
                            .disabled(app.course(cid) == nil)
                            if cid != courseIds.last { Divider() }
                        }
                    }
                }

                legend

                if let t = app.attendanceLastRefresh {
                    Text(L("조회: {0} · 출석률은 판정이 끝난 강의 기준이며, 지각은 출석에 포함하지 않았습니다.", Fmt.fullDate.string(from: t)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            ForEach([AttendanceStatus.attended, .late, .absent, .excused, .pending, .undecided, .upcoming], id: \.self) { s in
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3).fill(s.color).frame(width: 12, height: 12)
                    Text(s.label)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// 과목 한 줄: 출석률 + 개수 + 주차별 칸
struct CourseAttendanceRow: View {
    @Environment(AppState.self) private var app
    let courseId: Int

    var body: some View {
        let items = app.attendanceItems(for: courseId)
        let summary = AttendanceSummary(items)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CourseDot(id: courseId, size: 10)
                Text(app.attendanceCourseName(courseId)).font(.headline).lineLimit(1)
                Spacer()
                if summary.absent > 0 { Badge(text: L("결석 {0}", summary.absent), color: .red) }
                if summary.late > 0 { Badge(text: L("지각 {0}", summary.late), color: .orange) }
                if summary.pending > 0 { Badge(text: L("수강 필요 {0}", summary.pending), color: .lxVideo) }
                Text(Fmt.percent(summary.rate))
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(summary.absent > 0 ? .red : .primary)
                    .frame(width: 72, alignment: .trailing)
            }
            WeekStrip(items: items)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// 주차별 색 칸 (주차 안에서 가장 나쁜 상태를 표시)
struct WeekStrip: View {
    let items: [AttendanceItem]

    var body: some View {
        let weeks = Dictionary(grouping: items.filter { $0.week != nil && $0.useAttendance }) { $0.week! }
        let maxWeek = max(weeks.keys.max() ?? 0, 1)
        HStack(spacing: 3) {
            ForEach(1...maxWeek, id: \.self) { w in
                let list = weeks[w] ?? []
                let worst = list.map { $0.status() }.max { $0.severity < $1.severity }
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(worst?.color ?? Color.gray.opacity(0.12))
                        .frame(height: 16)
                    Text("\(w)").font(.system(size: 9)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: 34)
                .help(list.isEmpty ? L("{0}주차: 출석 콘텐츠 없음", w)
                      : L("{0}주차\n", w) + list.map { "· \($0.title): \($0.status().label)" }.joined(separator: "\n"))
            }
        }
    }
}

/// 출석 항목 한 줄
struct AttendanceRow: View {
    @Environment(AppState.self) private var app
    let item: AttendanceItem
    var showCourse = false

    var body: some View {
        let status = item.status()
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: status.icon).foregroundStyle(status.color).font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        app.open(app.attendanceURL(item))
                    } label: {
                        HStack(spacing: 4) {
                            Text(item.title).multilineTextAlignment(.leading)
                            Image(systemName: "arrow.up.right.square").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(L("LMS에서 강의 열기"))
                    Text(meta).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Badge(text: status.label, color: status.color == Color.gray.opacity(0.35) ? .gray : status.color)
            }
            if status == .pending, let deadline = item.finalDeadline {
                HStack(spacing: 6) {
                    Image(systemName: "clock").foregroundStyle(.secondary)
                    if let due = item.dueAt, due > Date() {
                        Text(L("출석 인정 {0} 까지", Fmt.shortDate.string(from: due))).foregroundStyle(.secondary)
                        CountdownText(due: due)
                    } else {
                        Text(L("지각 인정 {0} 까지", Fmt.shortDate.string(from: deadline))).foregroundStyle(.orange)
                        CountdownText(due: deadline)
                    }
                }
                .font(.caption)
                .padding(.leading, 30)
            }
            if item.isVideo, status != .upcoming {
                // 출석이 끝난 영상도 다시 보기·다운로드 가능
                VideoActions(item: item, showProgress: status != .attended)
                    .padding(.leading, 30)
            } else if item.contentType != nil, item.duration != nil, status != .upcoming, status != .attended {
                ProgressLine(courseId: FlexibleID(String(item.courseId)), itemId: item.itemId)
                    .padding(.leading, 30)
            }
        }
        .padding(.vertical, 8)
    }

    private var meta: String {
        var parts: [String] = []
        if showCourse { parts.append(app.attendanceCourseName(item.courseId)) }
        if let w = item.week { parts.append(item.lesson.map { L("{0}주차 {1}차시", w, $0) } ?? L("{0}주차", w)) }
        if let d = item.duration, d > 0 { parts.append(Fmt.duration(seconds: d)) }
        if let due = item.dueAt { parts.append(L("마감 {0}", Fmt.date(due))) }
        if let late = item.lateAt { parts.append(L("지각 {0}", Fmt.date(late))) }
        if item.completed { parts.append(L("학습 완료")) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 과목 상세의 출석 탭

struct AttendanceTab: View {
    @Environment(AppState.self) private var app
    let course: Course
    @State private var showLogin = false
    @State private var showNotice = false

    var body: some View {
        let items = app.attendanceItems(for: course.id)
        Group {
            if !app.lxConnected {
                LXConnectPrompt(showLogin: $showLogin)
            } else if items.isEmpty {
                EmptyStateView(title: L("출석 콘텐츠가 없습니다"), systemImage: "person.badge.clock",
                               message: app.lxLoading ? L("불러오는 중…") : L("이 과목에는 출석이 반영되는 강의 콘텐츠가 없습니다."))
            } else {
                list(items)
            }
        }
        .sheet(isPresented: $showLogin) { LXLoginSheet() }
        .alert(L("강의 영상 다운로드"), isPresented: $showNotice) {
            Button(L("동의하고 모두 다운로드")) {
                UserDefaults.standard.set(true, forKey: "videoDownloadNoticeAccepted")
                downloadAll(items)
            }
            Button(L("취소"), role: .cancel) {}
        } message: {
            Text(L("강의 영상의 저작권은 교수자와 학교에 있습니다. 개인 학습용으로만 사용하고 공유·재배포하지 마세요.\n\n다운로드한 영상을 보는 것은 LMS 출석에 반영되지 않습니다."))
        }
    }

    private func list(_ items: [AttendanceItem]) -> some View {
        let summary = AttendanceSummary(items)
        let byWeek = Dictionary(grouping: items) { $0.week ?? 0 }
        let weeks = byWeek.keys.sorted { ($0 == 0 ? Int.max : $0) < ($1 == 0 ? Int.max : $1) }
        return List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 22) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("출석률")).font(.caption).foregroundStyle(.secondary)
                            Text(Fmt.percent(summary.rate)).font(.title.bold().monospacedDigit())
                        }
                        stat(L("출석"), summary.attended + summary.excused, .lxAssignment)
                        stat(L("지각"), summary.late, .orange)
                        stat(L("결석"), summary.absent, .red)
                        stat(L("수강 필요"), summary.pending, .lxVideo)
                        stat(L("공개 전"), summary.upcoming, .gray)
                        Spacer()
                        Button {
                            Task {
                                for item in items where item.status() != .upcoming && item.status() != .attended {
                                    await app.fetchProgress(courseId: FlexibleID(String(item.courseId)), itemId: item.itemId)
                                }
                            }
                        } label: {
                            Label(L("진도율 조회"), systemImage: "chart.bar")
                        }
                        Button {
                            downloadAll(items)
                        } label: {
                            Label(L("영상 전체 다운로드"), systemImage: "square.and.arrow.down.on.square")
                        }
                        .disabled(!items.contains { $0.isVideo && $0.status() != .upcoming })
                        Button {
                            app.open(app.webURL("/courses/\(course.id)/modules"))
                        } label: {
                            Label(L("LMS에서 보기"), systemImage: "safari")
                        }
                    }
                    WeekStrip(items: items)
                }
                .padding(.vertical, 6)
            }
            ForEach(weeks, id: \.self) { w in
                Section(w == 0 ? L("주차 미지정") : L("{0}주차", w)) {
                    ForEach(byWeek[w] ?? []) { item in
                        AttendanceRow(item: item)
                    }
                }
            }
        }
    }

    /// 공개된 영상 중 아직 저장하지 않은 것만 차례로 받는다.
    private func downloadAll(_ items: [AttendanceItem]) {
        guard UserDefaults.standard.bool(forKey: "videoDownloadNoticeAccepted") else { showNotice = true; return }
        VideoDownloads.shared.enqueue(items.filter { $0.isVideo && $0.status() != .upcoming },
                                      courseName: app.attendanceCourseName(course.id))
    }

    private func stat(_ title: String, _ n: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text("\(n)").font(.title2.bold().monospacedDigit()).foregroundStyle(n > 0 ? color : .secondary)
        }
    }
}
