import SwiftUI

// MARK: - 과목 > 게시판 (LearningX 게시판)

struct BoardsTab: View {
    @Environment(AppState.self) private var app
    let course: Course

    @State private var selectedBoard: Int?

    var body: some View {
        if !app.lxConnected {
            EmptyStateView(title: L("LearningX 연결이 필요합니다"), systemImage: "list.bullet.rectangle",
                           message: L("게시판은 LearningX 세션으로 읽습니다. 설정에서 LMS에 로그인하세요."))
        } else {
            AsyncContent(key: "boards-\(course.id)") {
                guard let client = app.client else { throw LMSError.invalidToken }
                return try await client.boards(courseId: course.id, cache: false)
            } content: { boards in
                if boards.isEmpty {
                    EmptyStateView(title: L("게시판이 없습니다"), systemImage: "list.bullet.rectangle")
                } else {
                    HStack(spacing: 0) {
                        boardList(boards)
                            .frame(width: 210)
                        Divider()
                        if let board = boards.first(where: { $0.id == selectedBoard }) ?? boards.first {
                            BoardPostList(course: course, board: board)
                                .id(board.id)
                        }
                    }
                }
            }
        }
    }

    private func boardList(_ boards: [LXBoard]) -> some View {
        let current = selectedBoard ?? boards.first?.id
        return List(selection: Binding(get: { current }, set: { selectedBoard = $0 })) {
            ForEach(boards) { b in
                HStack(spacing: 8) {
                    Image(systemName: icon(for: b)).foregroundStyle(.secondary).frame(width: 16)
                    Text(b.title).lineLimit(1)
                    Spacer()
                    let unread = app.boardsByCourse[course.id]?.first { $0.id == b.id }?.unread ?? b.unread
                    if unread > 0 { Badge(text: "\(unread)", color: .blue) }
                }
                .tag(b.id)
            }
        }
        .listStyle(.sidebar)
    }

    private func icon(for b: LXBoard) -> String {
        switch b.kind {
        case "notice": return "megaphone"
        case "qna": return "questionmark.bubble"
        default: return "list.bullet.rectangle"
        }
    }
}

struct BoardPostList: View {
    @Environment(AppState.self) private var app
    let course: Course
    let board: LXBoard

    @State private var page = 1
    @State private var search = ""
    @State private var submitted = ""
    @State private var field: LXBoardSearchField = .title
    @State private var unreadOnly = false
    @State private var result: LXBoardPostPage?
    @State private var error: Error?
    @State private var loading = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("", selection: $field) {
                    Text(L("제목")).tag(LXBoardSearchField.title)
                    Text(L("내용")).tag(LXBoardSearchField.content)
                    Text(L("작성자")).tag(LXBoardSearchField.writer)
                }
                .labelsHidden()
                .frame(width: 90)
                TextField(L("게시판 검색"), text: $search)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { submitted = search; page = 1 }
                Toggle(L("안 읽은 글만"), isOn: $unreadOnly)
                    .toggleStyle(.checkbox)
                Spacer()
                OpenBoardInLMSButton(courseId: course.id)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            Divider()
            content
            if let result, result.lastPage > 1 {
                Divider()
                HStack {
                    Button { page -= 1 } label: { Image(systemName: "chevron.left") }.disabled(page <= 1)
                    Text("\(page) / \(result.lastPage)").font(.callout.monospacedDigit())
                    Button { page += 1 } label: { Image(systemName: "chevron.right") }.disabled(page >= result.lastPage)
                }
                .buttonStyle(.borderless)
                .padding(.vertical, 6)
            }
        }
        .task(id: "\(page)|\(submitted)|\(field.rawValue)|\(unreadOnly)|\(app.reloadToken)") { await load() }
    }

    @ViewBuilder private var content: some View {
        if let error, result == nil {
            ErrorStateView(error: error) { Task { await load() } }
        } else if let result {
            if result.items.isEmpty {
                EmptyStateView(title: submitted.isEmpty ? L("글이 없습니다") : L("검색 결과가 없습니다"), systemImage: "doc.text")
            } else {
                List(result.items) { post in
                    NavigationLink {
                        BoardPostDetailView(course: course, board: board, post: post)
                    } label: {
                        BoardPostRow(post: post, unread: app.isUnread(post))
                    }
                }
            }
        } else {
            ProgressView(L("불러오는 중…")).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func load() async {
        guard let client = app.client else { return }
        loading = true
        defer { loading = false }
        do {
            result = try await client.boardPosts(courseId: course.id, boardId: board.id, page: page, keyword: submitted,
                                                 field: field, unreadOnly: unreadOnly, cache: false)
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = error
        }
    }
}

struct BoardPostRow: View {
    let post: LXBoardPost
    let unread: Bool
    var subtitlePrefix: [String] = []

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(unread ? Color.blue : Color.clear)
                .frame(width: 7, height: 7)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if post.isNotice == true { Badge(text: L("공지"), color: .orange) }
                    if (post.depth ?? 0) > 0 { Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary) }
                    if post.isSecret == true { Image(systemName: "lock").foregroundStyle(.secondary) }
                    Text(post.title).lineLimit(1).fontWeight(unread ? .semibold : .regular)
                }
                Text((subtitlePrefix + [post.userName, post.postedAt.map(Fmt.relative)].compactMap { $0 }).joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if (post.commentCount ?? 0) > 0 {
                Label("\(post.commentCount ?? 0)", systemImage: "bubble.left").font(.caption).foregroundStyle(.secondary)
            }
            if (post.attachmentCount ?? 0) > 0 { Image(systemName: "paperclip").foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct BoardPostDetailView: View {
    @Environment(AppState.self) private var app
    let courseId: Int
    let courseName: String?
    let board: LXBoard
    let post: LXBoardPost

    init(course: Course, board: LXBoard, post: LXBoardPost) {
        self.init(courseId: course.id, courseName: course.cleanName, board: board, post: post)
    }

    init(courseId: Int, courseName: String?, board: LXBoard, post: LXBoardPost) {
        self.courseId = courseId
        self.courseName = courseName
        self.board = board
        self.post = post
    }

    var body: some View {
        AsyncContent(key: "board-post-\(post.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            return try await client.boardPost(courseId: courseId, boardId: board.id, postId: post.id)
        } content: { d in
            HTMLDetailView(
                title: d.title,
                subtitle: [courseName, board.title, d.userName, Fmt.date(d.postedAt)].compactMap { $0 }.joined(separator: " · "),
                html: d.htmlWithComments,
                url: d.postUrl.flatMap(URL.init(string:)),
                attachments: d.attachmentList,
                courseName: courseName)
        }
        .onAppear { app.markBoardPostRead(courseId: courseId, boardId: board.id, post: post) }
    }
}

/// 과목의 LearningX 게시판을 브라우저로 열기
struct OpenBoardInLMSButton: View {
    @Environment(AppState.self) private var app
    let courseId: Int

    var body: some View {
        Button {
            Task {
                guard let client = app.client else { return }
                app.open(await client.boardWebURL(courseId: courseId))
            }
        } label: {
            Label(L("LMS에서 열기"), systemImage: "safari")
        }
    }
}
