import Foundation
import WebKit

/// 화면에 보이지 않는 웹뷰로 LearningX 세션(xn_api_token)을 다시 받는다. (Windows 버전과 같은 방식)
///  1) Canvas API 토큰으로 받은 일회용 웹 로그인 주소(/login/session_token)를 열어 Canvas 웹 세션을 만들고
///  2) 과목의 LearningX 외부 도구를 일회용 실행 주소(sessionless_launch)로 열면 LearningX 가 새 xn_api_token 을 발급한다.
@MainActor
enum HiddenWebSession {
    private static var webView: WKWebView?
    static var lastDiagnostics = ""

    private static func view() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let v = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768), configuration: config)
        v.customUserAgent = WebAgent.userAgent
        webView = v
        return v
    }

    /// 페이지를 열고 로딩이 끝날 때까지(최대 25초) 기다린다.
    private static func go(_ url: URL) async {
        let v = view()
        v.load(URLRequest(url: url))
        try? await Task.sleep(for: .milliseconds(400))
        for _ in 0..<100 where v.isLoading {
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    static func refreshLXToken(baseURL: URL, sessionURL: URL, tools: [(name: String, url: URL)]) async -> String? {
        guard let host = baseURL.host else { return nil }
        var log: [String] = []
        await go(sessionURL)
        if let t = await LXCookieReader.token(for: host) { return t }
        log.append("session ok=\(webView?.url?.host ?? "-")")
        for tool in tools {
            await go(tool.url)
            for _ in 0..<8 {
                if let t = await LXCookieReader.token(for: host) {
                    DebugLog.log("LearningX 토큰 발급: 도구 실행 (\(tool.name))")
                    return t
                }
                try? await Task.sleep(for: .seconds(1))
            }
            log.append("tool '\(tool.name)' url=\(webView?.url?.host ?? "-")")
        }
        lastDiagnostics = log.joined(separator: " | ")
        return nil
    }

    /// 다 쓰고 나면 메모리를 돌려준다.
    static func release() {
        webView?.stopLoading()
        webView = nil
    }
}

enum WebAgent {
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
}
