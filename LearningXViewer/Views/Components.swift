import SwiftUI
import WebKit

// MARK: - 비동기 로더

enum LoadState<T> {
    case loading
    case failed(Error)
    case loaded(T)
}

/// 데이터를 불러와 표시하는 공통 뷰. AppState.reloadToken 이 바뀌면 자동으로 다시 불러온다.
/// 탭을 다시 열 때 바로 보여주기 위한 메모리 캐시 (뒤에서 다시 받아와 갱신)
@MainActor
enum ViewCache {
    static var store: [String: Any] = [:]
}

struct AsyncContent<T, Content: View>: View {
    let key: String
    let load: () async throws -> T
    var content: (T) -> Content

    @Environment(AppState.self) private var app
    @State private var state: LoadState<T>

    init(key: String, load: @escaping () async throws -> T, @ViewBuilder content: @escaping (T) -> Content) {
        self.key = key
        self.load = load
        self.content = content
        if let cached = ViewCache.store[key] as? T {
            _state = State(initialValue: .loaded(cached))
        } else {
            _state = State(initialValue: .loading)
        }
    }

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView(L("불러오는 중…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let error):
                ErrorStateView(error: error) { Task { await run() } }
            case .loaded(let value):
                content(value)
            }
        }
        .task(id: "\(key)#\(app.reloadToken)") { await run() }
    }

    private func run() async {
        if case .loaded = state {} else { state = .loading }
        do {
            let value = try await load()
            ViewCache.store[key] = value
            state = .loaded(value)
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            state = .failed(error)
        }
    }
}

struct ErrorStateView: View {
    let error: Error
    var retry: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label((error as? LMSError)?.isPermissionProblem == true ? L("볼 수 없는 메뉴") : L("불러오지 못했습니다"),
                  systemImage: (error as? LMSError)?.isPermissionProblem == true ? "lock" : "exclamationmark.triangle")
        } description: {
            Text(error.localizedDescription)
        } actions: {
            if let retry { Button(L("다시 시도"), action: retry) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EmptyStateView: View {
    let title: String
    var systemImage: String = "tray"
    var message: String? = nil

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message { Text(message) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 작은 UI 조각

struct Badge: View {
    let text: String
    var color: Color = .accentColor

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

struct CourseDot: View {
    let id: Int
    var size: CGFloat = 8
    var body: some View { Circle().fill(Color.course(id)).frame(width: size, height: size) }
}

struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).textSelection(.enabled)
        }
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    var systemImage: String? = nil
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let systemImage { Image(systemName: systemImage).foregroundStyle(.secondary) }
                Text(title).font(.headline)
                Spacer()
                trailing
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let systemImage: String
    var color: Color = .accentColor

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.title2.bold()).monospacedDigit()
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .cardSurface()
    }
}

/// 1초마다 갱신되는 카운트다운 (확장 프로그램과 동일한 표시 규칙)
struct CountdownText: View {
    let due: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Text("[\(Fmt.countdown(due, now: ctx.date))]")
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(Fmt.countdownColor(due, now: ctx.date))
        }
    }
}

struct DDayBadge: View {
    let due: Date
    var body: some View {
        let diff = due.timeIntervalSinceNow
        let color: Color = diff < 0 ? .red : diff < 86_400 ? .red : diff < 3 * 86_400 ? .orange : .secondary
        Badge(text: Fmt.dday(due), color: color)
    }
}

struct OpenInBrowserButton: View {
    let url: URL?
    var title = L("브라우저에서 열기")
    var body: some View {
        Button {
            if let url { NSWorkspace.shared.open(url) }
        } label: {
            Label(title, systemImage: "safari")
        }
        .disabled(url == nil)
    }
}

extension String {
    var url: URL? { URL(string: self) }

    /// HTML 태그를 지운 짧은 미리보기
    var strippedHTML: String {
        var s = self.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (k, v) in ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'"] {
            s = s.replacingOccurrences(of: k, with: v)
        }
        return s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    var htmlEscaped: String {
        replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

// MARK: - HTML 렌더링

/// Canvas 본문(HTML)을 표시한다. 링크는 기본 브라우저로 열고,
/// 본문 속 Canvas 파일 이미지는 API 토큰으로 받아와 보여준다(lxfile:// 스킴).
struct HTMLView: NSViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(context.coordinator.fileHandler, forURLScheme: "lxfile")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.setValue(false, forKey: "drawsBackground")
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        let doc = HTMLView.document(html)
        guard context.coordinator.lastDocument != doc else { return }
        context.coordinator.lastDocument = doc
        view.loadHTMLString(doc, baseURL: ClientStore.current?.baseURL)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastDocument: String?
        let fileHandler = CanvasFileSchemeHandler()

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }

    static func document(_ body: String) -> String {
        let rewritten = rewriteFileSources(body)
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
          :root { color-scheme: light dark; }
          body { font: 14px -apple-system, "Apple SD Gothic Neo", sans-serif; line-height: 1.6;
                 margin: 16px 20px; word-break: keep-all; overflow-wrap: anywhere; background: transparent; }
          img, video, iframe { max-width: 100%; height: auto; border-radius: 6px; }
          table { border-collapse: collapse; max-width: 100%; }
          td, th { border: 1px solid rgba(128,128,128,.35); padding: 4px 8px; }
          a { color: #2f7cf6; }
          pre, code { background: rgba(128,128,128,.12); border-radius: 4px; padding: 2px 4px; white-space: pre-wrap; }
          .entry { border-top: 1px solid rgba(128,128,128,.3); padding-top: 12px; margin-top: 16px; }
          .entry.reply { margin-left: 24px; border-left: 3px solid rgba(128,128,128,.3); border-top: none; padding-left: 12px; }
          .meta { color: gray; font-size: 12px; margin-bottom: 6px; }
          .empty { color: gray; }
        </style></head><body>\(rewritten.isEmpty ? "<p class='empty'>내용이 없습니다.</p>" : rewritten)</body></html>
        """
    }

    /// src="/courses/1/files/2/preview" 같은 Canvas 파일 이미지를 lxfile://file/2 로 바꾼다.
    static func rewriteFileSources(_ html: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"src="([^"]*?/files/(\d+)[^"]*)""#) else { return html }
        let host = ClientStore.current?.baseURL.host ?? ""
        let ns = html as NSString
        var result = html
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).reversed() {
            let src = ns.substring(with: match.range(at: 1))
            guard src.hasPrefix("/") || (!host.isEmpty && src.contains(host)) else { continue }
            let id = ns.substring(with: match.range(at: 2))
            if let r = Range(match.range, in: result) {
                result.replaceSubrange(r, with: "src=\"lxfile://file/\(id)\"")
            }
        }
        return result
    }
}

final class CanvasFileSchemeHandler: NSObject, WKURLSchemeHandler {
    private var stopped = Set<ObjectIdentifier>()

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let taskID = ObjectIdentifier(urlSchemeTask)
        guard let client = ClientStore.current,
              let url = urlSchemeTask.request.url,
              let fileID = Int(url.lastPathComponent) else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        Task { @MainActor in
            do {
                let file: CanvasFile = try await client.get("/api/v1/files/\(fileID)")
                guard let s = file.url, let src = URL(string: s) else { throw LMSError.missingDownloadURL }
                let (data, response) = try await client.data(from: src)
                guard !self.stopped.contains(taskID) else { return }
                urlSchemeTask.didReceive(URLResponse(url: url, mimeType: file.contentType ?? response.mimeType,
                                                     expectedContentLength: data.count, textEncodingName: nil))
                urlSchemeTask.didReceive(data)
                urlSchemeTask.didFinish()
            } catch {
                guard !self.stopped.contains(taskID) else { return }
                urlSchemeTask.didFailWithError(error)
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        stopped.insert(ObjectIdentifier(urlSchemeTask))
    }
}

/// 제목/메타 정보 + HTML 본문 + 첨부파일을 보여주는 공통 상세 화면
struct HTMLDetailView: View {
    let title: String
    var subtitle: String? = nil
    let html: String
    var url: URL? = nil
    var attachments: [Attachment] = []
    var courseName: String? = nil

    // 주의: 여기서 .toolbar / 가로 ScrollView 를 쓰면 WKWebView 와 함께 레이아웃 무한 루프가 생겨 앱이 멈췄다.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.title2.bold()).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle { Text(subtitle).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
                if url != nil { OpenInBrowserButton(url: url) }
            }
            if !attachments.isEmpty {
                AttachmentList(attachments: attachments, courseName: courseName)
                    .padding(.top, 8)
            }
            Divider().padding(.top, 12)
            HTMLView(html: html)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, -20)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct AttachmentList: View {
    let attachments: [Attachment]
    var courseName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(attachments) { a in
                HStack(spacing: 8) {
                    Image(systemName: "paperclip").foregroundStyle(.secondary)
                    Button(a.name) { Task { await FileActions.openAttachment(a) } }
                        .buttonStyle(.link)
                        .lineLimit(1)
                    Text(Fmt.bytes(a.size)).font(.caption).foregroundStyle(.secondary)
                    Button {
                        Task { await FileActions.saveAttachment(a, course: courseName ?? L("첨부파일")) }
                    } label: {
                        Image(systemName: "arrow.down.circle")
                    }
                    .buttonStyle(.borderless)
                    .help(L("다운로드 폴더에 저장"))
                }
            }
        }
    }
}

// MARK: - 파일 열기/저장

@MainActor
enum FileActions {
    static func open(_ file: CanvasFile) async {
        guard let client = ClientStore.current else { return }
        let dest = FileLocations.previewCache.appendingPathComponent("\(file.id)_\(FileLocations.sanitize(file.name))")
        do {
            if !FileManager.default.fileExists(atPath: dest.path) { try await client.download(file, to: dest) }
            NSWorkspace.shared.open(dest)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    static func save(_ file: CanvasFile, course: String, folderPath: String?, reveal: Bool = true) async throws -> URL {
        guard let client = ClientStore.current else { throw LMSError.invalidToken }
        let dest = FileLocations.destination(course: course, folderPath: folderPath, fileName: file.name)
        try await client.download(file, to: dest)
        if reveal { NSWorkspace.shared.activateFileViewerSelecting([dest]) }
        return dest
    }

    static func openFile(id: Int) async {
        guard let client = ClientStore.current else { return }
        do {
            let file: CanvasFile = try await client.get("/api/v1/files/\(id)", cache: false)
            await open(file)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private static func asFile(_ a: Attachment) -> CanvasFile {
        CanvasFile(id: a.id, displayName: a.displayName, filename: a.filename, size: a.size, url: a.url,
                   createdAt: nil, updatedAt: nil, contentType: a.contentType, folderId: nil, lockedForUser: nil, mimeClass: nil)
    }

    static func openAttachment(_ a: Attachment) async { await open(asFile(a)) }

    static func saveAttachment(_ a: Attachment, course: String) async {
        do { _ = try await save(asFile(a), course: course, folderPath: nil) }
        catch { NSAlert(error: error).runModal() }
    }
}


/// 폭을 똑같이 나눠 자식을 나란히 놓는 레이아웃.
/// HStack 은 자식의 '이상적인 폭'을 먼저 재느라 긴 글자를 줄바꿈 없이 측정하는데, 이 레이아웃은
/// 각 열 폭을 바로 정해 주므로 그 측정이 없다 (창·사이드바 크기가 바뀔 때 매 프레임 비용이 크게 준다).
struct EqualColumns: Layout {
    var spacing: CGFloat = 16

    private func columnWidth(_ total: CGFloat, count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        return max(0, (total - spacing * CGFloat(count - 1)) / CGFloat(count))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 800
        let column = columnWidth(width, count: subviews.count)
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = columnWidth(bounds.width, count: subviews.count)
        var x = bounds.minX
        for subview in subviews {
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: column, height: nil))
            x += column + spacing
        }
    }
}

extension View {
    /// 그룹 Form 아래 안내문. 여러 줄로 넘어가도 오른쪽이 아니라 왼쪽에 맞춘다.
    func formFooter() -> some View {
        multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
