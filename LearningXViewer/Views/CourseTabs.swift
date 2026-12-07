import SwiftUI

// MARK: - 모듈

struct ModulesTab: View {
    @Environment(AppState.self) private var app
    let course: Course

    var body: some View {
        AsyncContent(key: "mod-\(course.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            var modules: [CourseModule] = try await client.getAll(
                "/api/v1/courses/\(course.id)/modules",
                [.init(name: "include[]", value: "items"), .init(name: "include[]", value: "content_details")])
            // 아이템이 많으면 items 가 생략되므로 따로 받아온다.
            for i in modules.indices where modules[i].items == nil {
                modules[i].items = try? await client.getAll(
                    "/api/v1/courses/\(course.id)/modules/\(modules[i].id)/items",
                    [.init(name: "include[]", value: "content_details")])
            }
            return modules
        } content: { modules in
            if modules.isEmpty {
                EmptyStateView(title: L("모듈이 없습니다"), systemImage: "square.stack.3d.up")
            } else {
                List {
                    ForEach(modules) { module in
                        Section {
                            ForEach(module.items ?? []) { item in
                                ModuleItemRow(course: course, item: item)
                            }
                        } header: {
                            HStack {
                                Text(module.name ?? L("모듈"))
                                if module.state == "locked" { Image(systemName: "lock.fill") }
                                if module.state == "completed" { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
                                Spacer()
                                if let u = module.unlockAt, u > Date() { Text(L("{0} 공개", Fmt.date(u))).font(.caption) }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct ModuleItemRow: View {
    @Environment(AppState.self) private var app
    let course: Course
    let item: ModuleItem

    private var icon: String {
        switch item.type {
        case "File": return "doc"
        case "Page": return "doc.richtext"
        case "Discussion": return "bubble.left.and.bubble.right"
        case "Assignment": return "doc.text"
        case "Quiz": return "questionmark.circle"
        case "ExternalUrl": return "link"
        case "ExternalTool": return "play.rectangle"
        default: return "circle"
        }
    }

    var body: some View {
        if item.type == "SubHeader" {
            Text(item.title ?? "").font(.subheadline.bold()).padding(.leading, CGFloat(item.indent ?? 0) * 18)
        } else {
            rowContainer
        }
    }

    private var label: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title ?? "-").lineLimit(2)
                if let due = item.contentDetails?.dueAt {
                    Text(L("마감 {0}", Fmt.date(due))).font(.caption).foregroundStyle(due < Date() ? Color.secondary : Color.orange)
                }
            }
            Spacer()
            if item.contentDetails?.lockedForUser == true { Image(systemName: "lock").foregroundStyle(.secondary) }
            if let req = item.completionRequirement {
                Image(systemName: req.completed == true ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(req.completed == true ? .green : .secondary)
                    .help(req.completed == true ? L("완료") : L("미완료 ({0})", req.type ?? ""))
            }
        }
        .padding(.leading, CGFloat(item.indent ?? 0) * 18)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var rowContainer: some View {
        switch item.type {
        case "Page":
            if let slug = item.pageUrl {
                NavigationLink { PageLoader(course: course, slug: slug) } label: { label }
            } else { browserButton }
        case "Assignment":
            if let id = item.contentId {
                NavigationLink { AssignmentLoader(course: course, assignmentId: id) } label: { label }
            } else { browserButton }
        case "Discussion":
            if let id = item.contentId {
                NavigationLink { DiscussionLoader(course: course, topicId: id) } label: { label }
            } else { browserButton }
        case "File":
            Button {
                if let id = item.contentId { Task { await FileActions.openFile(id: id) } }
            } label: { label }
            .buttonStyle(.plain)
        case "ExternalUrl":
            Button { app.open(item.externalUrl?.url ?? item.htmlUrl?.url) } label: { label }.buttonStyle(.plain)
        default:
            browserButton
        }
    }

    private var browserButton: some View {
        Button { app.open(item.htmlUrl?.url) } label: { label }
            .buttonStyle(.plain)
            .help(L("브라우저에서 열기"))
    }
}

// MARK: - 파일

struct FilesTab: View {
    @Environment(AppState.self) private var app
    let course: Course
    @State private var search = ""
    @State private var sortByDate = true
    @State private var busy: Set<Int> = []
    @State private var bulk: (done: Int, total: Int)?
    @State private var bulkError: String?

    struct Listing: Codable {
        let files: [CanvasFile]
        let folders: [Folder]
    }

    var body: some View {
        AsyncContent(key: "files-\(course.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            async let f: [CanvasFile] = client.getAll("/api/v1/courses/\(course.id)/files")
            async let d: [Folder] = (try? client.getAll("/api/v1/courses/\(course.id)/folders")) ?? []
            return Listing(files: try await f, folders: await d)
        } content: { listing in
            let folderNames = Dictionary(uniqueKeysWithValues: listing.folders.map { ($0.id, $0.fullName ?? $0.name ?? "") })
            let filtered = listing.files
                .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
                .sorted { sortByDate ? ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast)
                                     : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            VStack(spacing: 0) {
                HStack {
                    Picker(L("정렬"), selection: $sortByDate) {
                        Text(L("최근 수정순")).tag(true)
                        Text(L("이름순")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                    Text(L("{0}개 · {1}", listing.files.count, Fmt.bytes(listing.files.reduce(0) { $0 + ($1.size ?? 0) })))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if let bulk {
                        ProgressView(value: Double(bulk.done), total: Double(max(bulk.total, 1)))
                            .frame(width: 140)
                        Text("\(bulk.done)/\(bulk.total)").font(.caption.monospacedDigit())
                    }
                    Button {
                        NSWorkspace.shared.open(FileLocations.destination(course: course.cleanName, folderPath: nil, fileName: "x").deletingLastPathComponent())
                    } label: { Label(L("폴더 열기"), systemImage: "folder") }
                    Button {
                        Task { await downloadAll(listing.files, folderNames: folderNames) }
                    } label: { Label(L("전체 다운로드"), systemImage: "square.and.arrow.down.on.square") }
                    .disabled(bulk != nil || listing.files.isEmpty)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                if let bulkError {
                    Text(bulkError).font(.caption).foregroundStyle(.red).padding(.bottom, 6)
                }
                Divider()
                if listing.files.isEmpty {
                    EmptyStateView(title: L("파일이 없습니다"), systemImage: "folder")
                } else {
                    List(filtered) { file in
                        fileRow(file, folder: file.folderId.flatMap { folderNames[$0] })
                    }
                    .searchable(text: $search, prompt: L("파일 검색"))
                }
            }
        }
    }

    private func fileRow(_ file: CanvasFile, folder: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon(for: file)).foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).lineLimit(1)
                Text([folder?.replacingOccurrences(of: "course files", with: L("파일")), Fmt.bytes(file.size), Fmt.date(file.updatedAt)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if file.lockedForUser == true { Image(systemName: "lock").foregroundStyle(.secondary) }
            if busy.contains(file.id) {
                ProgressView().controlSize(.small)
            } else {
                Button(L("열기")) { run(file) { await FileActions.open(file) } }
                Button {
                    run(file) { _ = try? await FileActions.save(file, course: course.cleanName, folderPath: folder) }
                } label: { Image(systemName: "arrow.down.circle") }
                .help(L("다운로드 폴더에 저장"))
            }
        }
        .buttonStyle(.borderless)
        .contextMenu {
            Button(L("열기")) { run(file) { await FileActions.open(file) } }
            Button(L("다운로드 폴더에 저장")) { run(file) { _ = try? await FileActions.save(file, course: course.cleanName, folderPath: folder) } }
            Button(L("LMS에서 보기")) { app.open(app.webURL("/courses/\(course.id)/files/\(file.id)")) }
        }
    }

    private func run(_ file: CanvasFile, _ work: @escaping () async -> Void) {
        busy.insert(file.id)
        Task {
            await work()
            busy.remove(file.id)
        }
    }

    private func icon(for file: CanvasFile) -> String {
        let n = file.name.lowercased()
        if n.hasSuffix(".pdf") { return "doc.richtext" }
        if n.hasSuffix(".ppt") || n.hasSuffix(".pptx") || n.hasSuffix(".key") { return "rectangle.on.rectangle" }
        if n.hasSuffix(".doc") || n.hasSuffix(".docx") || n.hasSuffix(".hwp") || n.hasSuffix(".hwpx") { return "doc.text" }
        if n.hasSuffix(".xls") || n.hasSuffix(".xlsx") || n.hasSuffix(".csv") { return "tablecells" }
        if n.hasSuffix(".zip") || n.hasSuffix(".7z") || n.hasSuffix(".rar") { return "doc.zipper" }
        if file.mimeClass == "image" { return "photo" }
        if file.mimeClass == "video" { return "film" }
        if file.mimeClass == "audio" { return "waveform" }
        return "doc"
    }

    /// 과목 파일 일괄 다운로드 (동시 4개)
    private func downloadAll(_ files: [CanvasFile], folderNames: [Int: String]) async {
        let targets = files.filter { $0.lockedForUser != true }
        bulk = (0, targets.count)
        bulkError = nil
        var failed = 0
        let courseName = course.cleanName
        await withTaskGroup(of: Bool.self) { group in
            var iterator = targets.makeIterator()
            func addNext() -> Bool {
                guard let f = iterator.next() else { return false }
                let folder = f.folderId.flatMap { folderNames[$0] }
                group.addTask {
                    (try? await FileActions.save(f, course: courseName, folderPath: folder, reveal: false)) != nil
                }
                return true
            }
            for _ in 0..<4 { _ = addNext() }
            for await ok in group {
                if !ok { failed += 1 }
                bulk = ((bulk?.done ?? 0) + 1, targets.count)
                _ = addNext()
            }
        }
        bulk = nil
        if failed > 0 { bulkError = L("{0}개 파일을 받지 못했습니다.", failed) }
        NSWorkspace.shared.open(FileLocations.destination(course: courseName, folderPath: nil, fileName: "x").deletingLastPathComponent())
    }
}

// MARK: - 퀴즈

struct QuizzesTab: View {
    @Environment(AppState.self) private var app
    let course: Course

    var body: some View {
        AsyncContent(key: "quiz-\(course.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let list: [Quiz] = try await client.getAll("/api/v1/courses/\(course.id)/quizzes")
            return list
        } content: { list in
            if list.isEmpty {
                EmptyStateView(title: L("퀴즈가 없습니다"), systemImage: "questionmark.circle")
            } else {
                List(list.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }) { q in
                    NavigationLink {
                        HTMLDetailView(title: q.title ?? L("퀴즈"), subtitle: quizMeta(q), html: q.description ?? "", url: q.htmlUrl?.url)
                    } label: {
                        HStack {
                            Image(systemName: "questionmark.circle").foregroundStyle(Color.lxQuiz)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(q.title ?? L("퀴즈"))
                                Text(quizMeta(q)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let due = q.dueAt, due > Date() { DDayBadge(due: due) }
                            if q.lockedForUser == true { Image(systemName: "lock").foregroundStyle(.secondary) }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
    }

    private func quizMeta(_ q: Quiz) -> String {
        var parts: [String] = []
        parts.append(q.dueAt.map { L("마감 {0}", Fmt.date($0)) } ?? L("마감일 없음"))
        if let n = q.questionCount { parts.append(L("{0}문항", n)) }
        if let t = q.timeLimit { parts.append(L("제한 {0}분", t)) }
        if let a = q.allowedAttempts { parts.append(a < 0 ? L("무제한 응시") : L("응시 {0}회", a)) }
        if let p = q.pointsPossible { parts.append(L("{0}점", Fmt.score(p))) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 토론

struct DiscussionsTab: View {
    @Environment(AppState.self) private var app
    let course: Course

    var body: some View {
        AsyncContent(key: "disc-\(course.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let list: [DiscussionTopic] = try await client.getAll("/api/v1/courses/\(course.id)/discussion_topics")
            return list
        } content: { list in
            if list.isEmpty {
                EmptyStateView(title: L("토론이 없습니다"), systemImage: "bubble.left.and.bubble.right")
            } else {
                List(list) { t in
                    NavigationLink {
                        DiscussionDetailView(course: course, topic: t)
                    } label: {
                        HStack {
                            AnnouncementRow(topic: t)
                            if let n = t.discussionSubentryCount, n > 0 {
                                Badge(text: L("댓글 {0}", n), color: .secondary)
                            }
                            if let u = t.unreadCount, u > 0 { Badge(text: L("새 글 {0}", u), color: .blue) }
                        }
                    }
                }
            }
        }
    }
}

struct DiscussionLoader: View {
    @Environment(AppState.self) private var app
    let course: Course
    let topicId: Int

    var body: some View {
        AsyncContent(key: "disc-one-\(topicId)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let t: DiscussionTopic = try await client.get("/api/v1/courses/\(course.id)/discussion_topics/\(topicId)")
            return t
        } content: { t in
            DiscussionDetailView(course: course, topic: t)
        }
    }
}

struct DiscussionDetailView: View {
    @Environment(AppState.self) private var app
    let course: Course
    let topic: DiscussionTopic

    var body: some View {
        AsyncContent(key: "entries-\(topic.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let entries: [DiscussionEntry] = (try? await client.getAll(
                "/api/v1/courses/\(course.id)/discussion_topics/\(topic.id)/entries")) ?? []
            return entries
        } content: { entries in
            HTMLDetailView(
                title: topic.title ?? L("토론"),
                subtitle: L("{0} · {1} · 댓글 {2}", topic.authorName, Fmt.date(topic.postedAt), topic.discussionSubentryCount ?? entries.count),
                html: compose(entries),
                url: topic.htmlUrl?.url,
                attachments: topic.attachments ?? [],
                courseName: course.cleanName)
        }
    }

    private func compose(_ entries: [DiscussionEntry]) -> String {
        var html = topic.message ?? ""
        func render(_ e: DiscussionEntry, reply: Bool) {
            html += L("<div class='entry{0}'><div class='meta'><b>{1}</b> · {2}</div>{3}</div>", reply ? " reply" : "", (e.userName ?? "익명").htmlEscaped, Fmt.date(e.createdAt), e.message ?? "")
            for r in (e.recentReplies ?? []).reversed() { render(r, reply: true) }
        }
        if !entries.isEmpty { html += L("<h3>댓글 {0}</h3>", entries.count) }
        for e in entries.sorted(by: { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }) { render(e, reply: false) }
        return html
    }
}

// MARK: - 페이지

struct PagesTab: View {
    @Environment(AppState.self) private var app
    let course: Course

    var body: some View {
        AsyncContent(key: "pages-\(course.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let list: [WikiPage] = try await client.getAll("/api/v1/courses/\(course.id)/pages",
                                                          [.init(name: "sort", value: "updated_at"), .init(name: "order", value: "desc")])
            return list
        } content: { list in
            if list.isEmpty {
                EmptyStateView(title: L("페이지가 없습니다"), systemImage: "doc.richtext")
            } else {
                List(list) { p in
                    NavigationLink {
                        PageLoader(course: course, slug: p.url)
                    } label: {
                        HStack {
                            Image(systemName: p.frontPage == true ? "house" : "doc.richtext").foregroundStyle(.secondary)
                            Text(p.title ?? p.url)
                            Spacer()
                            Text(Fmt.date(p.updatedAt)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

struct PageLoader: View {
    @Environment(AppState.self) private var app
    let course: Course
    let slug: String

    var body: some View {
        AsyncContent(key: "page-\(course.id)-\(slug)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let page: WikiPage = try await client.get("/api/v1/courses/\(course.id)/pages/\(slug)")
            return page
        } content: { page in
            HTMLDetailView(title: page.title ?? slug, subtitle: L("{0} · 수정 {1}", course.cleanName, Fmt.date(page.updatedAt)),
                           html: page.body ?? "", url: page.htmlUrl?.url)
        }
    }
}
