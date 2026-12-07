import SwiftUI
import WebKit

/// 숨겨진 기능: 설정 → 일반 → 버전을 세 번 누르면 열리는 블록 쌓기 게임 (Windows 버전과 같은 게임)
struct GameWindowView: View {
    var body: some View {
        GameWebView()
            .frame(minWidth: 560, minHeight: 640)
            .navigationTitle(L("블록 쌓기"))
    }
}

struct GameWebView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let view = WKWebView(frame: .zero, configuration: config)
        view.setValue(false, forKey: "drawsBackground")
        if let url = Bundle.main.url(forResource: "blocks", withExtension: "html") {
            view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
