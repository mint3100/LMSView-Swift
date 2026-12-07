import SwiftUI

/// 기존 크롬 확장 프로그램(LMS 요약)의 팝업 화면을 그대로 옮긴 LearningX 할 일 목록.
struct TodoView: View {
    @Environment(AppState.self) private var app
    @AppStorage("todoFilterVideo") private var showVideo = true
    @AppStorage("todoFilterAssignment") private var showAssignment = true
    @AppStorage("todoFilterQuiz") private var showQuiz = true
    @State private var showLogin = false

    var body: some View {
        Group {
            if !app.lxConnected {
                LXConnectPrompt(showLogin: $showLogin)
            } else {
                content
            }
        }
        .navigationTitle(L("할 일 (LearningX)"))
        .sheet(isPresented: $showLogin) { LXLoginSheet() }
    }

    private func visible(_ type: LXItemType) -> Bool {
        switch type {
        case .video: return showVideo
        case .assignment: return showAssignment
        case .quiz: return showQuiz
        case .other: return true
        }
    }

    /// 마감 빠른 순으로 정렬된 과목 그룹 (확장 프로그램과 같은 정렬)
    private var groups: [(LXTodoGroup, [LXTodoItem])] {
        app.lxActiveGroups.map { g in
            let sorted = g.todoList.sorted { a, b in
                switch (a.due, b.due) {
                case let (x?, y?): return x < y
                case (nil, _?): return false
                case (_?, nil): return true
                default: return false
                }
            }
            return (g, sorted)
        }
        .sorted { a, b in
            switch (a.1.first?.due, b.1.first?.due) {
            case let (x?, y?): return x < y
            case (nil, _?): return false
            case (_?, nil): return true
            default: return false
            }
        }
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                toolbarRow
                if let err = app.lxError {
                    HStack {
                        Label(err, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        Spacer()
                        Button(L("다시 로그인")) { showLogin = true }
                    }
                    .padding(10)
                    .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                summary
                filters
                if app.lxLoading && app.lxTodos.isEmpty {
                    ProgressView(L("데이터를 탐색 중입니다...")).frame(maxWidth: .infinity).padding(40)
                } else if app.lxActiveGroups.isEmpty {
                    Label(L("현재 완료해야 할 과제나 영상이 없습니다."), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.lxAssignment)
                        .font(.title3)
                        .frame(maxWidth: .infinity)
                        .padding(40)
                } else {
                    ForEach(groups, id: \.0.courseId) { group, items in
                        let shown = items.filter { visible($0.kind) }
                        if !shown.isEmpty {
                            TodoCourseGroup(group: group, items: shown)
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private var toolbarRow: some View {
        @Bindable var app = app
        return HStack {
            if !app.lxTerms.isEmpty {
                Picker(L("학기"), selection: $app.lxTermId) {
                    ForEach(app.lxTerms) { term in
                        Text(term.name ?? L("학기 {0}", term.id)).tag(Optional(term.id))
                    }
                }
                .frame(maxWidth: 260)
                .onChange(of: app.lxTermId) { _, _ in
                    Task { await app.refreshLearningX() }
                }
            }
            Spacer()
            if let t = app.lxLastRefresh {
                Text(L("조회: {0}", Fmt.timeOnly.string(from: t))).font(.caption).foregroundStyle(.secondary)
            }
            Button {
                Task { await app.fetchAllProgress() }
            } label: {
                Label(L("진도율 모두 조회"), systemImage: "chart.bar")
            }
            .disabled(app.lxCount(.video) == 0)
            Button {
                Task { await app.refreshLearningX() }
            } label: {
                if app.lxLoading { ProgressView().controlSize(.small) } else { Label(L("새로고침"), systemImage: "arrow.clockwise") }
            }
        }
    }

    private var summary: some View {
        LXSummaryRow()
    }

    private var filters: some View {
        HStack(spacing: 18) {
            Toggle(isOn: $showVideo) { Label(L("영상"), systemImage: LXItemType.video.icon).foregroundStyle(Color.lxVideo) }
            Toggle(isOn: $showAssignment) { Label(L("과제"), systemImage: LXItemType.assignment.icon).foregroundStyle(Color.lxAssignment) }
            Toggle(isOn: $showQuiz) { Label(L("퀴즈"), systemImage: LXItemType.quiz.icon).foregroundStyle(Color.lxQuiz) }
            Spacer()
        }
        .toggleStyle(.checkbox)
    }
}

struct TodoCourseGroup: View {
    @Environment(AppState.self) private var app
    let group: LXTodoGroup
    let items: [LXTodoItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if let id = group.courseId.int { CourseDot(id: id, size: 10) }
                Text(app.lxCourseName(group.courseId)).font(.headline)
                Spacer()
                Text(L("{0}건", items.count)).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.bottom, 8)
            ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                TodoItemRow(courseId: group.courseId, item: item)
                if idx < items.count - 1 { Divider() }
            }
        }
        .padding(14)
        .cardSurface()
    }
}

struct TodoItemRow: View {
    @Environment(AppState.self) private var app
    let courseId: FlexibleID
    let item: LXTodoItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                app.open(app.lxURL(for: item, courseId: courseId))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: item.kind.icon).foregroundStyle(Color.lx(item.kind))
                    Text(item.kind.label).fontWeight(.bold)
                    Text(item.displayTitle).multilineTextAlignment(.leading)
                    Image(systemName: "arrow.up.right.square").font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(app.lxURL(for: item, courseId: courseId)?.absoluteString ?? "")

            HStack(spacing: 6) {
                Image(systemName: "clock").foregroundStyle(.secondary)
                if let due = item.due {
                    Text(L("{0} 까지", Fmt.shortDate.string(from: due))).foregroundStyle(.secondary)
                    CountdownText(due: due)
                } else {
                    Text(L("마감일 없음")).foregroundStyle(.secondary)
                }
            }
            .font(.caption)

            if item.kind == .video, let id = item.targetId {
                if let cid = courseId.int,
                   let att = app.attendance[cid]?.first(where: { $0.itemId == id }), att.isVideo {
                    VideoActions(item: att, showProgress: true)
                } else {
                    ProgressLine(courseId: courseId, itemId: id)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 동영상 진도율 캡슐 (확장 프로그램의 '진도율 조회'). 누르면 조회/새로고침.
struct ProgressLine: View {
    @Environment(AppState.self) private var app
    let courseId: FlexibleID
    let itemId: String

    var body: some View {
        let state = app.lxProgress[app.progressKey(courseId: courseId, itemId: itemId)]
        Group {
            switch state {
            case nil:
                Button(action: refresh) {
                    Label(L("진도율"), systemImage: "chart.bar.fill")
                }
                .buttonStyle(.pill(.secondary))
                .help(L("동영상 진도율 조회"))
            case .loading?:
                PillContainer(tint: .secondary) {
                    ProgressView().controlSize(.mini)
                    Text(L("조회 중"))
                }
            case .loaded(let p)?:
                let tint: Color = p.completed ? .lxAssignment : .lxQuiz
                Button(action: refresh) {
                    HStack(spacing: 5) {
                        if p.completed {
                            Image(systemName: "checkmark.circle.fill").imageScale(.small)
                        } else {
                            RingProgress(value: Double(p.percent) / 100, tint: tint)
                        }
                        Text("\(p.percent)%")
                        Text(L("{0}/{1}분", Int(p.progress / 60), Int(p.duration / 60))).fontWeight(.regular).opacity(0.8)
                    }
                }
                .buttonStyle(.pill(tint))
                .help(p.completed ? L("시청 완료 · 눌러서 새로고침") : L("시청 중 · 눌러서 새로고침"))
            case .failed(let msg)?:
                Button(action: refresh) {
                    Label(L("진도율 조회 실패"), systemImage: "exclamationmark.circle.fill")
                }
                .buttonStyle(.pill(.red))
                .help(msg)
            }
        }
    }

    private func refresh() {
        Task { await app.fetchProgress(courseId: courseId, itemId: itemId) }
    }
}

struct LXConnectPrompt: View {
    @Environment(AppState.self) private var app
    @Binding var showLogin: Bool
    @State private var manualToken = ""

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "play.rectangle.on.rectangle")
                .font(.system(size: 46))
                .foregroundStyle(Color.lxVideo)
            Text(L("LearningX 연결이 필요합니다")).font(.title2.bold())
            Text(L("동영상 강의·과제·퀴즈 할 일 목록과 진도율은 LMS 로그인 세션(xn_api_token)으로 조회합니다.\nLMS에 다시 로그인하면 자동으로 연결됩니다."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button {
                showLogin = true
            } label: {
                Label(L("LMS 로그인으로 연결"), systemImage: "person.badge.key")
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)

            if UserDefaults.standard.bool(forKey: "developerMode") {
            DisclosureGroup(L("토큰 직접 입력 (고급)")) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("브라우저 개발자 도구 → 애플리케이션 → 쿠키에서 xn_api_token 값을 복사해 붙여넣으세요."))
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        SecureField("xn_api_token", text: $manualToken).textFieldStyle(.roundedBorder)
                        Button(L("저장")) { app.setLXToken(manualToken) }
                            .disabled(manualToken.isEmpty)
                    }
                }
                .padding(.top, 6)
            }
            .frame(width: 460)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


/// 동영상/과제/퀴즈 개수 카드. 다른 통계 카드(StatTile)와 같은 모양이며, 0개면 아이콘만 회색. (Windows 버전과 동일)
/// onTap 이 있으면 카드 전체가 버튼이 된다 (대시보드 → 할 일 화면).
struct LXSummaryRow: View {
    @Environment(AppState.self) private var app
    var onTap: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            ForEach([LXItemType.video, .assignment, .quiz]) { type in
                let n = app.lxCount(type)
                let tile = StatTile(title: type.summaryLabel, value: "\(n)", systemImage: type.icon,
                                    color: n > 0 ? Color.lx(type) : Color.lxInactive)
                if let onTap {
                    Button(action: onTap) { tile.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .help(L("LearningX 할 일 보기"))
                } else {
                    tile
                }
            }
        }
    }
}
