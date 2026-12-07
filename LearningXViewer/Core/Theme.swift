import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 테마: 모드(시스템/라이트/다크), 강조색, 배경 이미지. Windows 버전과 같은 설정 항목·같은 테마 파일(.lvtheme).
@MainActor @Observable
final class ThemeSettings {
    static let shared = ThemeSettings()

    /// "system" | "light" | "dark"
    var mode: String { didSet { save("appTheme", mode); applyAppearance() } }
    /// "#RRGGBB", 빈 문자열 = macOS 강조색
    var accentHex: String { didSet { save("accentColor", accentHex) } }
    /// "fill" | "fit" | "stretch" | "center"
    var fit: String { didSet { save("bgFit", fit) } }
    /// 배경 이미지 진하기 0~100
    var opacity: Double { didSet { save("bgOpacity", Int(opacity)) } }
    /// 카드 불투명도 0~100 (배경 이미지가 있을 때)
    var cardOpacity: Double { didSet { save("cardOpacity", Int(cardOpacity)) } }
    private(set) var backgroundImage: NSImage?
    private(set) var backgroundPath: URL?

    private init() {
        let d = UserDefaults.standard
        mode = d.string(forKey: "appTheme") ?? "system"
        accentHex = d.string(forKey: "accentColor") ?? ""
        fit = d.string(forKey: "bgFit") ?? "fill"
        opacity = Double(d.object(forKey: "bgOpacity") as? Int ?? 80)
        cardOpacity = Double(d.object(forKey: "cardOpacity") as? Int ?? 85)
        loadBackground()
    }

    private func save(_ key: String, _ value: Any) { UserDefaults.standard.set(value, forKey: key) }

    static var directory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LearningXViewer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: 적용

    var accent: Color? { Color(hexString: accentHex) }
    var hasBackground: Bool { backgroundImage != nil }

    func applyAppearance() {
        switch mode {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    // MARK: 배경 이미지

    private func loadBackground() {
        let exts = ["png", "jpg", "jpeg", "heic", "gif", "webp", "bmp", "tiff"]
        backgroundPath = exts.map { Self.directory.appendingPathComponent("background.\($0)") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
        backgroundImage = backgroundPath.flatMap { NSImage(contentsOf: $0) }
    }

    static let maxImageBytes = 32 * 1024 * 1024

    /// 이미지 파일을 배경으로 쓴다 (앱 데이터 폴더로 복사)
    func setBackground(from url: URL) throws {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Self.maxImageBytes else { throw MCPToolError(L("32MB 이하의 이미지를 골라 주세요.")) }
        guard NSImage(contentsOf: url) != nil else { throw MCPToolError(L("이미지를 읽을 수 없습니다.")) }
        removeBackground()
        let dest = Self.directory.appendingPathComponent("background." + url.pathExtension.lowercased())
        try FileManager.default.copyItem(at: url, to: dest)
        loadBackground()
    }

    func removeBackground() {
        if let p = backgroundPath { try? FileManager.default.removeItem(at: p) }
        backgroundPath = nil
        backgroundImage = nil
    }

    func resetToDefaults() {
        mode = "system"; accentHex = ""; fit = "fill"; opacity = 80; cardOpacity = 85
        removeBackground()
    }

    func pickBackground() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try setBackground(from: url) } catch { NSAlert(error: error).runModal() }
    }
}

extension Color {
    /// "#RRGGBB" → Color
    init?(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(hex: v)
    }

    var hexString: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "" }
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}

// MARK: - 화면에 적용하는 도우미

/// 배경 이미지 (내용 영역 뒤)
struct ThemeBackground: View {
    @State private var theme = ThemeSettings.shared

    var body: some View {
        GeometryReader { geo in
            if let img = theme.backgroundImage {
                Group {
                    switch theme.fit {
                    case "fit":
                        Image(nsImage: img).resizable().scaledToFit()
                    case "stretch":
                        Image(nsImage: img).resizable()
                    case "center":
                        Image(nsImage: img)
                    default:
                        Image(nsImage: img).resizable().scaledToFill()
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .opacity(theme.opacity / 100)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

extension View {
    /// 카드 배경: 배경 이미지가 있으면 설정한 불투명도로 비친다.
    func cardSurface(cornerRadius: CGFloat = 12) -> some View {
        modifier(CardSurface(cornerRadius: cornerRadius))
    }

    /// 앱 전체에 테마(강조색) 적용
    func themed() -> some View { modifier(ThemedRoot()) }
}

private struct CardSurface: ViewModifier {
    let cornerRadius: CGFloat
    @State private var theme = ThemeSettings.shared

    func body(content: Content) -> some View {
        if theme.hasBackground {
            content.background(Color(nsColor: .controlBackgroundColor).opacity(theme.cardOpacity / 100),
                               in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            content.background(.background.secondary, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }
}

private struct ThemedRoot: ViewModifier {
    @State private var theme = ThemeSettings.shared

    func body(content: Content) -> some View {
        if let accent = theme.accent {
            content.tint(accent).accentColor(accent)
        } else {
            content
        }
    }
}

// MARK: - 테마 파일 (.lvtheme)

/// zip 파일. 안에 theme.json (설정)과 배경 이미지(있으면 background.확장자)가 들어 있다. Windows 버전과 같은 형식.
///
///     { "format": 1, "app": "LMS View", "name": "테마 이름",
///       "appTheme": "system" | "light" | "dark", "accentColor": "#RRGGBB" | "",
///       "background": { "image": "background.png", "fit": "fill", "opacity": 80, "cardOpacity": 85 } | null }
@MainActor
enum ThemeFiles {
    static let fileExtension = "lvtheme"
    static let maxFileBytes = 40 * 1024 * 1024
    static let maxJSONBytes = 64 * 1024
    private static let imageExtensions = ["png", "jpg", "jpeg", "bmp", "gif", "webp", "heic", "tiff"]

    struct Package {
        let name: String
        let mode: String
        let accent: String
        let image: URL?
        let fit: String
        let opacity: Int
        let cardOpacity: Int
    }

    static var contentType: UTType { UTType(filenameExtension: fileExtension) ?? .zip }

    // MARK: 내보내기

    static func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = L("내 테마") + "." + fileExtension
        panel.allowedContentTypes = [contentType]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try write(to: url, name: String(url.deletingPathExtension().lastPathComponent.prefix(60)))
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    static func write(to url: URL, name: String) throws {
        let t = ThemeSettings.shared
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("lvtheme-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        var json: [String: Any] = [
            "format": 1, "app": "LMS View", "name": name,
            "appTheme": t.mode, "accentColor": t.accentHex
        ]
        if let bg = t.backgroundPath {
            // Windows 버전이 읽을 수 있는 형식(png·jpg·jpeg·bmp·gif·webp)이 아니면 PNG 로 바꿔 넣는다.
            var ext = bg.pathExtension.lowercased()
            let portable = ["png", "jpg", "jpeg", "bmp", "gif", "webp"]
            if portable.contains(ext) {
                try fm.copyItem(at: bg, to: tmp.appendingPathComponent("background." + ext))
            } else {
                guard let img = NSImage(contentsOf: bg), let tiff = img.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
                    throw MCPToolError(L("이미지를 읽을 수 없습니다."))
                }
                ext = "png"
                try png.write(to: tmp.appendingPathComponent("background.png"))
            }
            let file = "background." + ext
            json["background"] = ["image": file, "fit": t.fit, "opacity": Int(t.opacity), "cardOpacity": Int(t.cardOpacity)]
        } else {
            json["background"] = NSNull()
        }
        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: tmp.appendingPathComponent("theme.json"))
        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        try runDitto(["-c", "-k", "--norsrc", tmp.path, url.path])
    }

    // MARK: 불러오기

    static func pickAndImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [contentType]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importWithConfirm(url)
    }

    /// 파일 내용을 보여 주고 확인을 받은 뒤 적용한다 (파일을 두 번 눌러 연 경우에도 쓴다).
    static func importWithConfirm(_ url: URL) {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("lvtheme-in-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        let package: Package
        do { package = try read(url, into: tmp) } catch {
            let alert = NSAlert()
            alert.messageText = L("테마를 불러올 수 없습니다")
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return
        }
        let mode = package.mode == "light" ? L("라이트") : package.mode == "dark" ? L("다크") : L("시스템 설정")
        let imageSize = package.image.flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0
        let alert = NSAlert()
        alert.messageText = L("'{0}' 테마를 적용할까요?", package.name)
        alert.informativeText = [
            L("모드: {0}", mode),
            L("강조색: {0}", package.accent.isEmpty ? L("macOS 강조색") : package.accent),
            L("배경 이미지: {0}", package.image == nil ? L("없음") : L("있음 ({0})", Fmt.bytes(imageSize))),
            "",
            L("지금 테마 설정(배경 이미지 포함)이 이 테마로 바뀝니다.")
        ].joined(separator: "\n")
        alert.addButton(withTitle: L("적용"))
        alert.addButton(withTitle: L("취소"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        apply(package)
    }

    static func read(_ url: URL, into tmp: URL) throws -> Package {
        let fm = FileManager.default
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxFileBytes else { throw MCPToolError(L("테마 파일이 너무 큽니다.")) }
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        try runDitto(["-x", "-k", url.path, tmp.path])
        let jsonURL = tmp.appendingPathComponent("theme.json")
        guard let attrs = try? fm.attributesOfItem(atPath: jsonURL.path), (attrs[.size] as? Int ?? 0) <= maxJSONBytes,
              let data = try? Data(contentsOf: jsonURL),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MCPToolError(L("LMS View 테마 파일이 아닙니다."))
        }
        guard (json["format"] as? Int ?? 0) <= 1 else { throw MCPToolError(L("더 새로운 버전의 테마 파일입니다. 앱을 업데이트하세요.")) }
        let mode = (json["appTheme"] as? String).flatMap { ["system", "light", "dark"].contains($0) ? $0 : nil } ?? "system"
        let accentRaw = json["accentColor"] as? String ?? ""
        let accent = Color(hexString: accentRaw) != nil ? accentRaw.uppercased() : ""
        var image: URL?
        var fit = "fill", opacity = 80, cardOpacity = 85
        if let bg = json["background"] as? [String: Any], let file = bg["image"] as? String {
            let name = (file as NSString).lastPathComponent   // 경로 이동 방지
            let candidate = tmp.appendingPathComponent(name)
            let ext = candidate.pathExtension.lowercased()
            let imgSize = (try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if imageExtensions.contains(ext), imgSize > 0, imgSize <= ThemeSettings.maxImageBytes, NSImage(contentsOf: candidate) != nil {
                image = candidate
            }
            if let f = bg["fit"] as? String, ["fill", "fit", "stretch", "center"].contains(f) { fit = f }
            opacity = min(100, max(0, bg["opacity"] as? Int ?? 80))
            cardOpacity = min(100, max(0, bg["cardOpacity"] as? Int ?? 85))
        }
        let name = (json["name"] as? String).map { String($0.trimmingCharacters(in: .whitespaces).prefix(60)) } ?? url.deletingPathExtension().lastPathComponent
        return Package(name: name, mode: mode, accent: accent, image: image, fit: fit, opacity: opacity, cardOpacity: cardOpacity)
    }

    static func apply(_ p: Package) {
        let t = ThemeSettings.shared
        t.mode = p.mode
        t.accentHex = p.accent
        t.fit = p.fit
        t.opacity = Double(p.opacity)
        t.cardOpacity = Double(p.cardOpacity)
        if let img = p.image { try? t.setBackground(from: img) } else { t.removeBackground() }
    }

    private static func runDitto(_ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw MCPToolError(L("테마 파일을 처리하지 못했습니다.")) }
    }
}
