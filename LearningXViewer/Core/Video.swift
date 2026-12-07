import Foundation
import AppKit

// MARK: - Commons 영상 주소 찾기

/// 강의 영상의 실제 미디어 주소.
/// 뷰어(/em/<id>)가 읽는 content.php XML 에서 progressive mp4 주소와 파일 이름을 꺼낸다.
struct VideoMedia: Hashable {
    let title: String
    let urls: [URL]
    let referer: String
    let duration: Double?
}

enum VideoError: LocalizedError {
    case notSupported(String)
    case noMedia

    var errorDescription: String? {
        switch self {
        case .notSupported(let t): return "이 콘텐츠 형식(\(t))은 앱에서 재생/다운로드할 수 없습니다. LMS에서 재생하세요."
        case .noMedia: return "영상 파일 주소를 찾지 못했습니다."
        }
    }
}

enum VideoService {
    private static var cache: [String: VideoMedia] = [:]
    private static let lock = NSLock()

    static func resolve(_ item: AttendanceItem) async throws -> VideoMedia {
        guard item.isVideo, let cid = item.mediaContentId, let view = item.viewUrl.flatMap(URL.init(string:)),
              let host = view.host else { throw VideoError.noMedia }
        if let hit = lock.withLock({ cache[cid] }) { return hit }

        let scheme = view.scheme ?? "https"
        guard let url = URL(string: "\(scheme)://\(host)/viewer/ssplayer/uniplayer_support/content.php?content_id=\(cid)") else {
            throw VideoError.noMedia
        }
        var request = URLRequest(url: url)
        request.setValue(view.absoluteString, forHTTPHeaderField: "Referer")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LMSError.http(http.statusCode, nil)
        }
        LMSClient.dump(path: "commons_content_\(cid).xml", status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
        let parsed = ContentXMLParser.parse(data)
        DebugLog.log("영상 정보 \(cid): type=\(parsed.contentType ?? "-") files=\(parsed.mediaFiles)")

        let urls: [URL]
        if let template = parsed.mediaURI {
            // 형식 1 (upf): service_root 의 [MEDIA_FILE] 템플릿 + story 의 main_media 파일 이름
            let files = parsed.mediaFiles.isEmpty ? ["screen.mp4"] : parsed.mediaFiles
            urls = files.compactMap { file -> URL? in
                let encoded = file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file
                return URL(string: template.replacingOccurrences(of: "[MEDIA_FILE]", with: encoded))
            }
        } else if let direct = parsed.desktopURL ?? parsed.mobileURL, let url = URL(string: direct) {
            // 형식 2 (video1): main_media > desktop > html5 > media_uri 에 주소가 바로 있음
            urls = [url]
        } else {
            throw parsed.contentType.map { VideoError.notSupported($0) } ?? VideoError.noMedia
        }
        guard !urls.isEmpty else { throw VideoError.noMedia }
        let media = VideoMedia(title: parsed.title ?? item.title, urls: urls,
                               referer: "\(scheme)://\(host)/", duration: parsed.duration ?? item.duration)
        lock.withLock { cache[cid] = media }
        return media
    }
}

/// content.php 응답 파서
private final class ContentXMLParser: NSObject, XMLParserDelegate {
    var contentType: String?
    var title: String?
    var duration: Double?
    var mediaURI: String?
    var mediaFiles: [String] = []
    var desktopURL: String?
    var mobileURL: String?

    private var stack: [String] = []
    private var text = ""
    private var currentURIAttrs: [String: String] = [:]

    static func parse(_ data: Data) -> ContentXMLParser {
        let delegate = ContentXMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        stack.append(name)
        text = ""
        if name == "media_uri" { currentURIAttrs = attributes }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = stack.dropLast().last
        switch name {
        case "content_type" where parent == "content_playing_info":
            contentType = value
        case "content_duration":
            duration = Double(value)
        case "title" where parent == "content_metadata":
            title = value.isEmpty ? nil : value
        case "media_uri" where stack.contains("html5") && value.hasPrefix("http") && !value.contains("[MEDIA_FILE]"):
            if stack.contains("desktop") { desktopURL = desktopURL ?? value }
            else if stack.contains("mobile") { mobileURL = mobileURL ?? value }
        case "media_uri":
            let method = currentURIAttrs["method"], target = currentURIAttrs["target"]
            // progressive + all 을 가장 우선, 없으면 첫 progressive
            if method == "progressive" && (target == "all" || mediaURI == nil) && value.contains("[MEDIA_FILE]") {
                if target == "all" || mediaURI == nil { mediaURI = value }
            }
        case "main_media":
            if !value.isEmpty, !mediaFiles.contains(value) { mediaFiles.append(value) }
        default: break
        }
        stack.removeLast()
        text = ""
    }
}

// MARK: - 영상 다운로드 관리

@MainActor @Observable
final class VideoDownloads {
    static let shared = VideoDownloads()

    enum State: Equatable {
        case resolving
        case downloading(part: Int, parts: Int, received: Int64, total: Int64)
        case done([URL])
        case failed(String)
        case cancelled

        var isActive: Bool {
            switch self {
            case .resolving, .downloading: return true
            default: return false
            }
        }
    }

    struct Job: Identifiable, Equatable {
        let id: String
        let title: String
        let courseName: String
        var state: State
        let started: Date
    }

    private(set) var jobs: [String: Job] = [:]
    var orderedJobs: [Job] { jobs.values.sorted { $0.started > $1.started } }
    var activeCount: Int { jobs.values.filter { $0.state.isActive }.count }

    @ObservationIgnored private var tasks: [String: URLSessionDownloadTask] = [:]
    @ObservationIgnored private var runners: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 6 * 3600
        return URLSession(configuration: c)
    }()

    func job(for item: AttendanceItem) -> Job? { jobs[item.id] }

    /// 이미 저장된 파일이 있으면 그 경로들 (폴더 목록은 2초간 캐시)
    func existingFiles(for item: AttendanceItem, courseName: String) -> [URL] {
        let dir = Self.folder(courseName: courseName)
        let names = listing(dir)
        return names.filter { $0.hasPrefix(item.fileBaseName) && $0.hasSuffix(".mp4") }
            .sorted().map { dir.appendingPathComponent($0) }
    }

    @ObservationIgnored private var listingCache: [String: (Date, [String])] = [:]

    private func listing(_ dir: URL) -> [String] {
        if let (t, names) = listingCache[dir.path], Date().timeIntervalSince(t) < 2 { return names }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        listingCache[dir.path] = (Date(), names)
        return names
    }

    /// 여러 영상을 하나씩 차례로 받는다. (이미 저장된 것은 건너뜀)
    func enqueue(_ items: [AttendanceItem], courseName: String) {
        let targets = items.filter { existingFiles(for: $0, courseName: courseName).isEmpty && !(jobs[$0.id]?.state.isActive ?? false) }
        guard !targets.isEmpty else { return }
        Task {
            for item in targets {
                start(item, courseName: courseName)
                while jobs[item.id]?.state.isActive == true { try? await Task.sleep(for: .seconds(1)) }
                if case .cancelled? = jobs[item.id]?.state { break }
            }
        }
    }

    nonisolated static func folder(courseName: String) -> URL {
        FileLocations.downloadsRoot
            .appendingPathComponent(FileLocations.sanitize(courseName), isDirectory: true)
            .appendingPathComponent("강의 영상", isDirectory: true)
    }

    func start(_ item: AttendanceItem, courseName: String) {
        if let j = jobs[item.id], j.state.isActive { return }
        jobs[item.id] = Job(id: item.id, title: item.title, courseName: courseName, state: .resolving, started: Date())
        runners[item.id] = Task { [weak self] in
            guard let self else { return }
            do {
                let media = try await VideoService.resolve(item)
                let dir = Self.folder(courseName: courseName)
                var saved: [URL] = []
                for (i, url) in media.urls.enumerated() {
                    let suffix = media.urls.count > 1 ? " (\(i + 1))" : ""
                    let dest = dir.appendingPathComponent(item.fileBaseName + suffix + ".mp4")
                    try await self.download(url, referer: media.referer, to: dest, jobId: item.id,
                                            part: i + 1, parts: media.urls.count)
                    saved.append(dest)
                }
                self.listingCache.removeAll()
                self.jobs[item.id]?.state = .done(saved)
                DebugLog.log("영상 저장 완료: \(saved.map(\.lastPathComponent))")
            } catch {
                let cancelled = (error as? URLError)?.code == .cancelled || error is CancellationError
                self.jobs[item.id]?.state = cancelled ? .cancelled : .failed(error.localizedDescription)
            }
            self.tasks[item.id] = nil
            self.runners[item.id] = nil
        }
    }

    func cancel(_ id: String) {
        tasks[id]?.cancel()
        runners[id]?.cancel()
    }

    func remove(_ id: String) {
        cancel(id)
        jobs[id] = nil
    }

    func clearFinished() {
        jobs = jobs.filter { $0.value.state.isActive }
    }

    private func download(_ url: URL, referer: String, to dest: URL, jobId: String, part: Int, parts: Int) async throws {
        var request = URLRequest(url: url)
        request.setValue(referer, forHTTPHeaderField: "Referer")
        try Task.checkCancellation()

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let task = session.downloadTask(with: request) { tmp, response, error in
                if let error { cont.resume(throwing: error); return }
                guard let tmp, let http = response as? HTTPURLResponse else { cont.resume(throwing: VideoError.noMedia); return }
                guard (200..<300).contains(http.statusCode) else {
                    cont.resume(throwing: LMSError.http(http.statusCode, nil)); return
                }
                do {
                    let fm = FileManager.default
                    try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                    try fm.moveItem(at: tmp, to: dest)
                    cont.resume()
                } catch {
                    cont.resume(throwing: error)
                }
            }
            tasks[jobId] = task
            jobs[jobId]?.state = .downloading(part: part, parts: parts, received: 0, total: 0)
            task.resume()
            // 진행률 갱신
            Task { @MainActor [weak self] in
                while task.state == .running || task.state == .suspended {
                    self?.jobs[jobId]?.state = .downloading(part: part, parts: parts,
                                                            received: task.countOfBytesReceived,
                                                            total: task.countOfBytesExpectedToReceive)
                    try? await Task.sleep(for: .milliseconds(400))
                }
            }
        }
    }
}

// MARK: - 창 대상

/// 공식 플레이어(LMS 페이지)로 재생 — 진도/출석이 LMS에 기록된다.
struct LectureTarget: Codable, Hashable {
    let title: String
    let url: URL
    let courseId: Int
    let itemId: String
}

/// 앱 플레이어로 재생 — 스트리밍(출석 미반영) 또는 다운로드한 파일
struct VideoTarget: Codable, Hashable {
    let title: String
    let urls: [URL]
    let referer: String?
}
