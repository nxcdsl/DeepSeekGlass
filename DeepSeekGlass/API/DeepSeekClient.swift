import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct SSEEvent: Sendable {
    var name: String
    var data: String
}

struct DeepSeekClient: Sendable {
    var baseURL: String
    var apiKey: String
    var provider: APIProvider = .deepseek

    private var trimmedBase: String {
        var value = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        return value.isEmpty ? "https://api.deepseek.com" : value
    }

    /// Root for DeepSeek's own endpoints (api.deepseek.com).
    private var root: String { trimmedBase }

    /// Root for OpenAI-compatible endpoints. Accepts both
    /// "http://host:8081" and "http://host:8081/v1".
    private var apiRoot: String {
        var value = trimmedBase
        if value.hasSuffix("/v1") {
            value = String(value.dropLast(3))
            while value.hasSuffix("/") { value.removeLast() }
        }
        return value
    }

    // MARK: - Chat

    func streamMessages(body: Data) -> AsyncThrowingStream<SSEEvent, Error> {
        provider == .deepseek ? streamAnthropic(body: body) : streamOpenAI(body: body)
    }

    // MARK: - Chat (Anthropic-compatible Messages API)

    private func streamAnthropic(body: Data) -> AsyncThrowingStream<SSEEvent, Error> {
        let key = apiKey
        guard let endpoint = URL(string: root + "/anthropic/v1/messages") else {
            return AsyncThrowingStream { $0.finish(throwing: APIError(status: 0, message: "API 地址无效")) }
        }

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: endpoint)
                    request.httpMethod = "POST"
                    request.timeoutInterval = 600
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue(key, forHTTPHeaderField: "x-api-key")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.httpBody = body

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw APIError(status: 0, message: "没有收到服务器响应")
                    }
                    if !(200..<300).contains(http.statusCode) {
                        var data = Data()
                        for try await byte in bytes { data.append(byte) }
                        throw Self.error(from: data, status: http.statusCode)
                    }

                    var eventName = ""
                    for try await rawLine in bytes.lines {
                        let line = rawLine.trimmingCharacters(in: .newlines)
                        if line.isEmpty {
                            eventName = ""
                            continue
                        }
                        if line.hasPrefix(":") { continue }
                        if line.hasPrefix("event:") {
                            eventName = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                            guard !payload.isEmpty, payload != "[DONE]" else { continue }
                            continuation.yield(SSEEvent(name: eventName, data: payload))
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - Chat (OpenAI-compatible, local servers)

    private func streamOpenAI(body: Data) -> AsyncThrowingStream<SSEEvent, Error> {
        let key = apiKey
        guard let payload = Self.openAIPayload(from: body) else {
            return AsyncThrowingStream { $0.finish(throwing: APIError(status: 0, message: "请求内容为空")) }
        }
        guard let endpoint = URL(string: apiRoot + "/v1/chat/completions") else {
            return AsyncThrowingStream { $0.finish(throwing: APIError(status: 0, message: "API 地址无效")) }
        }

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: endpoint)
                    request.httpMethod = "POST"
                    request.timeoutInterval = 600
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.httpBody = payload

                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw APIError(status: 0, message: "没有收到服务器响应")
                    }
                    if !(200..<300).contains(http.statusCode) {
                        var data = Data()
                        for try await byte in bytes { data.append(byte) }
                        throw Self.error(from: data, status: http.statusCode)
                    }

                    var blockStarted = false
                    var stopReason = "end_turn"
                    var usage: [String: Any] = [:]

                    func emit(_ name: String, _ object: [String: Any]) {
                        guard let data = try? JSONSerialization.data(withJSONObject: object),
                              let text = String(data: data, encoding: .utf8) else { return }
                        continuation.yield(SSEEvent(name: name, data: text))
                    }

                    func startBlockIfNeeded() {
                        guard !blockStarted else { return }
                        blockStarted = true
                        emit("content_block_start", [
                            "type": "content_block_start",
                            "index": 0,
                            "content_block": ["type": "text", "text": ""]
                        ])
                    }

                    for try await rawLine in bytes.lines {
                        let line = rawLine.trimmingCharacters(in: .newlines)
                        guard line.hasPrefix("data:") else { continue }
                        let payloadText = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                        if payloadText.isEmpty { continue }
                        if payloadText == "[DONE]" { break }
                        guard let data = payloadText.data(using: .utf8),
                              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                            continue
                        }
                        if let error = object["error"] as? [String: Any] {
                            let message = error["message"] as? String ?? "服务端返回错误"
                            throw APIError(status: 0, message: message)
                        }
                        if let usageObject = object["usage"] as? [String: Any], !usageObject.isEmpty {
                            usage = usageObject
                        }
                        guard let choices = object["choices"] as? [[String: Any]],
                              let choice = choices.first else { continue }
                        if let delta = choice["delta"] as? [String: Any] {
                            if let text = delta["content"] as? String, !text.isEmpty {
                                startBlockIfNeeded()
                                emit("content_block_delta", [
                                    "type": "content_block_delta",
                                    "index": 0,
                                    "delta": ["type": "text_delta", "text": text]
                                ])
                            }
                        }
                        if let finish = choice["finish_reason"] as? String, !finish.isEmpty {
                            stopReason = Self.mapFinish(finish)
                        }
                    }

                    startBlockIfNeeded()
                    emit("content_block_stop", ["type": "content_block_stop", "index": 0])

                    var normalized: [String: Any] = usage
                    let input = usage["prompt_tokens"] as? Int ?? usage["input_tokens"] as? Int ?? 0
                    let output = usage["completion_tokens"] as? Int ?? usage["output_tokens"] as? Int ?? 0
                    normalized["input_tokens"] = input
                    normalized["output_tokens"] = output

                    emit("message_delta", [
                        "type": "message_delta",
                        "delta": ["stop_reason": stopReason],
                        "usage": normalized
                    ])
                    emit("message_stop", ["type": "message_stop"])
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func mapFinish(_ value: String) -> String {
        switch value {
        case "stop": return "end_turn"
        case "length": return "max_tokens"
        case "tool_calls": return "tool_use"
        case "content_filter": return "refusal"
        default: return "end_turn"
        }
    }

    /// Converts the app's Anthropic-style request body into an OpenAI chat body.
    private static func openAIPayload(from body: Data) -> Data? {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }

        var messages: [[String: Any]] = []
        if let system = object["system"] as? String, !system.isEmpty {
            messages.append(["role": "system", "content": system])
        }

        for message in object["messages"] as? [[String: Any]] ?? [] {
            guard let role = message["role"] as? String else { continue }
            var parts: [[String: Any]] = []
            var plain = ""
            for block in message["content"] as? [[String: Any]] ?? [] {
                switch block["type"] as? String {
                case "text":
                    if let text = block["text"] as? String, !text.isEmpty {
                        parts.append(["type": "text", "text": text])
                        plain += text
                    }
                case "image":
                    if let source = block["source"] as? [String: Any],
                       let data = source["data"] as? String {
                        let mime = source["media_type"] as? String ?? "image/jpeg"
                        parts.append([
                            "type": "image_url",
                            "image_url": ["url": "data:\(mime);base64,\(data)"]
                        ])
                    }
                default:
                    break
                }
            }
            if parts.isEmpty { continue }
            if parts.allSatisfy({ ($0["type"] as? String) == "text" }) {
                messages.append(["role": role, "content": plain])
            } else {
                messages.append(["role": role, "content": parts])
            }
        }

        guard !messages.isEmpty else { return nil }

        var out: [String: Any] = [
            "model": object["model"] ?? "",
            "messages": messages,
            "stream": true,
            "stream_options": ["include_usage": true]
        ]
        if let maxTokens = object["max_tokens"] { out["max_tokens"] = maxTokens }
        if let temperature = object["temperature"] { out["temperature"] = temperature }
        if let topP = object["top_p"] { out["top_p"] = topP }
        return try? JSONSerialization.data(withJSONObject: out)
    }

    // MARK: - Speech to text

    func transcribe(wav: Data) async throws -> String {
        guard provider == .deepseek else {
            throw APIError(status: 0, message: "本地模型暂不支持语音转写，请用键盘输入。")
        }
        guard let endpoint = URL(string: root + "/v1/tools/asr") else {
            throw APIError(status: 0, message: "API 地址无效")
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        func append(_ string: String) {
            body.append(Data(string.utf8))
        }
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\n")
        append("Content-Type: audio/wav\r\n\r\n")
        body.append(wav)
        append("\r\n--\(boundary)--\r\n")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError(status: 0, message: "没有收到服务器响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.error(from: data, status: http.statusCode)
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = object["text"] as? String else {
            throw APIError(status: http.statusCode, message: "语音识别失败")
        }
        return text
    }

    // MARK: - Key check

    func validate() async throws {
        if provider == .openAICompatible {
            try await validateOpenAI()
            return
        }
        guard let endpoint = URL(string: root + "/models") else {
            throw APIError(status: 0, message: "API 地址无效")
        }
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 30
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError(status: 0, message: "没有收到服务器响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.error(from: data, status: http.statusCode)
        }
    }

    private func validateOpenAI() async throws {
        guard let endpoint = URL(string: apiRoot + "/v1/models") else {
            throw APIError(status: 0, message: "API 地址无效")
        }
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 20
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError(status: 0, message: "没有收到服务器响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.error(from: data, status: http.statusCode)
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = object["data"] as? [[String: Any]], !list.isEmpty else {
            throw APIError(status: http.statusCode, message: "服务返回了空模型列表")
        }
    }

    /// Model ids advertised by an OpenAI-compatible endpoint.
    func fetchModelIDs() async throws -> [String] {
        guard let endpoint = URL(string: apiRoot + "/v1/models") else {
            throw APIError(status: 0, message: "API 地址无效")
        }
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 20
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError(status: 0, message: "没有收到服务器响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.error(from: data, status: http.statusCode)
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = object["data"] as? [[String: Any]] else { return [] }
        return list.compactMap { $0["id"] as? String }
    }

    // MARK: - Errors

    static func error(from data: Data, status: Int) -> APIError {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = object["error"] as? [String: Any],
               let message = error["message"] as? String {
                return APIError(status: status, message: message)
            }
            if let message = object["message"] as? String {
                return APIError(status: status, message: message)
            }
            if let detail = object["detail"] as? String {
                return APIError(status: status, message: detail)
            }
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return APIError(status: status, message: raw.isEmpty ? "HTTP \(status)" : raw.prefixText(300))
    }
}
