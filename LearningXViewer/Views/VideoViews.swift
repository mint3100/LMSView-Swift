import SwiftUI
import AVKit
import WebKit

// MARK: - 영상 버튼 묶음 (출석/할 일/강의 영상 화면에서 사용)

/// [진도율] | [▶ 재생] [배속 재생] [↓ 다운로드] 를 한 줄의 캡슐 버튼으로 보여준다.
struct VideoActions: View {
    @Environment(AppState.self) private var app
    @Environment(\.openWindow) private var openWindow
    let item: AttendanceItem
    var showProgress = false
    @State private var downloads = VideoDownloads.shared
    @State private var resolving = false
    @State private var error: String?
    @State private var showNotice = false
    @AppStorage("videoDownloadNoticeAccepted") private var noticeAccepted = false

    private var courseName: String { app.attendanceCourseName(item.courseId) }

    var body: some View {
        HStack(spacing: 6) {
            if showProgress {
                ProgressLine(courseId: FlexibleID(String(item.courseId)), itemId: item.itemId)
                Divider().frame(height: 14).padding(.horizontal, 2)
            }

            Button(action: playOfficial) {
                Label(L("재생"), systemImage: "play.fill")
            }
            .buttonStyle(.pill(.lxVideo, filled: true))
            .help(L("LMS 공식 플레이어로 재생 — 진도와 출석이 기록됩니다"))

            Button {
                Task { await playQuick() }
            } label: {
                if resolving {
                    HStack(spacing: 4) { ProgressView().controlSize(.mini); Text(L("배속 재생")) }
                } else {
                    Label(L("배속 재생"), systemImage: "hare.fill")
                }
            }
            .buttonStyle(.pill(.indigo))
            .help(L("앱 플레이어로 재생 (0.75~2배속) — 출석에는 반영되지 않습니다"))

            downloadControl

            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .help(error)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .alert(L("강의 영상 다운로드"), isPresented: $showNotice) {
            Button(L("동의하고 다운로드")) {
                noticeAccepted = true
                downloads.start(item, courseName: courseName)
            }
            Button(L("취소"), role: .cancel) {}
        } message: {
            Text(L("강의 영상의 저작권은 교수자와 학교에 있습니다. 개인 학습용으로만 사용하고 공유·재배포하지 마세요.\n\n다운로드한 영상을 보는 것은 LMS 출석에 반영되지 않습니다."))
        }
    }

    @ViewBuilder private var downloadControl: some View {
        let existing = downloads.existingFiles(for: item, courseName: courseName)
        switch downloads.job(for: item)?.state {
        case .resolving?:
            PillContainer(tint: .blue) {
                ProgressView().controlSize(.mini)
                Text(L("준비 중"))
            }
        case .downloading(let part, let parts, let received, let total)?:
            let fraction = total > 0 ? Double(received) / Double(total) : 0
            Button { downloads.cancel(item.id) } label: {
                HStack(spacing: 5) {
                    RingProgress(value: fraction, tint: .blue)
                    Text("\(parts > 1 ? "\(part)/\(parts) · " : "")\(Int(fraction * 100))%").monospacedDigit()
                    Image(systemName: "xmark").imageScale(.small).opacity(0.7)
                }
            }
            .buttonStyle(.pill(.blue))
            .help(L("다운로드 중 {0} / {1} — 누르면 취소", Fmt.bytes(Int(received)), Fmt.bytes(Int(total))))
        case .failed(let msg)?:
            Button(action: requestDownload) {
                Label(L("다시 받기"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.pill(.red))
            .help(msg)
        default:
            if !existing.isEmpty {
                Button {
                    openWindow(id: "video", value: VideoTarget(title: item.title, urls: existing, referer: nil))
                } label: {
                    Label(L("저장됨"), systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.pill(.lxAssignment))
                .help(L("저장된 파일로 재생"))
                .contextMenu {
                    Button(L("Finder에서 보기")) { NSWorkspace.shared.activateFileViewerSelecting(existing) }
                    Button(L("다시 다운로드"), action: requestDownload)
                }
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting(existing)
                } label: {
                    Image(systemName: "folder.fill")
                }
                .buttonStyle(.pill(.secondary))
                .help(L("Finder에서 보기"))
            } else {
                Button(action: requestDownload) {
                    Label(item.fileSize.map { Fmt.bytes(Int($0)) } ?? L("다운로드"), systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.pill(.secondary))
                .help(L("다운로드"))
            }
        }
    }

    private func requestDownload() {
        error = nil
        if noticeAccepted { downloads.start(item, courseName: courseName) } else { showNotice = true }
    }

    private func playOfficial() {
        guard let url = app.attendanceURL(item) else { return }
        openWindow(id: "lecture", value: LectureTarget(title: item.title, url: url, courseId: item.courseId, itemId: item.itemId))
    }

    private func playQuick() async {
        error = nil
        let existing = downloads.existingFiles(for: item, courseName: courseName)
        if !existing.isEmpty {
            openWindow(id: "video", value: VideoTarget(title: item.title, urls: existing, referer: nil))
            return
        }
        resolving = true
        defer { resolving = false }
        do {
            let media = try await VideoService.resolve(item)
            openWindow(id: "video", value: VideoTarget(title: item.title, urls: media.urls, referer: media.referer))
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 공식 플레이어 창 (LMS 페이지)

struct LecturePlayerWindow: View {
    @Environment(AppState.self) private var app
    let target: LectureTarget?

    var body: some View {
        if let target {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.lxAssignment)
                    Text(L("LMS 공식 플레이어 — 시청 진도와 출석이 LMS에 기록됩니다.")).font(.callout)
                    Spacer()
                    ProgressLine(courseId: FlexibleID(String(target.courseId)), itemId: target.itemId)
                    Button {
                        NSWorkspace.shared.open(target.url)
                    } label: {
                        Label(L("브라우저에서 열기"), systemImage: "safari")
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                Divider()
                LectureWebView(url: target.url)
            }
            .frame(minWidth: 900, minHeight: 600)
            .navigationTitle(target.title)
            .onDisappear {
                // 창을 닫으면 진도율·출석 상태를 다시 읽어온다.
                Task {
                    await app.fetchProgress(courseId: FlexibleID(String(target.courseId)), itemId: target.itemId)
                    await app.refreshLearningX()
                }
            }
        } else {
            EmptyStateView(title: L("재생할 강의가 없습니다"), systemImage: "play.slash")
        }
    }
}

struct LectureWebView: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: config)
        view.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        view.uiDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKUIDelegate {
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
            return nil
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
            let alert = NSAlert()
            alert.messageText = message
            alert.runModal()
            completionHandler()
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
            let alert = NSAlert()
            alert.messageText = message
            alert.addButton(withTitle: L("확인"))
            alert.addButton(withTitle: L("취소"))
            completionHandler(alert.runModal() == .alertFirstButtonReturn)
        }
    }
}

// MARK: - 앱 플레이어 창 (빠른 재생 / 저장된 파일)

struct QuickPlayerWindow: View {
    let target: VideoTarget?
    @State private var part = 0

    var body: some View {
        if let target, !target.urls.isEmpty {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    if target.urls.first?.isFileURL == true {
                        Image(systemName: "internaldrive").foregroundStyle(.secondary)
                        Text(L("저장된 파일 재생")).font(.callout)
                    } else {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                        Text(L("빠른 재생 — 출석에 반영되지 않습니다.")).font(.callout)
                    }
                    Spacer()
                    if target.urls.count > 1 {
                        Picker(L("파트"), selection: $part) {
                            ForEach(target.urls.indices, id: \.self) { Text(L("파트 {0}", $0 + 1)).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: CGFloat(target.urls.count) * 70)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                Divider()
                AVPlayerRepresentable(url: target.urls[min(part, target.urls.count - 1)], referer: target.referer)
                    .id(part)
            }
            .frame(minWidth: 720, minHeight: 440)
            .navigationTitle(target.title)
        } else {
            EmptyStateView(title: L("재생할 영상이 없습니다"), systemImage: "play.slash")
        }
    }
}

struct AVPlayerRepresentable: NSViewRepresentable {
    let url: URL
    let referer: String?

    func makeNSView(context: Context) -> AVPlayerView {
        var options: [String: Any] = [:]
        if let referer { options["AVURLAssetHTTPHeaderFieldsKey"] = ["Referer": referer] }
        let asset = AVURLAsset(url: url, options: options)
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = true
        view.speeds = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0].map {
            AVPlaybackSpeed(rate: Float($0), localizedName: "\($0)x")
        }
        view.selectSpeed(view.speeds[1])
        player.play()
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: ()) {
        nsView.player?.pause()
        nsView.player = nil
    }
}

// MARK: - 강의 영상 라이브러리 (출석이 끝난 영상 포함 전체)

struct VideoLibraryView: View {
    @Environment(AppState.self) private var app
    @Environment(\.openWindow) private var openWindow
    @State private var downloads = VideoDownloads.shared
    @State private var search = ""
    @State private var filter = 0          // 0 전체, 1 저장 안 됨, 2 저장됨
    @State private var showLogin = false
    @State private var pendingBulk: (items: [AttendanceItem], course: String)?
    @AppStorage("videoDownloadNoticeAccepted") private var noticeAccepted = false

    private var courseIds: [Int] {
        app.attendance.filter { $0.value.contains(where: \.isVideo) }.keys
            .sorted { app.attendanceCourseName($0) < app.attendanceCourseName($1) }
    }

    private func videos(_ cid: Int) -> [AttendanceItem] {
        let name = app.attendanceCourseName(cid)
        return app.attendanceItems(for: cid).filter { item in
            guard item.isVideo, item.status() != .upcoming else { return false }
            if !search.isEmpty, !item.title.localizedCaseInsensitiveContains(search), !name.localizedCaseInsensitiveContains(search) { return false }
            switch filter {
            case 1: return downloads.existingFiles(for: item, courseName: name).isEmpty
            case 2: return !downloads.existingFiles(for: item, courseName: name).isEmpty
            default: return true
            }
        }
    }

    private var activeJobs: [VideoDownloads.Job] {
        downloads.orderedJobs.filter { j in
            switch j.state { case .resolving, .downloading, .failed: return true; default: return false }
        }
    }

    var body: some View {
        Group {
            if !app.lxConnected {
                LXConnectPrompt(showLogin: $showLogin)
            } else if courseIds.isEmpty {
                EmptyStateView(title: app.lxLoading ? L("불러오는 중…") : L("강의 영상이 없습니다"), systemImage: "play.rectangle.on.rectangle",
                               message: L("LearningX 강의 콘텐츠(동영상)가 있는 과목이 여기에 표시됩니다."))
            } else {
                list
            }
        }
        .navigationTitle(L("강의 영상"))
        .searchable(text: $search, prompt: L("강의 제목·과목 검색"))
        .sheet(isPresented: $showLogin) { LXLoginSheet() }
        .toolbar {
            ToolbarItemGroup {
                Picker(L("보기"), selection: $filter) {
                    Text(L("전체")).tag(0)
                    Text(L("저장 안 됨")).tag(1)
                    Text(L("저장됨")).tag(2)
                }
                .pickerStyle(.segmented)
                Button {
                    NSWorkspace.shared.open(FileLocations.downloadsRoot)
                } label: {
                    Label(L("다운로드 폴더"), systemImage: "folder")
                }
            }
        }
        .alert(L("강의 영상 다운로드"), isPresented: Binding(get: { pendingBulk != nil }, set: { if !$0 { pendingBulk = nil } })) {
            Button(L("동의하고 다운로드")) {
                noticeAccepted = true
                if let p = pendingBulk { downloads.enqueue(p.items, courseName: p.course) }
                pendingBulk = nil
            }
            Button(L("취소"), role: .cancel) { pendingBulk = nil }
        } message: {
            Text(L("강의 영상의 저작권은 교수자와 학교에 있습니다. 개인 학습용으로만 사용하고 공유·재배포하지 마세요.\n\n다운로드한 영상을 보는 것은 LMS 출석에 반영되지 않습니다."))
        }
    }

    private var list: some View {
        List {
            if !activeJobs.isEmpty {
                Section(L("다운로드 중")) {
                    ForEach(activeJobs) { DownloadJobRow(job: $0) }
                }
            }
            ForEach(courseIds, id: \.self) { cid in
                let items = videos(cid)
                if !items.isEmpty {
                    Section {
                        ForEach(items) { item in
                            VideoLibraryRow(item: item)
                        }
                    } header: {
                        courseHeader(cid, items: items)
                    }
                }
            }
        }
    }

    private func courseHeader(_ cid: Int, items: [AttendanceItem]) -> some View {
        let name = app.attendanceCourseName(cid)
        let saved = items.filter { !downloads.existingFiles(for: $0, courseName: name).isEmpty }.count
        let totalSize = items.compactMap(\.fileSize).reduce(0, +)
        return HStack(spacing: 8) {
            CourseDot(id: cid, size: 9)
            Text(name).font(.headline).foregroundStyle(.primary).lineLimit(1)
            Text(L("{0}개 · {1}", items.count, Fmt.bytes(Int(totalSize)))).font(.caption).foregroundStyle(.secondary)
            if saved > 0 { Badge(text: L("{0}개 저장됨", saved), color: .lxAssignment) }
            Spacer()
            Button {
                NSWorkspace.shared.open(VideoDownloads.folder(courseName: name))
            } label: {
                Image(systemName: "folder.fill")
            }
            .buttonStyle(.pill(.secondary))
            .disabled(saved == 0)
            .help(L("이 과목 영상 폴더 열기"))
            Button {
                if noticeAccepted { downloads.enqueue(items, courseName: name) } else { pendingBulk = (items, name) }
            } label: {
                Label(L("전체 다운로드"), systemImage: "square.and.arrow.down.on.square.fill")
            }
            .buttonStyle(.pill(.blue))
            .disabled(saved == items.count)
        }
        .padding(.vertical, 4)
        .textCase(nil)
    }
}

struct VideoLibraryRow: View {
    let item: AttendanceItem

    var body: some View {
        let status = item.status()
        HStack(alignment: .center, spacing: 12) {
            VStack(spacing: 1) {
                Text(item.week.map { L("{0}주", $0) } ?? "-").font(.system(size: 12, weight: .bold))
                if let l = item.lesson { Text(L("{0}차시", l)).font(.system(size: 9)).foregroundStyle(.secondary) }
            }
            .frame(width: 40, height: 36)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.course(item.courseId).opacity(0.15)))

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.title).lineLimit(1)
                    Badge(text: status.label, color: status == .notTracked ? .gray : status.color)
                }
                HStack(spacing: 8) {
                    if let d = item.duration, d > 0 {
                        Label(Fmt.duration(seconds: d), systemImage: "clock").font(.caption).foregroundStyle(.secondary)
                    }
                    VideoActions(item: item, showProgress: status != .attended)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
    }
}

struct DownloadJobRow: View {
    @Environment(\.openWindow) private var openWindow
    let job: VideoDownloads.Job
    @State private var downloads = VideoDownloads.shared

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text(job.title).lineLimit(1)
                Text(job.courseName).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            switch job.state {
            case .resolving:
                PillContainer(tint: .blue) { ProgressView().controlSize(.mini); Text(L("준비 중")) }
            case .downloading(let part, let parts, let received, let total):
                let fraction = total > 0 ? Double(received) / Double(total) : 0
                ProgressView(value: fraction).frame(width: 160).tint(.blue)
                Text("\(parts > 1 ? "\(part)/\(parts) · " : "")\(Fmt.bytes(Int(received))) / \(Fmt.bytes(Int(total)))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 150, alignment: .trailing)
                Button { downloads.cancel(job.id) } label: { Label(L("취소"), systemImage: "xmark") }
                    .buttonStyle(.pill(.secondary))
            case .done(let files):
                Button { openWindow(id: "video", value: VideoTarget(title: job.title, urls: files, referer: nil)) } label: {
                    Label(L("재생"), systemImage: "play.fill")
                }
                .buttonStyle(.pill(.lxAssignment))
            case .failed(let msg):
                Label(msg, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.caption).lineLimit(2)
                Button { downloads.remove(job.id) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.pill(.secondary))
            case .cancelled:
                Text(L("취소됨")).foregroundStyle(.secondary).font(.caption)
            }
        }
        .padding(.vertical, 4)
    }
}
