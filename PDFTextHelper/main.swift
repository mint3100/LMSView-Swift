import Foundation
import PDFKit

// PDF 파일의 쪽별 텍스트를 JSON 배열로 출력하는 보조 도구 (LMS View 의 MCP 서버가 실행한다).
//
// PDFKit 을 쓰면 macOS 가 그 프로세스를 앱으로 등록한다. MCP 서버는 앱과 같은 번들에서 실행되므로,
// 서버가 등록되면 macOS 는 LMS View 가 이미 켜져 있다고 보고 앱을 열지 않는다(오류 -600).
// 그래서 PDFKit 은 앱 번들로 취급되지 않는 이 도구에서만 쓴다.
//
// 종료 코드: 0 성공, 2 열 수 없음, 3 암호가 걸림, 64 잘못된 인자

guard CommandLine.arguments.count == 2 else { exit(64) }
guard let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])) else { exit(2) }
if doc.isLocked { exit(3) }
let pages = (0..<doc.pageCount).map { doc.page(at: $0)?.string ?? "" }
guard let data = try? JSONEncoder().encode(pages) else { exit(2) }
FileHandle.standardOutput.write(data)
