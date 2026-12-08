import Foundation

/// 화면 문구 번역 (Windows 버전과 같은 방식·같은 번역표).
/// 코드에는 한국어 원문을 쓰고 `L("원문")` 으로 감싼다. 번역표는 Strings/{en,ja,zh}.json (한국어 원문 → 번역).
/// 서식이 있는 문구는 `L("{0}개 남음", n)` 처럼 {0}, {1} 자리표시를 쓴다. 표에 없으면 원문을 보여 준다.
enum Loc {
    /// 설정에서 고를 수 있는 언어 (코드, 그 언어로 쓴 이름)
    static let languages: [(code: String, name: String)] = [("ko", "한국어"), ("en", "English"), ("ja", "日本語"), ("zh", "简体中文")]

    nonisolated(unsafe) private static var table: [String: String]?
    nonisolated(unsafe) private static var loadedCode: String?
    private static let lock = NSLock()

    /// 설정 값: "system"(macOS 언어를 따름) 또는 언어 코드
    static var setting: String {
        let s = UserDefaults.standard.string(forKey: "language") ?? ""
        return s.isEmpty ? "system" : s
    }

    /// 지금 화면 언어 (ko / en / ja / zh)
    static var current: String {
        let app = appLanguage
        // MCP 출력(에이전트가 읽는 내용)은 앱 언어가 한국어면 한국어, 그 밖에는 영어
        if isMCP { return app == "ko" ? "ko" : "en" }
        return app
    }

    /// 설정(또는 macOS 언어)으로 정해지는 앱 화면 언어
    private static var appLanguage: String {
        let s = setting
        if s != "system", languages.contains(where: { $0.code == s }) { return s }
        for pref in Locale.preferredLanguages {
            let code = String(pref.prefix(2))
            if languages.contains(where: { $0.code == code }) { return code }
        }
        return "ko"
    }

    static let isMCP = CommandLine.arguments.contains("--mcp")

    /// 날짜 표시용 로캘
    static var locale: Locale {
        switch current {
        case "en": return Locale(identifier: "en_US")
        case "ja": return Locale(identifier: "ja_JP")
        case "zh": return Locale(identifier: "zh_CN")
        default: return Locale(identifier: "ko_KR")
        }
    }

    static func translate(_ key: String) -> String {
        lock.lock(); defer { lock.unlock() }
        let code = current
        if code == "ko" { return key }
        if loadedCode != code {
            loadedCode = code
            table = readTable(code)
        }
        return table?[key] ?? key
    }

    /// 언어를 바꾼 뒤 번역표를 다시 읽게 한다.
    static func reload() {
        lock.lock(); defer { lock.unlock() }
        loadedCode = nil
        table = nil
    }

    private static func readTable(_ code: String) -> [String: String]? {
        guard let url = Bundle.main.url(forResource: code, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        return dict
    }
}

/// 번역 + {0} {1} 자리표시 채우기
func L(_ key: String, _ args: Any...) -> String {
    var s = Loc.translate(key)
    for (i, a) in args.enumerated() {
        s = s.replacingOccurrences(of: "{\(i)}", with: "\(a)")
    }
    return s
}
