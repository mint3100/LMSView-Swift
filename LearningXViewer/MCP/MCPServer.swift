import Foundation

/// Model Context Protocol 서버 (stdio, 줄 단위 JSON-RPC 2.0).
/// `LearningXViewer --mcp` 로 실행되며, 앱이 저장한 토큰(SecretStore)으로 LMS 에 접근한다.
final class MCPServer: @unchecked Sendable {
    static let shared = MCPServer()
    /// 지원하는 MCP 프로토콜 버전 (최신 순)
    static let supportedProtocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    static let serverVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.3.0"
    private let outputLock = NSLock()

    static func start() {
        UserDefaults.standard.register(defaults: AppDefaults.values)
        let server = shared
        let thread = Thread { server.readLoop() }
        thread.name = "mcp-stdin"
        thread.start()
        log("LMS View MCP 서버 시작 (stdio)")
    }

    static func log(_ message: String) {
        FileHandle.standardError.write(Data("[learningx-mcp] \(message)\n".utf8))
    }

    // MARK: 입출력

    private func readLoop() {
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            guard let data = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) else {
                send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
                continue
            }
            if let batch = object as? [[String: Any]] {
                batch.forEach(handle)
            } else if let message = object as? [String: Any] {
                handle(message)
            }
        }
        // 클라이언트가 stdin 을 닫으면 종료
        exit(0)
    }

    private func send(_ message: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
        data.append(0x0A)
        outputLock.lock()
        FileHandle.standardOutput.write(data)
        outputLock.unlock()
    }

    // MARK: 요청 처리

    private struct RPCError: Error {
        let code: Int
        let message: String
    }

    private func handle(_ message: [String: Any]) {
        guard let method = message["method"] as? String else { return } // 클라이언트의 응답은 무시
        let id = message["id"]
        let params = message["params"] as? [String: Any] ?? [:]
        Task {
            do {
                let result = try await self.dispatch(method, params)
                if let id { self.send(["jsonrpc": "2.0", "id": id, "result": result]) }
            } catch let e as RPCError {
                if let id { self.send(["jsonrpc": "2.0", "id": id, "error": ["code": e.code, "message": e.message]]) }
            } catch {
                if let id { self.send(["jsonrpc": "2.0", "id": id, "error": ["code": -32603, "message": error.localizedDescription]]) }
            }
        }
    }

    private func dispatch(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        switch method {
        case "initialize":
            // 클라이언트가 요청한 버전을 지원하면 그대로, 아니면 지원하는 최신 버전으로 답한다 (클라이언트가 계속할지 정함)
            let requested = params["protocolVersion"] as? String
            let version = requested.flatMap { Self.supportedProtocolVersions.contains($0) ? $0 : nil } ?? Self.supportedProtocolVersions[0]
            return [
                "protocolVersion": version,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "learningx-viewer", "title": "LMS View", "version": Self.serverVersion],
                "instructions": MCPTools.instructions
            ]
        case "ping":
            return [:]
        case "tools/list":
            return ["tools": MCPTools.definitions]
        case "tools/call":
            guard let name = params["name"] as? String else { throw RPCError(code: -32602, message: L("name 이 필요합니다")) }
            let args = params["arguments"] as? [String: Any] ?? [:]
            MCPServer.log("tools/call \(name)")
            do {
                let text = try await MCPTools.call(name, MCPArgs(raw: args))
                var result: [String: Any] = ["content": [["type": "text", "text": text]], "isError": false]
                // 같은 내용을 구조화된 결과로도 보낸다 (outputSchema: object)
                if let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
                    result["structuredContent"] = object
                }
                return result
            } catch let e as MCPToolError where e.unknownTool {
                throw RPCError(code: -32602, message: e.message)
            } catch {
                return ["content": [["type": "text", "text": L("오류: {0}", MCPTools.describe(error))]], "isError": true]
            }
        case "resources/list":
            return ["resources": []]
        case "resources/templates/list":
            return ["resourceTemplates": []]
        case "prompts/list":
            return ["prompts": []]
        default:
            if method.hasPrefix("notifications/") { return [:] }
            throw RPCError(code: -32601, message: "Method not found: \(method)")
        }
    }
}

struct MCPToolError: LocalizedError {
    let message: String
    var unknownTool = false
    init(_ message: String, unknownTool: Bool = false) {
        self.message = message
        self.unknownTool = unknownTool
    }
    var errorDescription: String? { message }
}

/// tools/call 인자 읽기 도우미
struct MCPArgs {
    let raw: [String: Any]

    func int(_ key: String) -> Int? {
        if let n = raw[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.intValue }
        if let s = raw[key] as? String { return Int(s) }
        return nil
    }

    func requireInt(_ key: String) throws -> Int {
        guard let v = int(key) else { throw MCPToolError(L("'{0}'(정수) 인자가 필요합니다.", key)) }
        return v
    }

    func string(_ key: String) -> String? {
        if let s = raw[key] as? String, !s.isEmpty { return s }
        if let n = raw[key] as? NSNumber { return n.stringValue }
        return nil
    }

    func requireString(_ key: String) throws -> String {
        guard let v = string(key) else { throw MCPToolError(L("'{0}'(문자열) 인자가 필요합니다.", key)) }
        return v
    }

    func bool(_ key: String) -> Bool? {
        if let b = raw[key] as? Bool { return b }
        if let s = raw[key] as? String { return ["true", "1", "yes"].contains(s.lowercased()) }
        return nil
    }
}
