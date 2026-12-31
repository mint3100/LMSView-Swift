import Foundation

// MARK: - 파일 내용을 텍스트로 (MCP get_file_text)

/// 강의자료 파일에서 텍스트를 꺼낸다.
/// PDF, Word(.docx), PowerPoint(.pptx), Excel(.xlsx), 한글(.hwpx, .hwp), 텍스트·HTML·CSV 를 지원한다.
enum FileTextExtractor {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let supportedExtensions = ["pdf", "docx", "pptx", "xlsx", "hwpx", "hwp", "txt", "md", "csv", "tsv", "json", "xml", "html", "htm"]

    static func extract(from url: URL, fileName: String) throws -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let raw: String
        switch ext {
        case "pdf": raw = try pdf(url)
        case "docx": raw = try officeXML(url, entries: { $0 == "word/document.xml" }, paragraph: "w:p", tab: "w:tab", lineBreak: "w:br")
        case "pptx": raw = try slides(url)
        case "xlsx": raw = try spreadsheet(url)
        case "hwpx": raw = try officeXML(url, entries: { $0.hasPrefix("Contents/section") && $0.hasSuffix(".xml") },
                                         paragraph: "hp:p", tab: "hp:tab", lineBreak: "hp:lineBreak")
        case "hwp": raw = try HWPReader.text(of: url)
        case "html", "htm": raw = MCPTools.text(try plain(url)) ?? ""
        case "txt", "md", "csv", "tsv", "json", "xml": raw = try plain(url)
        default:
            throw Failure(message: L("이 파일 형식(.{0})은 내용을 읽을 수 없습니다. 지원 형식: {1}", ext.isEmpty ? "?" : ext,
                                     supportedExtensions.joined(separator: ", ")))
        }
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "[ \\t]+\n", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw Failure(message: ext == "pdf"
                          ? L("PDF 에 글자 정보가 없습니다. 스캔한 이미지로 된 문서일 수 있습니다.")
                          : L("파일에서 텍스트를 찾지 못했습니다."))
        }
        return text
    }

    // MARK: PDF

    /// PDFKit 은 이 프로세스를 앱으로 등록시켜 LMS View 가 열리지 않게 만들므로, 별도 도구(PDFTextHelper)에서 쓴다.
    private static func pdf(_ url: URL) throws -> String {
        let p = Process()
        p.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/lms-pdftext")
        p.arguments = [url.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus == 3 { throw Failure(message: L("암호가 걸린 PDF 라 읽을 수 없습니다.")) }
        guard p.terminationStatus == 0, let pages = try? JSONDecoder().decode([String].self, from: data) else {
            throw Failure(message: L("PDF 를 열 수 없습니다."))
        }
        var parts: [String] = []
        for (i, page) in pages.enumerated() {
            let s = page.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { continue }
            parts.append(pages.count > 1 ? L("[{0}쪽]", i + 1) + "\n" + s : s)
        }
        return parts.joined(separator: "\n\n")
    }

    // MARK: 텍스트

    private static func plain(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if let s = String(data: data, encoding: .utf8) { return s.hasPrefix("\u{FEFF}") ? String(s.dropFirst()) : s }
        let cp949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        if let s = String(data: data, encoding: cp949) { return s }
        if let s = String(data: data, encoding: .utf16) { return s }
        throw Failure(message: L("문자 인코딩을 알 수 없어 읽지 못했습니다."))
    }

    // MARK: ZIP + XML (docx, pptx, hwpx)

    private static func officeXML(_ url: URL, entries: (String) -> Bool, paragraph: String, tab: String, lineBreak: String) throws -> String {
        let names = try zipEntries(url).filter(entries).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !names.isEmpty else { throw Failure(message: L("문서 본문을 찾지 못했습니다. 파일이 손상되었을 수 있습니다.")) }
        return try names.map { xmlText(try zipEntry(url, $0), paragraph: paragraph, tab: tab, lineBreak: lineBreak) }
            .joined(separator: "\n\n")
    }

    private static func slides(_ url: URL) throws -> String {
        let names = try zipEntries(url)
            .filter { $0.range(of: "^ppt/slides/slide\\d+\\.xml$", options: .regularExpression) != nil }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !names.isEmpty else { throw Failure(message: L("슬라이드를 찾지 못했습니다. 파일이 손상되었을 수 있습니다.")) }
        return try names.enumerated().map { i, name in
            L("[슬라이드 {0}]", i + 1) + "\n" + xmlText(try zipEntry(url, name), paragraph: "a:p", tab: "a:tab", lineBreak: "a:br")
        }.joined(separator: "\n\n")
    }

    /// 시트마다 행을 탭으로 구분해 적는다 (공유 문자열·인라인 문자열·값)
    private static func spreadsheet(_ url: URL) throws -> String {
        let all = try zipEntries(url)
        let sheets = all.filter { $0.range(of: "^xl/worksheets/sheet\\d+\\.xml$", options: .regularExpression) != nil }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !sheets.isEmpty else { throw Failure(message: L("시트를 찾지 못했습니다. 파일이 손상되었을 수 있습니다.")) }
        var shared: [String] = []
        if all.contains("xl/sharedStrings.xml") {
            let xml = String(decoding: try zipEntry(url, "xl/sharedStrings.xml"), as: UTF8.self)
            shared = matches(xml, "<si\\b[^>]*>(.*?)</si>").map { si in
                matches(si, "<t\\b[^>]*>(.*?)</t>").map(unescape).joined()
            }
        }
        var names: [String] = []
        if all.contains("xl/workbook.xml") {
            let wb = String(decoding: try zipEntry(url, "xl/workbook.xml"), as: UTF8.self)
            names = matches(wb, "<sheet\\b[^>]*?name=\"([^\"]*)\"").map(unescape)
        }
        return try sheets.enumerated().map { i, sheet in
            let xml = String(decoding: try zipEntry(url, sheet), as: UTF8.self)
            let rows = matches(xml, "<row\\b[^>]*>(.*?)</row>").compactMap { row -> String? in
                let cells = cellRegex.matches(in: row, range: NSRange(row.startIndex..., in: row)).map { m -> String in
                    let attrs = substring(row, m.range(at: 1)), body = substring(row, m.range(at: 2))
                    let type = matches(attrs, "\\bt=\"([^\"]*)\"").first
                    if type == "inlineStr" { return matches(body, "<t\\b[^>]*>(.*?)</t>").map(unescape).joined() }
                    let v = matches(body, "<v>(.*?)</v>").first.map(unescape) ?? ""
                    if type == "s", let idx = Int(v), idx < shared.count { return shared[idx] }
                    return v
                }
                let line = cells.joined(separator: "\t")
                return line.trimmingCharacters(in: .whitespaces).isEmpty ? nil : line
            }
            let title = i < names.count ? names[i] : L("시트 {0}", i + 1)
            return "[\(title)]\n" + rows.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static let cellRegex = try! NSRegularExpression(pattern: "<c\\b([^>]*?)(?:/>|>(.*?)</c>)", options: .dotMatchesLineSeparators)

    private static func matches(_ s: String, _ pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { substring(s, $0.range(at: 1)) }
    }

    private static func substring(_ s: String, _ r: NSRange) -> String {
        guard r.location != NSNotFound, let range = Range(r, in: s) else { return "" }
        return String(s[range])
    }

    private static func unescape(_ s: String) -> String {
        var s = s
        for (k, v) in ["&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&#39;": "'", "&amp;": "&"] {
            s = s.replacingOccurrences(of: k, with: v)
        }
        return s
    }

    /// XML 에서 글자만: 문단 끝은 줄바꿈, 태그는 지우고 엔티티를 푼다.
    static func xmlText(_ data: Data, paragraph: String, tab: String, lineBreak: String) -> String {
        var s = String(decoding: data, as: UTF8.self)
        s = s.replacingOccurrences(of: "</\(paragraph)>", with: "\n")
        s = s.replacingOccurrences(of: "<\(tab)\\b[^>]*/>", with: "\t", options: .regularExpression)
        s = s.replacingOccurrences(of: "<\(lineBreak)\\b[^>]*/>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return unescape(s).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func zipEntries(_ url: URL) throws -> [String] {
        let out = try unzip(["-Z1", url.path], quiet: false)
        return String(decoding: out, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    private static func zipEntry(_ url: URL, _ name: String) throws -> Data {
        try unzip(["-p", url.path, name])
    }

    /// -Z(목록) 은 첫 인자여야 하므로 그때는 -qq 를 붙이지 않는다
    private static func unzip(_ args: [String], quiet: Bool = true) throws -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = (quiet ? ["-qq"] : []) + args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 || !data.isEmpty else {
            throw Failure(message: L("압축된 문서를 열지 못했습니다. 파일이 손상되었을 수 있습니다."))
        }
        return data
    }
}

// MARK: - 한글(.hwp, HWP 5.0) 본문 읽기

/// HWP 5.0 은 OLE 복합 문서다. BodyText/SectionN 스트림(대개 deflate 압축)의 문단 글자 레코드(HWPTAG_PARA_TEXT)를 모은다.
/// 배포용 문서처럼 본문이 암호화된 경우에는 미리보기 텍스트(PrvText)를 돌려준다.
enum HWPReader {
    static func text(of url: URL) throws -> String {
        let cfb = try CompoundFile(data: try Data(contentsOf: url))
        guard let header = cfb.stream(path: ["FileHeader"]), header.count >= 40,
              String(decoding: header.prefix(17), as: UTF8.self) == "HWP Document File" else {
            throw FileTextExtractor.Failure(message: L("한글(HWP 5.0) 문서가 아니거나 손상된 파일입니다."))
        }
        let flags = header.le32(36)
        let compressed = flags & 1 != 0, password = flags & 2 != 0, distribution = flags & 4 != 0
        if password { throw FileTextExtractor.Failure(message: L("암호가 걸린 한글 문서라 읽을 수 없습니다.")) }

        var sections: [String] = []
        if !distribution {
            let names = cfb.children(of: ["BodyText"]).filter { $0.hasPrefix("Section") }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            for name in names {
                guard var data = cfb.stream(path: ["BodyText", name]) else { continue }
                if compressed {
                    guard let inflated = try? (data as NSData).decompressed(using: .zlib) as Data else { continue }
                    data = inflated
                }
                sections.append(paragraphs(in: data))
            }
        }
        let body = sections.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty { return body }
        if let prv = cfb.stream(path: ["PrvText"]) {
            let preview = String(decoding: prv.utf16Units, as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !preview.isEmpty {
                return L("(배포용 문서라 앞부분 미리보기만 읽었습니다)") + "\n" + preview
            }
        }
        throw FileTextExtractor.Failure(message: distribution
                                        ? L("배포용(보호된) 한글 문서라 본문을 읽을 수 없습니다.")
                                        : L("한글 문서에서 텍스트를 찾지 못했습니다."))
    }

    /// 레코드 헤더: tag(10비트) | level(10비트) | size(12비트, 0xFFF 면 다음 4바이트가 크기)
    private static func paragraphs(in data: Data) -> String {
        var out = ""
        var pos = 0
        while pos + 4 <= data.count {
            let h = data.le32(pos)
            pos += 4
            let tag = h & 0x3FF
            var size = Int(h >> 20)
            if size == 0xFFF {
                guard pos + 4 <= data.count else { break }
                size = Int(data.le32(pos))
                pos += 4
            }
            guard size >= 0, pos + size <= data.count else { break }
            if tag == 67 { // HWPTAG_PARA_TEXT
                out += paraText(data.subdata(in: (data.startIndex + pos)..<(data.startIndex + pos + size))) + "\n"
            }
            pos += size
        }
        return out
    }

    /// 문단 글자: UTF-16LE. 0~31 은 제어 문자로, 확장·인라인 제어는 8글자(16바이트)를 차지한다.
    private static func paraText(_ data: Data) -> String {
        let units = data.utf16Units
        var chars: [UInt16] = []
        var i = 0
        while i < units.count {
            let u = units[i]
            switch u {
            case 9:                                   // 탭 (인라인 제어)
                chars.append(9); i += 8
            case 10:                                  // 줄바꿈
                chars.append(10); i += 1
            case 13:                                  // 문단 끝
                i += 1
            case 1, 2, 3, 11, 12, 14, 15, 16, 17, 18, 21, 22, 23, // 확장 제어 (표·그림·각주 등)
                 4, 5, 6, 7, 8, 19, 20:               // 인라인 제어
                i += 8
            case 24...29:                             // 하이픈 등
                i += 1
            case 30, 31:                              // 묶음 빈칸, 고정폭 빈칸
                chars.append(32); i += 1
            case 0..<32:
                i += 1
            default:
                chars.append(u); i += 1
            }
        }
        return String(decoding: chars, as: UTF16.self)
    }
}

/// 최소한의 OLE 복합 문서(Compound File Binary) 읽기
struct CompoundFile {
    private struct Entry {
        let name: String; let type: UInt8; let left: UInt32; let right: UInt32; let child: UInt32; let start: UInt32; let size: Int
    }

    private let data: Data
    private let sectorSize: Int
    private let miniSectorSize: Int
    private let miniCutoff: Int
    private var fat: [UInt32] = []
    private var miniFat: [UInt32] = []
    private var entries: [Entry] = []
    private var miniStream = Data()

    private static let endOfChain: UInt32 = 0xFFFF_FFFE
    private static let noStream: UInt32 = 0xFFFF_FFFF

    init(data: Data) throws {
        let bad = FileTextExtractor.Failure(message: L("한글(HWP 5.0) 문서가 아니거나 손상된 파일입니다."))
        guard data.count >= 512, data.prefix(8) == Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) else { throw bad }
        self.data = data
        let shift = Int(data.le16(0x1E)), miniShift = Int(data.le16(0x20))
        guard (9...16).contains(shift), (1...shift).contains(miniShift) else { throw bad }
        sectorSize = 1 << shift
        miniSectorSize = 1 << miniShift
        miniCutoff = Int(data.le32(0x38))

        // DIFAT: 헤더의 109개 + DIFAT 섹터 체인
        var fatSectors: [UInt32] = (0..<109).map { data.le32(0x4C + $0 * 4) }.filter { $0 < 0xFFFF_FFFA }
        var difat = data.le32(0x44)
        var guardCount = 0
        while difat < 0xFFFF_FFFA, guardCount < 10_000 {
            let base = offset(of: difat)
            guard base + sectorSize <= data.count else { break }
            let per = sectorSize / 4 - 1
            fatSectors += (0..<per).map { data.le32(base + $0 * 4) }.filter { $0 < 0xFFFF_FFFA }
            difat = data.le32(base + per * 4)
            guardCount += 1
        }
        for s in fatSectors {
            let base = offset(of: s)
            guard base + sectorSize <= data.count else { throw bad }
            fat += (0..<(sectorSize / 4)).map { data.le32(base + $0 * 4) }
        }

        let dir = read(chain: data.le32(0x30))
        var list: [Entry] = []
        var p = 0
        while p + 128 <= dir.count {
            let nameLen = Int(dir.le16(p + 64))
            let nameData = dir.subdata(in: (dir.startIndex + p)..<(dir.startIndex + p + max(0, min(64, nameLen) - 2)))
            list.append(Entry(name: String(decoding: nameData.utf16Units, as: UTF16.self), type: dir[dir.startIndex + p + 66],
                              left: dir.le32(p + 68), right: dir.le32(p + 72), child: dir.le32(p + 76),
                              start: dir.le32(p + 116), size: Int(dir.le32(p + 120))))
            p += 128
        }
        guard let root = list.first, root.type == 5 else { throw bad }
        entries = list
        miniStream = read(chain: root.start).prefix(root.size)
        let miniFatData = read(chain: data.le32(0x3C))
        miniFat = (0..<(miniFatData.count / 4)).map { miniFatData.le32($0 * 4) }
    }

    private func offset(of sector: UInt32) -> Int { (Int(sector) + 1) * sectorSize }

    private func read(chain start: UInt32) -> Data {
        var out = Data()
        var s = start
        var seen = Set<UInt32>()
        while s < 0xFFFF_FFFA, Int(s) < fat.count || fat.isEmpty, !seen.contains(s) {
            seen.insert(s)
            let base = offset(of: s)
            guard base + sectorSize <= data.count else { break }
            out.append(data.subdata(in: (data.startIndex + base)..<(data.startIndex + base + sectorSize)))
            guard Int(s) < fat.count else { break }
            s = fat[Int(s)]
        }
        return out
    }

    private func readMini(chain start: UInt32, size: Int) -> Data {
        var out = Data()
        var s = start
        var seen = Set<UInt32>()
        while s < 0xFFFF_FFFA, Int(s) < miniFat.count, !seen.contains(s), out.count < size {
            seen.insert(s)
            let base = Int(s) * miniSectorSize
            guard base + miniSectorSize <= miniStream.count else { break }
            out.append(miniStream.subdata(in: (miniStream.startIndex + base)..<(miniStream.startIndex + base + miniSectorSize)))
            s = miniFat[Int(s)]
        }
        return out.prefix(size)
    }

    /// 저장소(디렉터리) 아래 항목들의 인덱스 (레드블랙 트리를 순회)
    private func childIndices(of index: Int) -> [Int] {
        var out: [Int] = []
        var stack: [UInt32] = [entries[index].child]
        var seen = Set<UInt32>()
        while let i = stack.popLast() {
            guard i != Self.noStream, Int(i) < entries.count, !seen.contains(i) else { continue }
            seen.insert(i)
            out.append(Int(i))
            stack.append(entries[Int(i)].left)
            stack.append(entries[Int(i)].right)
        }
        return out
    }

    private func find(_ path: [String]) -> Int? {
        var current = 0
        for name in path {
            guard let next = childIndices(of: current).first(where: { entries[$0].name == name }) else { return nil }
            current = next
        }
        return current
    }

    func children(of path: [String]) -> [String] {
        guard let i = find(path) else { return [] }
        return childIndices(of: i).map { entries[$0].name }
    }

    func stream(path: [String]) -> Data? {
        guard let i = find(path), entries[i].type == 2 else { return nil }
        let e = entries[i]
        return e.size < miniCutoff ? readMini(chain: e.start, size: e.size) : read(chain: e.start).prefix(e.size)
    }
}

private extension Data {
    func le16(_ at: Int) -> UInt16 {
        let i = startIndex + at
        guard i + 2 <= endIndex else { return 0 }
        return UInt16(self[i]) | UInt16(self[i + 1]) << 8
    }

    func le32(_ at: Int) -> UInt32 {
        let i = startIndex + at
        guard i + 4 <= endIndex else { return 0 }
        return UInt32(self[i]) | UInt32(self[i + 1]) << 8 | UInt32(self[i + 2]) << 16 | UInt32(self[i + 3]) << 24
    }

    var utf16Units: [UInt16] {
        stride(from: 0, to: count - 1, by: 2).map { le16($0) }
    }
}
