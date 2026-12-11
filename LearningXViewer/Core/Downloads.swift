import Foundation

// MARK: - 과목 파일 일괄 다운로드 (앱 또는 MCP 프로세스에서 실행)

/// 받을 파일 하나와 과목 안 폴더 경로
struct FileDownloadTarget: Codable, Hashable {
    let file: CanvasFile
    let folderPath: String?
}

@MainActor @Observable
final class CourseFileDownloads {
    static let shared = CourseFileDownloads()

    struct Job: Codable, Equatable {
        var courseId: Int
        var course: String
        var folder: String
        var total: Int
        var done: Int
        var skipped: Int
        var failed: [String]
        var current: String?
        var finished: Bool
        var cancelled: Bool
        var started: Date
    }

    private(set) var jobs: [Int: Job] = [:]
    @ObservationIgnored private var runners: [Int: Task<Void, Never>] = [:]

    var orderedJobs: [Job] { jobs.values.sorted { $0.started > $1.started } }

    func isRunning(_ courseId: Int) -> Bool { jobs[courseId].map { !$0.finished } ?? false }

    nonisolated static func rootFolder(course: String) -> URL {
        FileLocations.destination(course: course, folderPath: nil, fileName: "x").deletingLastPathComponent()
    }

    /// 파일을 하나씩 받는다. 같은 크기의 파일이 이미 있으면 건너뛴다.
    func start(courseId: Int, course: String, targets: [FileDownloadTarget]) {
        guard !isRunning(courseId), !targets.isEmpty else { return }
        jobs[courseId] = Job(courseId: courseId, course: course, folder: Self.rootFolder(course: course).path,
                             total: targets.count, done: 0, skipped: 0, failed: [], current: nil,
                             finished: false, cancelled: false, started: Date())
        runners[courseId] = Task { [weak self] in
            for t in targets {
                guard let self, !Task.isCancelled else { break }
                let dest = FileLocations.destination(course: course, folderPath: t.folderPath, fileName: t.file.name)
                self.jobs[courseId]?.current = t.file.name
                let existing = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int) ?? nil
                if let existing, existing == t.file.size {
                    self.jobs[courseId]?.skipped += 1
                    self.jobs[courseId]?.done += 1
                    continue
                }
                do {
                    guard let client = ClientStore.current else { throw LMSError.invalidToken }
                    try await client.download(t.file, to: dest)
                } catch {
                    if Task.isCancelled { break }
                    self.jobs[courseId]?.failed.append("\(t.file.name): \(error.localizedDescription)")
                }
                self.jobs[courseId]?.done += 1
            }
            self?.jobs[courseId]?.current = nil
            self?.jobs[courseId]?.finished = true
            self?.runners[courseId] = nil
        }
    }

    func cancel(_ courseId: Int) {
        runners[courseId]?.cancel()
        if jobs[courseId]?.finished == false { jobs[courseId]?.cancelled = true }
    }

    func cancelAll() { jobs.keys.forEach(cancel) }
}

// MARK: - 다운로드 상태 공유 (앱 → MCP)

/// 앱이 진행 중인 다운로드 상태를 파일로 남겨, 별도 프로세스인 MCP 서버가 읽을 수 있게 한다.
struct DownloadStatus: Codable {
    struct Video: Codable {
        let id: String
        let title: String
        let course: String
        let state: String       // resolving / downloading / done / failed / cancelled
        let percent: Int?
        let received: Int64?
        let total: Int64?
        let part: Int?
        let parts: Int?
        let files: [String]?
        let error: String?
        var reason: String? = nil
        var lmsURL: String? = nil
    }

    var updatedAt: Date
    var videos: [Video]
    var files: [CourseFileDownloads.Job]

    static var location: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearningXViewer/download-status.json")
    }

    static func read() -> DownloadStatus? {
        guard let data = try? Data(contentsOf: location) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(DownloadStatus.self, from: data)
    }

    @MainActor
    static func snapshot() -> DownloadStatus {
        let videos = VideoDownloads.shared.orderedJobs.map { job -> Video in
            switch job.state {
            case .resolving:
                return Video(id: job.id, title: job.title, course: job.courseName, state: "resolving", percent: nil,
                             received: nil, total: nil, part: nil, parts: nil, files: nil, error: nil)
            case .downloading(let part, let parts, let r, let t):
                return Video(id: job.id, title: job.title, course: job.courseName, state: "downloading",
                             percent: t > 0 ? Int(Double(r) / Double(t) * 100) : nil, received: r, total: t,
                             part: part, parts: parts, files: nil, error: nil)
            case .done(let files):
                return Video(id: job.id, title: job.title, course: job.courseName, state: "done", percent: 100,
                             received: nil, total: nil, part: nil, parts: nil, files: files.map(\.path), error: nil)
            case .failed(let msg):
                return Video(id: job.id, title: job.title, course: job.courseName, state: "failed", percent: nil,
                             received: nil, total: nil, part: nil, parts: nil, files: nil, error: msg,
                             reason: job.reason, lmsURL: job.lmsURL)
            case .cancelled:
                return Video(id: job.id, title: job.title, course: job.courseName, state: "cancelled", percent: nil,
                             received: nil, total: nil, part: nil, parts: nil, files: nil, error: nil)
            }
        }
        return DownloadStatus(updatedAt: Date(), videos: videos, files: CourseFileDownloads.shared.orderedJobs)
    }
}

/// 앱에서만 실행: 다운로드 상태가 바뀌면 1초 안에 상태 파일을 고쳐 쓴다.
@MainActor
enum DownloadStatusWriter {
    private static var lastData: Data?
    private static var loop: Task<Void, Never>?

    static func start() {
        guard loop == nil else { return }
        loop = Task { @MainActor in
            while !Task.isCancelled {
                write()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private static func write() {
        var status = DownloadStatus.snapshot()
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = .sortedKeys
        // 내용이 그대로면 쓰지 않는다 (시각만 다른 경우 포함)
        status.updatedAt = .distantPast
        guard let body = try? e.encode(status), body != lastData else { return }
        lastData = body
        status.updatedAt = Date()
        guard let data = try? e.encode(status) else { return }
        try? FileManager.default.createDirectory(at: DownloadStatus.location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: DownloadStatus.location, options: .atomic)
    }
}
