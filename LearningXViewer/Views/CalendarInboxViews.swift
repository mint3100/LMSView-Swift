import SwiftUI

// MARK: - 캘린더

struct CalendarView: View {
    @Environment(AppState.self) private var app
    @State private var rangeDays = 30
    @State private var includePast = false

    struct Entry: Identifiable, Hashable {
        let id: String
        let title: String
        let date: Date
        let end: Date?
        let allDay: Bool
        let courseId: Int?
        let courseName: String
        let kind: String
        let icon: String
        let color: Color
        let location: String?
        let url: URL?
    }

    var body: some View {
        AsyncContent(key: "cal-\(rangeDays)-\(includePast)-\(app.lxTodoCount)") {
            try await loadEntries()
        } content: { entries in
            let byDay = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.date) }
            let days = byDay.keys.sorted()
            if entries.isEmpty {
                EmptyStateView(title: L("일정이 없습니다"), systemImage: "calendar")
            } else {
                List {
                    ForEach(days, id: \.self) { day in
                        Section {
                            ForEach((byDay[day] ?? []).sorted { $0.date < $1.date }) { e in
                                row(e)
                            }
                        } header: {
                            HStack {
                                Text(Fmt.dayHeader.string(from: day))
                                if Calendar.current.isDateInToday(day) { Badge(text: L("오늘"), color: .red) }
                                if Calendar.current.isDateInTomorrow(day) { Badge(text: L("내일"), color: .orange) }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(L("캘린더"))
        .toolbar {
            ToolbarItemGroup {
                Picker(L("기간"), selection: $rangeDays) {
                    Text(L("1주")).tag(7)
                    Text(L("2주")).tag(14)
                    Text(L("1개월")).tag(30)
                    Text(L("3개월")).tag(90)
                }
                .pickerStyle(.segmented)
                Toggle(L("지난 일정"), isOn: $includePast)
                Menu {
                    Button(L("다가오는 마감을 .ics 파일로 내보내기")) { ICSExporter.save(app.upcomingDeadlines) }
                    Button(L("Apple 캘린더에 LMS 캘린더 구독하기")) { subscribe() }
                        .disabled(app.profile?.calendar?.ics == nil)
                    Button(L("구독 주소 복사 (Outlook·Google 캘린더용)")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(app.profile?.calendar?.ics ?? "", forType: .string)
                    }
                    .disabled(app.profile?.calendar?.ics == nil)
                } label: {
                    Label(L("내보내기"), systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    private func row(_ e: Entry) -> some View {
        Button {
            app.open(e.url)
        } label: {
            HStack(spacing: 10) {
                Text(e.allDay ? L("종일") : Fmt.timeOnly.string(from: e.date))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .leading)
                RoundedRectangle(cornerRadius: 2).fill(e.courseId.map(Color.course) ?? .gray).frame(width: 4, height: 30)
                Image(systemName: e.icon).foregroundStyle(e.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.title).lineLimit(1)
                    Text([e.kind, e.courseName, e.location].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if e.date > Date() { DDayBadge(due: e.date) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func subscribe() {
        guard let ics = app.profile?.calendar?.ics,
              var comps = URLComponents(string: ics) else { return }
        comps.scheme = "webcal"
        if let url = comps.url { NSWorkspace.shared.open(url) }
    }

    private func loadEntries() async throws -> [Entry] {
        guard let client = app.client else { throw LMSError.invalidToken }
        let now = Date()
        let start = includePast ? now.addingTimeInterval(-Double(rangeDays) * 86_400) : Calendar.current.startOfDay(for: now)
        let end = now.addingTimeInterval(Double(rangeDays) * 86_400)
        var codes = app.courses.map { "course_\($0.id)" }
        if let pid = app.profile?.id { codes.append("user_\(pid)") }
        let chunks = stride(from: 0, to: codes.count, by: 10).map { Array(codes[$0..<min($0 + 10, codes.count)]) }

        var events: [CalendarEventItem] = []
        try await withThrowingTaskGroup(of: [CalendarEventItem].self) { group in
            for chunk in chunks {
                for type in ["event", "assignment"] {
                    group.addTask {
                        var q = chunk.map { URLQueryItem(name: "context_codes[]", value: $0) }
                        q += [.init(name: "type", value: type),
                              .init(name: "start_date", value: Fmt.isoString(start)),
                              .init(name: "end_date", value: Fmt.isoString(end))]
                        return try await client.getAll("/api/v1/calendar_events", q, maxPages: 10)
                    }
                }
            }
            for try await part in group { events += part }
        }

        var entries: [Entry] = events.compactMap { ev in
            guard let date = ev.startAt ?? ev.assignment?.dueAt else { return nil }
            let course = app.course(ev.courseId)
            let isAssignment = ev.type == "assignment"
            return Entry(id: "cal.\(ev.id.value)", title: ev.title ?? L("일정"), date: date, end: ev.endAt,
                         allDay: ev.allDay ?? false, courseId: course?.id, courseName: course?.cleanName ?? L("개인 일정"),
                         kind: isAssignment ? L("과제 마감") : L("일정"), icon: isAssignment ? "doc.text.fill" : "calendar",
                         color: isAssignment ? .lxAssignment : .blue, location: ev.locationName,
                         url: ev.htmlUrl?.url)
        }
        // LearningX 할 일(동영상 등)도 함께 표시
        let seen = Set(entries.map { "\($0.courseId ?? 0)|\($0.title)" })
        for d in app.lxDeadlines where d.due >= start && d.due <= end && !seen.contains("\(d.courseId)|\(d.title)") {
            if case .learningX(let t) = d.source {
                entries.append(Entry(id: d.id, title: d.title, date: d.due, end: nil, allDay: false, courseId: d.courseId,
                                     courseName: d.courseName, kind: L("{0} 마감", t.label), icon: t.icon, color: .lx(t),
                                     location: nil, url: d.url))
            }
        }
        var unique: [String: Entry] = [:]
        for e in entries { unique[e.id] = e }
        return Array(unique.values)
    }
}

// MARK: - 받은 편지함

struct InboxView: View {
    @Environment(AppState.self) private var app
    @State private var scope = ""

    var body: some View {
        AsyncContent(key: "inbox-\(scope)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            var q: [URLQueryItem] = []
            if !scope.isEmpty { q.append(.init(name: "scope", value: scope)) }
            let list: [Conversation] = try await client.getAll("/api/v1/conversations", q, maxPages: 3)
            return list
        } content: { list in
            if list.isEmpty {
                EmptyStateView(title: L("메시지가 없습니다"), systemImage: "tray")
            } else {
                List(list) { c in
                    NavigationLink {
                        ConversationDetailView(conversation: c)
                    } label: {
                        HStack(alignment: .top) {
                            Circle().fill(c.isUnread ? Color.blue : .clear).frame(width: 7, height: 7).padding(.top, 6)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text((c.participants ?? []).compactMap(\.name).prefix(3).joined(separator: ", "))
                                        .fontWeight(c.isUnread ? .semibold : .regular).lineLimit(1)
                                    Spacer()
                                    Text(c.lastMessageAt.map(Fmt.relative) ?? "").font(.caption).foregroundStyle(.secondary)
                                }
                                Text(c.subject.flatMap { $0.isEmpty ? nil : $0 } ?? L("(제목 없음)")).lineLimit(1)
                                Text(c.lastMessage ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                if let ctx = c.contextName { Text(ctx).font(.caption2).foregroundStyle(.tertiary) }
                            }
                            if c.starred == true { Image(systemName: "star.fill").foregroundStyle(.yellow) }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .navigationTitle(L("받은 편지함"))
        .toolbar {
            Picker(L("범위"), selection: $scope) {
                Text(L("전체")).tag("")
                Text(L("안 읽음")).tag("unread")
                Text(L("별표")).tag("starred")
                Text(L("보낸 메시지")).tag("sent")
            }
            .pickerStyle(.segmented)
        }
    }
}

struct ConversationDetailView: View {
    @Environment(AppState.self) private var app
    let conversation: Conversation
    @State private var reply = ""
    @State private var sending = false
    @State private var sendError: String?
    @State private var refresh = 0

    var body: some View {
        AsyncContent(key: "conv-\(conversation.id)-\(refresh)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let full: Conversation = try await client.get("/api/v1/conversations/\(conversation.id)", cache: true)
            return full
        } content: { full in
            VStack(spacing: 0) {
                HTMLDetailView(
                    title: full.subject.flatMap { $0.isEmpty ? nil : $0 } ?? L("(제목 없음)"),
                    subtitle: [(full.participants ?? []).compactMap(\.name).joined(separator: ", "), full.contextName]
                        .compactMap { $0 }.joined(separator: " · "),
                    html: compose(full),
                    url: app.webURL("/conversations"),
                    attachments: (full.messages ?? []).flatMap { $0.attachments ?? [] })
                Divider()
                HStack(alignment: .bottom) {
                    TextField(L("답장 쓰기…"), text: $reply, axis: .vertical)
                        .lineLimit(1...5)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        send()
                    } label: {
                        if sending { ProgressView().controlSize(.small) } else { Label(L("보내기"), systemImage: "paperplane.fill") }
                    }
                    .disabled(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                }
                .padding(12)
                if let sendError { Text(sendError).font(.caption).foregroundStyle(.red).padding(.bottom, 8) }
            }
        }
    }

    private func compose(_ c: Conversation) -> String {
        let names = Dictionary(uniqueKeysWithValues: (c.participants ?? []).map { ($0.id, $0.name ?? "") })
        return (c.messages ?? []).sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }.map { m in
            let body = (m.body ?? "").htmlEscaped.replacingOccurrences(of: "\n", with: "<br>")
            return "<div class='entry'><div class='meta'><b>\((names[m.authorId ?? -1] ?? "?").htmlEscaped)</b> · \(Fmt.date(m.createdAt))</div>\(body)</div>"
        }.joined()
    }

    private func send() {
        guard let client = app.client else { return }
        sending = true
        sendError = nil
        let text = reply
        Task {
            do {
                let _: Conversation = try await client.post("/api/v1/conversations/\(conversation.id)/add_message",
                                                            form: [("body", text)])
                reply = ""
                refresh += 1
            } catch {
                sendError = error.localizedDescription
            }
            sending = false
        }
    }
}

// MARK: - 디버그 로그

struct DebugLogView: View {
    @State private var log = DebugLog.shared

    var body: some View {
        VStack(spacing: 0) {
            if log.entries.isEmpty {
                EmptyStateView(title: L("로그가 없습니다"), systemImage: "ladybug", message: L("새로고침하면 통신 기록이 여기에 쌓입니다."))
            } else {
                ScrollViewReader { proxy in
                    List(log.entries) { e in
                        HStack(alignment: .top, spacing: 8) {
                            Text(Fmt.timeOnly.string(from: e.date)).foregroundStyle(.secondary)
                            Text(e.message).foregroundStyle(e.level == .error ? .red : .primary).textSelection(.enabled)
                        }
                        .font(.system(.caption, design: .monospaced))
                        .id(e.id)
                    }
                    .onChange(of: log.entries.count) { _, _ in
                        if let last = log.entries.last { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
        }
        .navigationTitle(L("디버그 로그"))
        .toolbar {
            Button(L("복사")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(log.text, forType: .string)
            }
            Button(L("지우기")) { log.clear() }
        }
    }
}
