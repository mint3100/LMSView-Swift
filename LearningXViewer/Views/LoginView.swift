import SwiftUI
import WebKit

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        if app.isConfigured {
            MainView()
        } else {
            LoginView()
        }
    }
}

/// 처음 실행: 학교를 목록에서 고르고 LMS 에 한 번 로그인하면 끝난다.
/// (API 토큰 발급과 LearningX 연결은 로그인 창이 알아서 한다)
struct LoginView: View {
    @Environment(AppState.self) private var app
    @AppStorage("developerMode") private var developerMode = false
    @State private var schools: [School] = []
    @State private var loadError: String?
    @State private var loading = true
    @State private var search = ""
    @State private var selected: School?
    @State private var manualURL = ""
    @State private var manualToken = ""
    @State private var error: String?
    @State private var busy = false
    @State private var showLogin = false

    private var filtered: [School] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? schools : schools.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.host.localizedCaseInsensitiveContains(q) }
    }

    /// 로그인할 LMS 주소와 표시 이름 (직접 입력한 주소가 우선)
    private var target: (url: URL, name: String)? {
        if !manualURL.trimmingCharacters(in: .whitespaces).isEmpty {
            // 직접 입력한 주소도 학교 목록에 있으면 그 학교 이름을 쓴다.
            return LMSClient.normalize(manualURL).map { url in
                (url, url.host.flatMap { SchoolDirectory.school(host: $0, in: schools)?.name } ?? url.host ?? manualURL)
            }
        }
        if let s = selected, let u = LMSClient.normalize(s.domain) { return (u, s.name) }
        return nil
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "graduationcap.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.accentColor)
                    Text("LMS View").font(.largeTitle.bold())
                    Text(L("LearningX 2.0 (Canvas) LMS의 과목, 공지, 과제, 강의 영상, 성적, 일정을 한 곳에 정리해서 보여줍니다."))
                        .foregroundStyle(.secondary)

                    Text(L("학교 선택")).font(.headline).padding(.top, 6)
                    TextField(L("학교 이름 또는 주소로 검색"), text: $search)
                        .textFieldStyle(.roundedBorder)
                    schoolList
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout)
                    }
                    Button(action: login) {
                        Label(L("LMS 로그인"), systemImage: "key.fill").frame(minWidth: 140)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy || target == nil)

                    DisclosureGroup(L("목록에 없는 학교 (LMS 주소 직접 입력)")) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("LearningX(Canvas)를 쓰는 학교라면 주소를 넣고 [LMS 로그인]을 누르세요. 주소를 넣으면 목록 선택보다 우선합니다."))
                                .font(.caption).foregroundStyle(.secondary)
                            TextField(L("예: https://canvas.학교.ac.kr"), text: $manualURL).textFieldStyle(.roundedBorder)
                        }
                        .padding(.top, 6)
                    }
                    if developerMode {
                        DisclosureGroup(L("API 토큰 직접 입력 (고급)")) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L("LMS → 계정 → 설정 → 승인된 통합 → [+ 새 액세스 토큰]에서 발급한 토큰을 붙여넣습니다. 학교가 자동 발급을 막아 둔 경우에 씁니다."))
                                    .font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    SecureField(L("발급받은 Canvas 액세스 토큰"), text: $manualToken).textFieldStyle(.roundedBorder)
                                    Button(L("토큰으로 연결")) { Task { await connectWithToken() } }
                                        .disabled(busy || target == nil || manualToken.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                            }
                            .padding(.top, 6)
                        }
                    }
                }
                .padding(36)
            }
            .frame(width: 470)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L("시작하기")).font(.title3.bold())
                    step(1, L("왼쪽 목록에서 학교를 고릅니다."))
                    step(2, L("[LMS 로그인]을 누르면 앱 안에 학교 LMS 로그인 창이 열립니다. 평소처럼 학교 계정으로 로그인하세요."))
                    step(3, L("로그인이 끝나면 앱이 알아서 API 토큰을 발급하고 LearningX(할 일·출석·강의 영상)까지 연결합니다. 토큰은 LMS의 [계정 → 설정 → 승인된 통합]에 ‘LMS View (macOS)’로 표시되며, 언제든 그곳에서 삭제할 수 있습니다."))
                    step(4, L("창이 자동으로 닫히면 끝입니다. 다음부터는 로그인할 필요가 없습니다."))
                    Divider()
                    Label(L("비밀번호는 앱에 저장하지 않습니다. 발급된 토큰은 이 Mac의 사용자 계정만 읽을 수 있는 파일에 저장되며, 이 Mac과 학교 LMS 서버 사이에서만 사용됩니다."),
                          systemImage: "lock.shield")
                        .font(.callout).foregroundStyle(.secondary)
                    Label(L("학교 목록은 공식 LearningX Student 앱과 같은 목록(xinics.com)에서 받아옵니다."), systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .padding(36)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .task { await loadSchools(refresh: false) }
        .sheet(isPresented: $showLogin) { LXLoginSheet(createToken: true) }
    }

    @ViewBuilder private var schoolList: some View {
        if loading {
            VStack(spacing: 8) {
                ProgressView()
                Text(L("학교 목록을 불러오는 중…")).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 300)
        } else if let loadError {
            VStack(alignment: .leading, spacing: 8) {
                Text(loadError).foregroundStyle(.red).font(.callout)
                Button(L("다시 시도")) { Task { await loadSchools(refresh: true) } }
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
        } else {
            ScrollViewReader { proxy in
                List(filtered, selection: Binding(get: { selected?.id }, set: { id in selected = schools.first { $0.id == id } })) { s in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.name).lineLimit(1)
                        Text(s.host).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.vertical, 2)
                    .tag(s.id)
                    .id(s.id)
                }
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .onAppear { if let id = selected?.id { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.caption.bold())
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
                .foregroundStyle(.white)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func loadSchools(refresh: Bool) async {
        loading = true
        loadError = nil
        do {
            schools = try await SchoolDirectory.load(refresh: refresh)
            // 이전에 쓰던 학교를 미리 고른다.
            if let previous = LMSClient.normalize(app.baseURLString)?.host?.lowercased() {
                selected = schools.first { $0.host.lowercased() == previous }
            }
        } catch {
            loadError = error.localizedDescription
        }
        loading = false
    }

    private func login() {
        error = nil
        guard let target else {
            error = manualURL.isEmpty ? L("학교를 먼저 고르세요.") : L("LMS 주소가 올바르지 않습니다.")
            return
        }
        app.baseURLString = target.url.absoluteString
        UserDefaults.standard.set(target.url.absoluteString, forKey: "baseURL")
        UserDefaults.standard.set(target.name, forKey: "schoolName")
        showLogin = true
    }

    private func connectWithToken() async {
        guard let target, !busy else { return }
        busy = true
        error = nil
        UserDefaults.standard.set(target.name, forKey: "schoolName")
        do { try await app.connect(baseURL: target.url.absoluteString, token: manualToken) }
        catch { self.error = error.localizedDescription }
        busy = false
    }
}

// MARK: - LMS 로그인 창

/// 앱 안의 브라우저로 LMS 에 한 번 로그인하면
///  1) 로그인 세션으로 Canvas API 토큰을 발급하고 (LMS 설정의 '+ 새 액세스 토큰'과 같은 요청)
///  2) LearningX 세션 쿠키(xn_api_token)를 읽어 연결한다.
/// 비밀번호는 앱이 보지도 저장하지도 않는다. 로그인 화면은 학교 LMS(SSO) 페이지 그대로다.
struct LXLoginSheet: View {
    static let tokenPurpose = "LMS View (macOS)"

    /// Canvas API 토큰도 새로 발급할지. LearningX 만 다시 연결할 때는 false. 연결 전이면 항상 발급한다.
    var createToken: Bool = false

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var holder = WebViewHolder()
    @State private var status = L("학교 계정으로 로그인하세요. 로그인이 끝나면 자동으로 연결됩니다.")
    @State private var busy = false
    @State private var result: Bool?

    private var needToken: Bool { createToken || !app.isConfigured }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if busy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: result == true ? "checkmark.circle.fill" : result == false ? "exclamationmark.triangle.fill" : "key.fill")
                        .foregroundStyle(result == true ? .green : result == false ? .red : .secondary)
                }
                Text(status).font(.callout).lineLimit(2)
                Spacer()
                Text(SchoolDirectory.name(for: app.baseURL) ?? app.baseURL?.host ?? "").font(.caption).foregroundStyle(.secondary)
                Button(L("닫기")) { dismiss() }
            }
            .padding(12)
            Divider()
            if let url = app.baseURL {
                LoginWebView(url: url, holder: holder)
            }
        }
        .frame(minWidth: 960, minHeight: 700)
        .task { await run() }
    }

    private func setStatus(_ text: String, busy: Bool = false, ok: Bool? = nil) {
        status = text
        self.busy = busy
        result = ok
    }

    private func run() async {
        guard let base = app.baseURL, let host = base.host else { return }
        do {
            // 1) 로그인 끝날 때까지 기다리기
            while !Task.isCancelled {
                if needToken {
                    if onLMSPage(host), let r = await fetch("GET", "/api/v1/users/self"), r.status == 200 { break }
                } else if await LXCookieReader.token(for: host) != nil {
                    break
                }
                try await Task.sleep(for: .seconds(1.5))
            }
            // 2) API 토큰 발급 + 연결
            if needToken {
                setStatus(L("로그인되었습니다. API 토큰을 발급하는 중…"), busy: true)
                let token = try await createAPIToken()
                setStatus(L("LMS 연결을 확인하는 중…"), busy: true)
                try await app.connect(baseURL: base.absoluteString, token: token)
            }
            // 3) LearningX 연결
            setStatus(L("LearningX(할 일·출석·강의 영상)를 연결하는 중…"), busy: true)
            if let lx = await waitForLXToken(base: base, host: host) {
                app.setLXToken(lx)
                setStatus(L("연결되었습니다! (학번 {0})", JWT.userLogin(lx) ?? "?"), ok: true)
            } else {
                setStatus(L("LMS는 연결되었지만 LearningX 세션을 찾지 못했습니다. 나중에 설정 → LearningX 에서 다시 로그인하세요."), ok: false)
                try await Task.sleep(for: .seconds(3.5))
            }
            try await Task.sleep(for: .seconds(1.2))
            dismiss()
        } catch is CancellationError {
        } catch {
            setStatus(error.localizedDescription, ok: false)
        }
    }

    private func onLMSPage(_ host: String) -> Bool {
        holder.view?.url?.host?.lowercased() == host.lowercased()
    }

    private func waitForLXToken(base: URL, host: String) async -> String? {
        for i in 0..<20 {
            if let t = await LXCookieReader.token(for: host) { return t }
            if i == 5 { holder.view?.load(URLRequest(url: base)) }
            try? await Task.sleep(for: .seconds(1))
        }
        return nil
    }

    // MARK: 토큰 발급

    private func createAPIToken() async throws -> String {
        let body = #"{"token":{"purpose":"\#(Self.tokenPurpose)"}}"#
        var r = await fetch("POST", "/api/v1/users/self/tokens", body: body, contentType: "application/json")
        if r?.status == 404 {
            // 예전 Canvas: 설정 화면의 토큰 생성 엔드포인트
            let purpose = Self.tokenPurpose.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            r = await fetch("POST", "/profile/tokens", body: "access_token%5Bpurpose%5D=\(purpose)",
                            contentType: "application/x-www-form-urlencoded")
        }
        guard let res = r else { throw MCPToolError(L("LMS 응답이 없습니다. 잠시 뒤 다시 시도하세요.")) }
        if res.status == 401 || res.status == 403 {
            throw MCPToolError(L("이 학교는 앱에서 API 토큰을 발급하지 못하게 막아 두었습니다. 설정 → 일반 → 개발자 모드를 켜고 [API 토큰 직접 입력]을 이용하세요."))
        }
        guard (200..<300).contains(res.status) else { throw MCPToolError(L("API 토큰을 발급하지 못했습니다. (서버 응답 {0})", res.status)) }
        if let token = Self.parseToken(res.body) {
            DebugLog.log("Canvas API 토큰 발급 완료")
            return token
        }
        throw MCPToolError(L("발급된 토큰을 응답에서 찾지 못했습니다. [API 토큰 직접 입력]을 이용하세요."))
    }

    /// 전체 토큰: "숫자~문자열"(새 Canvas) 또는 접두사 없는 긴 문자열(예전 Canvas 의 visible_token)
    static func parseToken(_ raw: String) -> String? {
        var body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("while(1);") { body = String(body.dropFirst("while(1);".count)) }
        guard let data = body.data(using: .utf8), let json = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        func valid(_ s: String) -> Bool { s.range(of: #"^(\d+~)?[A-Za-z0-9]{32,}$"#, options: .regularExpression) != nil }
        func find(_ v: JSONValue, depth: Int) -> String? {
            guard case .object = v, depth <= 2 else { return nil }
            for key in ["token", "full_token", "visible_token", "access_token"] {
                guard let child = v[key] else { continue }
                if case .string(let s) = child, valid(s) { return s }
                if let nested = find(child, depth: depth + 1) { return nested }
            }
            return nil
        }
        return find(json, depth: 0)
    }

    // MARK: 페이지 안에서 같은 출처 요청 (로그인 쿠키 + CSRF 토큰)

    private struct FetchResult { let status: Int; let body: String }

    private func fetch(_ method: String, _ path: String, body: String? = nil, contentType: String? = nil) async -> FetchResult? {
        guard let view = holder.view else { return nil }
        let script = """
        const m = document.cookie.match(/(?:^|;\\s*)_csrf_token=([^;]+)/);
        const headers = { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' };
        if (m) headers['X-CSRF-Token'] = decodeURIComponent(m[1]);
        if (ct) headers['Content-Type'] = ct;
        const r = await fetch(path, { method: method, credentials: 'same-origin', headers: headers, body: body === null ? undefined : body });
        return { status: r.status, body: await r.text() };
        """
        do {
            let value = try await view.callAsyncJavaScript(
                script,
                arguments: ["path": path, "method": method, "body": body ?? NSNull(), "ct": contentType ?? NSNull()],
                in: nil, contentWorld: .page)
            guard let dict = value as? [String: Any] else { return nil }
            return FetchResult(status: (dict["status"] as? NSNumber)?.intValue ?? 0, body: dict["body"] as? String ?? "")
        } catch {
            DebugLog.log("로그인 창 요청 실패: \(error.localizedDescription)", level: .error)
            return nil
        }
    }
}

@MainActor
final class WebViewHolder {
    var view: WKWebView?
}

struct LoginWebView: NSViewRepresentable {
    let url: URL
    let holder: WebViewHolder

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.customUserAgent = WebAgent.userAgent
        view.uiDelegate = context.coordinator
        view.load(URLRequest(url: url))
        holder.view = view
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// SSO 페이지가 새 창(target=_blank)을 열면 같은 화면에서 이어서 연다.
    final class Coordinator: NSObject, WKUIDelegate {
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
            return nil
        }
    }
}
