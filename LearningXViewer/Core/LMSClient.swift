import Foundation

enum LMSError: LocalizedError {
    case invalidBaseURL
    case invalidToken
    case forbidden(String?)
    case notFound
    case http(Int, String?)
    case decoding(String)
    case noLXToken
    case lxExpired
    case missingDownloadURL

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL: return L("LMS 주소가 올바르지 않습니다.")
        case .invalidToken: return L("API 토큰이 유효하지 않거나 만료되었습니다. 설정에서 토큰을 다시 등록하세요.")
        case .forbidden(let m): return L("접근 권한이 없습니다.") + (m.map { " (\($0))" } ?? "") + L("\n교수자가 이 메뉴를 비활성화했을 수 있습니다.")
        case .notFound: return L("요청한 내용을 찾을 수 없습니다. (404)")
        case .http(let code, let m): return L("서버 오류 {0}", code) + (m.map { ": \($0)" } ?? "")
        case .decoding(let m): return L("응답을 해석하지 못했습니다: {0}", m)
        case .noLXToken: return L("LearningX 로그인이 필요합니다. 설정 > LearningX 에서 연결하세요.")
        case .lxExpired: return L("LearningX 세션이 만료되었습니다. LMS에 다시 로그인하세요.")
        case .missingDownloadURL: return L("다운로드 주소가 없습니다. (잠긴 파일일 수 있습니다)")
        }
    }

    var isPermissionProblem: Bool {
        switch self {
        case .forbidden, .notFound: return true
        default: return false
        }
    }
}

/// Canvas REST API(/api/v1, 사용자 발급 토큰)와 LearningX API(/learningx/api/v1, xn_api_token)를 모두 다루는 클라이언트.
final class LMSClient: @unchecked Sendable {
    let baseURL: URL
    let canvasToken: String
    let lxToken: String?

    private let session: URLSession
    private let cache: ResponseCache

    private let canvasDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = Fmt.parseLooseDate(s) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: L("날짜 형식 오류: {0}", s))
        }
        return d
    }()
    private let plainDecoder = JSONDecoder()

    init(baseURL: URL, canvasToken: String, lxToken: String?) {
        self.baseURL = baseURL
        self.canvasToken = canvasToken
        self.lxToken = lxToken
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: config)
        cache = ResponseCache(namespace: baseURL.host ?? "default")
    }

    /// "lms.example.ac.kr", "https://lms.example.ac.kr/courses" 등을 https://host 형태로 정리
    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.lowercased().hasPrefix("http") { s = "https://" + s }
        guard let comps = URLComponents(string: s), let host = comps.host, !host.isEmpty else { return nil }
        var out = URLComponents()
        out.scheme = comps.scheme ?? "https"
        out.host = host
        out.port = comps.port
        return out.url
    }

    func makeURL(_ path: String, _ query: [URLQueryItem] = []) throws -> URL {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { throw LMSError.invalidBaseURL }
        comps.path = path
        comps.queryItems = query.isEmpty ? nil : query
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = comps.url else { throw LMSError.invalidBaseURL }
        return url
    }

    func webURL(_ path: String) -> URL { (try? makeURL(path)) ?? baseURL }

    // MARK: 공통 전송

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let started = Date()
        let label = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw LMSError.http(-1, nil) }
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            DebugLog.log("\(label) → \(http.statusCode) · \(data.count)B · \(ms)ms",
                         level: (200..<300).contains(http.statusCode) ? .info : .error)
            return (data, http)
        } catch {
            DebugLog.log("\(label) 실패: \(error.localizedDescription)", level: .error)
            throw error
        }
    }

    private func serverMessage(_ data: Data) -> String? {
        guard let json = try? plainDecoder.decode(JSONValue.self, from: data) else { return nil }
        if case .array(let errs)? = json["errors"], let m = errs.first?["message"]?.string { return m }
        return json["message"]?.string ?? json["error"]?.string
    }

    private func validate(_ data: Data, _ http: HTTPURLResponse, learningX: Bool) throws {
        switch http.statusCode {
        case 200..<300: return
        case 401:
            if learningX { throw LMSError.lxExpired }
            let msg = serverMessage(data)
            // 토큰 자체가 잘못된 경우 WWW-Authenticate 헤더가 붙는다. 나머지는 권한 문제.
            if http.value(forHTTPHeaderField: "WWW-Authenticate") != nil
                || (msg?.localizedCaseInsensitiveContains("access token") ?? false) {
                throw LMSError.invalidToken
            }
            throw LMSError.forbidden(msg)
        case 403: throw LMSError.forbidden(serverMessage(data))
        case 404: throw LMSError.notFound
        default: throw LMSError.http(http.statusCode, serverMessage(data))
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data, decoder: JSONDecoder, path: String) throws -> T {
        do { return try decoder.decode(T.self, from: data) }
        catch {
            DebugLog.log("디코딩 실패 \(path): \(error)", level: .error)
            throw LMSError.decoding("\(path) — \(error.localizedDescription)")
        }
    }

    private func canvasRequest(_ url: URL, method: String = "GET") -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("Bearer \(canvasToken)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }

    private func withCacheFallback<T: Codable>(key: String, useCache: Bool, _ work: () async throws -> T) async throws -> T {
        do {
            let value = try await work()
            if useCache { cache.store(value, key: key) }
            return value
        } catch let error as URLError where error.code != .cancelled {
            if useCache, let cached = cache.load(T.self, key: key) {
                DebugLog.log("오프라인 캐시 사용: \(key)")
                await MainActor.run { NotificationCenter.default.post(name: .lmsUsedCache, object: nil) }
                return cached
            }
            throw error
        }
    }

    // MARK: Canvas API

    func get<T: Codable>(_ path: String, _ query: [URLQueryItem] = [], cache useCache: Bool = true) async throws -> T {
        let url = try makeURL(path, query)
        return try await withCacheFallback(key: url.absoluteString, useCache: useCache) {
            let (data, http) = try await send(canvasRequest(url))
            try validate(data, http, learningX: false)
            return try decode(T.self, data, decoder: canvasDecoder, path: path)
        }
    }

    /// Link 헤더(rel="next")를 따라 모든 페이지를 모은다.
    func getAll<T: Codable>(_ path: String, _ query: [URLQueryItem] = [], maxPages: Int = 50) async throws -> [T] {
        var q = query
        if !q.contains(where: { $0.name == "per_page" }) { q.append(URLQueryItem(name: "per_page", value: "100")) }
        let first = try makeURL(path, q)
        return try await withCacheFallback(key: first.absoluteString, useCache: true) {
            var results: [T] = []
            var next: URL? = first
            var pages = 0
            while let url = next, pages < maxPages {
                try Task.checkCancellation()
                let (data, http) = try await send(canvasRequest(url))
                try validate(data, http, learningX: false)
                results += try decode([T].self, data, decoder: canvasDecoder, path: path)
                next = Self.nextLink(http)
                pages += 1
            }
            return results
        }
    }

    func post<T: Codable>(_ path: String, form: [(String, String)]) async throws -> T {
        let url = try makeURL(path)
        var r = canvasRequest(url, method: "POST")
        var comps = URLComponents()
        comps.queryItems = form.map { URLQueryItem(name: $0.0, value: $0.1) }
        r.httpBody = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let (data, http) = try await send(r)
        try validate(data, http, learningX: false)
        return try decode(T.self, data, decoder: canvasDecoder, path: path)
    }

    static func nextLink(_ http: HTTPURLResponse) -> URL? {
        guard let link = http.value(forHTTPHeaderField: "Link") else { return nil }
        for part in link.split(separator: ",") {
            let s = part.trimmingCharacters(in: .whitespaces)
            guard s.contains("rel=\"next\""),
                  let a = s.firstIndex(of: "<"), let b = s.firstIndex(of: ">"), a < b else { continue }
            return URL(string: String(s[s.index(after: a)..<b]))
        }
        return nil
    }

    // MARK: LearningX API

    private func lxRequest(_ path: String, _ query: [URLQueryItem]) throws -> URLRequest {
        guard let lxToken, !lxToken.isEmpty else { throw LMSError.noLXToken }
        var r = URLRequest(url: try makeURL("/learningx/api/v1" + path, query))
        r.setValue("Bearer \(lxToken)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }

    func lxGet<T: Codable>(_ path: String, _ query: [URLQueryItem] = [], cache useCache: Bool = true) async throws -> T {
        let request = try lxRequest(path, query)
        return try await withCacheFallback(key: request.url?.absoluteString ?? path, useCache: useCache) {
            let (data, http) = try await send(request)
            Self.dump(path: path, status: http.statusCode, data: data)
            try validate(data, http, learningX: true)
            return try decode(T.self, data, decoder: plainDecoder, path: path)
        }
    }

    /// 본문 없는 POST (응답 내용은 쓰지 않음)
    func lxPost(_ path: String) async throws {
        var request = try lxRequest(path, [])
        request.httpMethod = "POST"
        let (data, http) = try await send(request)
        Self.dump(path: path, status: http.statusCode, data: data)
        try validate(data, http, learningX: true)
    }

    /// 원본 응답(상태 코드, 본문) 그대로 받기 — API 탐색/디버그용
    func lxRaw(_ path: String, _ query: [URLQueryItem] = [], referer: String? = nil) async throws -> (Int, Data) {
        var request = try lxRequest(path, query)
        if let referer { request.setValue(webURL(referer).absoluteString, forHTTPHeaderField: "Referer") }
        let (data, http) = try await send(request)
        Self.dump(path: path, status: http.statusCode, data: data)
        return (http.statusCode, data)
    }

    func canvasRaw(_ path: String, _ query: [URLQueryItem] = []) async throws -> (Int, Data) {
        let (data, http) = try await send(canvasRequest(try makeURL(path, query)))
        Self.dump(path: path, status: http.statusCode, data: data)
        return (http.statusCode, data)
    }

    static var dumpDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearningXViewer/Debug", isDirectory: true)
    }

    /// 디버그 모드일 때 응답 원문을 Application Support/LearningXViewer/Debug 에 저장
    static func dump(path: String, status: Int, data: Data) {
        guard UserDefaults.standard.bool(forKey: "debugMode") else { return }
        let name = path.replacingOccurrences(of: "/", with: "_").trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let dir = dumpDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: dir.appendingPathComponent("\(name)__\(status).json"), options: .atomic)
    }

    /// 세션 연장용 핑 (확장 프로그램의 keepAlive 알람과 동일)
    func lxKeepAlive() async throws {
        let request = try lxRequest("/users/self", [])
        let (data, http) = try await send(request)
        try validate(data, http, learningX: true)
    }

    // MARK: 파일

    /// Canvas 파일의 url 은 서명된 일회성 주소라 인증 헤더 없이 받는다.
    func download(_ file: CanvasFile, to destination: URL) async throws {
        var source = file.url.flatMap(URL.init(string:))
        if source == nil {
            let fresh: CanvasFile = try await get("/api/v1/files/\(file.id)", cache: false)
            source = fresh.url.flatMap(URL.init(string:))
        }
        guard let source else { throw LMSError.missingDownloadURL }
        let (tmp, response) = try await session.download(from: source)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LMSError.http(http.statusCode, nil)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.moveItem(at: tmp, to: destination)
    }

    func data(from url: URL) async throws -> (Data, URLResponse) {
        try await session.data(from: url)
    }
}

/// WKURLSchemeHandler 처럼 액터 밖에서 현재 클라이언트가 필요한 곳을 위한 보관함
enum ClientStore {
    nonisolated(unsafe) static var current: LMSClient?
}
