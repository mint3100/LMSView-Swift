import SwiftUI

enum SidebarItem: Hashable {
    case dashboard, todos, attendance, downloads, calendar, grades, inbox, debug
    case course(Int)
}

struct MainView: View {
    @Environment(AppState.self) private var app
    @State private var selection: SidebarItem? = .dashboard
    @AppStorage("debugMode") private var debugMode = false
    @AppStorage("developerMode") private var developerMode = false
    @Environment(\.openWindow) private var openWindow
    @State private var theme = ThemeSettings.shared

    var body: some View {
        NavigationSplitView {
            SidebarList(selection: $selection)
                .navigationSplitViewColumnWidth(min: 210, ideal: 250, max: 340)   // 열의 마지막 수식어여야 적용된다
        } detail: {
            NavigationStack {
                detail
            }
            .id(selection)
            .scrollContentBackground(theme.hasBackground ? .hidden : .automatic)
            .background { ThemeBackground() }
            .frame(minHeight: 560)
            .navigationSplitViewColumnWidth(min: 700, ideal: 990)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    app.openLMS()
                } label: {
                    Label(L("LMS 가기"), systemImage: "globe")
                }
                .help(L("브라우저에서 LMS 열기"))

                Button {
                    Task { await app.refreshAll() }
                } label: {
                    if app.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(L("새로고침"), systemImage: "arrow.clockwise")
                    }
                }
                .help(L("모든 내용 새로고침 (⌘R)"))
                .disabled(app.isRefreshing)
            }
        }
        .sheet(isPresented: Binding(get: { app.showLXLogin }, set: { app.showLXLogin = $0 })) { LXLoginSheet(createToken: app.loginCreatesToken) }
        .onChange(of: app.requestedSelection) { _, s in
            if let s { selection = s; app.requestedSelection = nil }
        }
        .onChange(of: app.pendingRequest) { _, r in process(r) }
        .onAppear {
            if let s = app.requestedSelection { selection = s; app.requestedSelection = nil }
            process(app.pendingRequest)
        }
    }

    /// MCP 가 요청한 재생 창 열기
    private func process(_ r: AppRequest?) {
        guard let r else { return }
        app.pendingRequest = nil
        if let t = r.lecture { openWindow(id: "lecture", value: t) }
        if let t = r.video { openWindow(id: "video", value: t) }
    }

    @ViewBuilder private var detail: some View {
        switch selection ?? .dashboard {
        case .dashboard: DashboardView(selection: $selection)
        case .todos: TodoView()
        case .attendance: AttendanceView(selection: $selection)
        case .downloads: VideoLibraryView()
        case .calendar: CalendarView()
        case .grades: GradesOverviewView(selection: $selection)
        case .inbox: InboxView()
        case .debug: DebugLogView()
        case .course(let id):
            if let course = app.course(id) {
                CourseDetailView(course: course)
            } else {
                EmptyStateView(title: L("과목을 찾을 수 없습니다"), systemImage: "questionmark.folder")
            }
        }
    }
}

struct SidebarFooter: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack {
                Image(systemName: "person.crop.circle.fill").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.profile?.name ?? L("불러오는 중…")).font(.callout.weight(.medium)).lineLimit(1)
                    Text(app.baseURL?.host ?? "").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                SettingsLink {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help(L("설정"))
            }
            HStack(spacing: 6) {
                if app.isOffline {
                    Label(L("오프라인 · 저장된 데이터"), systemImage: "wifi.slash").foregroundStyle(.orange)
                } else if let err = app.errorMessage {
                    Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(.red).lineLimit(2)
                } else if let t = app.lastRefresh {
                    Text(L("업데이트: {0}", Fmt.timeOnly.string(from: t))).foregroundStyle(.secondary)
                }
                Spacer()
                Circle().fill(app.lxConnected ? (app.lxError == nil ? Color.green : Color.orange) : Color.gray)
                    .frame(width: 6, height: 6)
                Text("LearningX").foregroundStyle(.secondary)
            }
            .font(.caption2)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}


/// 사이드바 목록
private struct SidebarList: View {
    @Environment(AppState.self) private var app
    @Binding var selection: SidebarItem?
    @AppStorage("debugMode") private var debugMode = false
    @AppStorage("developerMode") private var developerMode = false

    var body: some View {
        List(selection: $selection) {
            Section(L("개요")) {
                Label(L("대시보드"), systemImage: "square.grid.2x2").tag(SidebarItem.dashboard)
                Label(L("할 일 (LearningX)"), systemImage: "checklist")
                    .badge(app.lxTodoCount)
                    .tag(SidebarItem.todos)
                Label(L("출석 현황"), systemImage: "person.badge.clock")
                    .badge(app.attendanceSummary.absent)
                    .tag(SidebarItem.attendance)
                Label(L("강의 영상"), systemImage: "play.rectangle.on.rectangle")
                    .badge(VideoDownloads.shared.activeCount)
                    .tag(SidebarItem.downloads)
                Label(L("캘린더"), systemImage: "calendar").tag(SidebarItem.calendar)
                Label(L("성적"), systemImage: "chart.bar.xaxis").tag(SidebarItem.grades)
                Label(L("받은 편지함"), systemImage: "tray").tag(SidebarItem.inbox)
                if debugMode && developerMode {
                    Label(L("디버그 로그"), systemImage: "ladybug").tag(SidebarItem.debug)
                }
            }
            Section(L("수강 과목 ({0})", app.courses.count)) {
                ForEach(app.courses) { course in
                    HStack(spacing: 8) {
                        CourseDot(id: course.id)
                        Text(course.cleanName).lineLimit(1)
                        Spacer(minLength: 0)
                        let pending = app.weekPendingByCourse[course.id] ?? 0
                        if pending > 0 {
                            Text("\(pending)").font(.caption2.bold()).foregroundStyle(.orange)
                        }
                    }
                    .help(course.displayName)
                    .tag(SidebarItem.course(course.id))
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { SidebarFooter() }
        // 사이드바 열은 레이아웃마다 최소 크기를 다시 잰다. 열린 frame 을 주면 모든 행을 측정하지 않는다.
        // (열의 실제 폭은 바깥의 navigationSplitViewColumnWidth 가 정한다)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}
