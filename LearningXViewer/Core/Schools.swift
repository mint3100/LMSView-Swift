import Foundation

/// LearningX 를 쓰는 학교 하나 (공식 LearningX Student 앱이 쓰는 학교 목록과 같은 출처)
struct School: Identifiable, Hashable {
    let id: String
    let name: String
    let domain: String

    var host: String { URL(string: domain)?.host ?? domain }
}

/// 학교 목록: https://www.xinics.com/learningX/site_list_2.xml
/// 받아 온 원문은 Application Support/LearningXViewer/site_list.xml 에 저장해 두고, 네트워크가 안 되면 그것을 쓴다.
enum SchoolDirectory {
    static let sourceURL = URL(string: "https://www.xinics.com/learningX/site_list_2.xml")!

    nonisolated(unsafe) private static var cached: [School]?

    private static var cacheFile: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearningXViewer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("site_list.xml")
    }

    static func load(refresh: Bool = false) async throws -> [School] {
        if let cached, !refresh { return cached }
        do {
            var request = URLRequest(url: sourceURL)
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw LMSError.http(http.statusCode, nil) }
            let parsed = parse(data)
            if !parsed.isEmpty {
                try? data.write(to: cacheFile, options: .atomic)
                cached = parsed
                return parsed
            }
        } catch {
            DebugLog.log("학교 목록 받기 실패: \(error.localizedDescription)", level: .error)
        }
        // 네트워크가 안 되면 마지막으로 받은 목록
        if let data = try? Data(contentsOf: cacheFile) {
            let parsed = parse(data)
            if !parsed.isEmpty { cached = parsed; return parsed }
        }
        throw MCPToolError(L("학교 목록을 받지 못했습니다. 인터넷 연결을 확인하거나 LMS 주소를 직접 입력하세요."))
    }

    static func parse(_ data: Data) -> [School] {
        let parser = SiteListParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        let ko = Locale(identifier: "ko_KR")
        return parser.sites
            .compactMap { site -> School? in
                guard let name = site.name, let url = LMSClient.normalize(site.domain ?? "") else { return nil }
                // Xinics 내부 개발·테스트 서버는 뺀다.
                if url.host?.lowercased().hasSuffix(".xinics.kr") == true { return nil }
                let domain = url.absoluteString.hasSuffix("/") ? String(url.absoluteString.dropLast()) : url.absoluteString
                return School(id: site.id ?? (url.host ?? domain), name: name, domain: domain)
            }
            .sorted { $0.name.compare($1.name, locale: ko) == .orderedAscending }
    }

    /// 저장된 LMS 주소에 해당하는 학교 이름 (네트워크 없이: 저장된 이름 → 메모리·디스크에 있는 학교 목록)
    static func name(for baseURL: URL?) -> String? {
        let host = baseURL?.host?.lowercased()
        // 예전에는 주소를 직접 입력하면 호스트 이름을 학교 이름으로 저장했으므로 그것은 무시한다.
        if let saved = UserDefaults.standard.string(forKey: "schoolName"), !saved.isEmpty, saved.lowercased() != host { return saved }
        guard let host else { return nil }
        if cached == nil, let data = try? Data(contentsOf: cacheFile) {
            let parsed = parse(data)
            if !parsed.isEmpty { cached = parsed }
        }
        return school(host: host, in: cached ?? [])?.name
    }

    /// 학교 이름이 저장돼 있지 않으면 학교 목록을 받아서 찾고 저장한다.
    /// LMS 주소마다 한 번만 시도한다 (찾지 못해도 같은 주소로는 다시 요청하지 않음).
    static func resolveNameOnce(for baseURL: URL?) async {
        guard name(for: baseURL) == nil, let host = baseURL?.host?.lowercased(),
              UserDefaults.standard.string(forKey: "schoolLookupHost") != host else { return }
        UserDefaults.standard.set(host, forKey: "schoolLookupHost")
        guard let list = try? await load(), let found = school(host: host, in: list) else { return }
        UserDefaults.standard.set(found.name, forKey: "schoolName")
    }

    static func school(host: String, in list: [School]) -> School? {
        list.first { $0.host.lowercased() == host.lowercased() }
    }
}

private final class SiteListParser: NSObject, XMLParserDelegate {
    struct Site { var id: String?; var name: String?; var domain: String? }
    var sites: [Site] = []
    private var current: Site?
    private var element = ""
    private var nameLang: String?
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        element = name
        text = ""
        if name == "site" { current = Site(id: attributes["id"]) }
        if name == "name" { nameLang = attributes["lang"] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(data: CDATABlock, encoding: .utf8) ?? "" }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "name" where nameLang == nil || nameLang == "ko":
            if current?.name == nil, !value.isEmpty { current?.name = value }
        case "domain":
            current?.domain = value
        case "site":
            if let c = current { sites.append(c) }
            current = nil
        default: break
        }
        text = ""
    }
}
