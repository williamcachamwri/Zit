import Foundation

nonisolated enum CopilotAPIError: Error, LocalizedError, Sendable {
    case missingAuthenticationToken
    case copilotEntitlementRequired(String)
    case requestFailed(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingAuthenticationToken:
            "Sign in to your GitHub account to chat live with GitHub Copilot."
        case .copilotEntitlementRequired(let detail):
            detail.isEmpty
                ? "GitHub Copilot Free is not yet enabled on this account. Visit github.com/copilot to activate Copilot Free."
                : detail
        case .requestFailed(let code, let detail):
            "Copilot API error (HTTP \(code)): \(detail)"
        }
    }
}

nonisolated struct CopilotStreamResult: Sendable {
    let remoteThreadID: String?
}

/// Official `GitHub.app` `Copilot.framework` (`CAPIClient` + `ChatMessageStreamer`) live networking client:
/// 1. Primary: `https://api.githubcopilot.com/github/chat/threads` + `/messages` (`Copilot-Integration-Id: copilot-mobile-ios`)
/// 2. Secondary: `https://api.githubcopilot.com/chat/completions` (and `copilot_internal/v2/token` session exchange)
/// 3. Tertiary: `https://models.github.ai/inference/chat/completions` (for Personal Access Tokens with `models:read`)
nonisolated struct CopilotAPIClient: Sendable {
    private let session: URLSession

    init(session: URLSession) {
        self.session = session
    }

    static func normalizeModelsInferenceID(_ modelID: String) -> String {
        switch modelID {
        case "", "auto": "openai/gpt-4o-mini"
        case "gpt-4.1": "openai/gpt-4.1"
        case "gpt-4o": "openai/gpt-4o"
        case "o4-mini": "openai/o4-mini"
        default: modelID.contains("/") ? modelID : "openai/gpt-4o-mini"
        }
    }

    static func normalizeCAPIModelID(_ modelID: String) -> String? {
        switch modelID {
        case "", "auto":
            return nil
        default:
            if let slashIdx = modelID.firstIndex(of: "/") {
                return String(modelID[modelID.index(after: slashIdx)...]).lowercased()
            }
            return modelID
        }
    }

    /// Parses SSE JSON chunks across both GitHub Copilot Threads SSE (`type: "content"`, `choices[0].delta.content`)
    /// and final message envelopes (`message.content`).
    static func extractStreamDelta(from obj: [String: Any]) -> (delta: String?, fullFallback: String?) {
        if let choices = obj["choices"] as? [[String: Any]],
           let first = choices.first {
            if let deltaDict = first["delta"] as? [String: Any],
               let content = deltaDict["content"] as? String,
               !content.isEmpty {
                return (content, nil)
            }
            if let msgDict = first["message"] as? [String: Any],
               let content = msgDict["content"] as? String,
               !content.isEmpty {
                return (nil, content)
            }
        }

        let eventType = (obj["type"] as? String)?.lowercased()
        if eventType == "content" || eventType == "delta" || eventType == "assistant.message_delta" {
            if let body = obj["body"] as? String, !body.isEmpty {
                return (body, nil)
            }
            if let delta = obj["delta"] as? String, !delta.isEmpty {
                return (delta, nil)
            }
            if let content = obj["content"] as? String, !content.isEmpty {
                return (content, nil)
            }
        }

        if let deltaStr = obj["delta"] as? String, !deltaStr.isEmpty {
            return (deltaStr, nil)
        }
        if let msg = obj["message"] as? [String: Any],
           let content = msg["content"] as? String,
           !content.isEmpty {
            return (nil, content)
        }
        if eventType == "assistant.message" || eventType == "complete" || eventType == nil,
           let content = obj["content"] as? String,
           !content.isEmpty {
            return (nil, content)
        }
        return (nil, nil)
    }

    @discardableResult
    func streamCompletion(
        messages: [CopilotChatMessage],
        modelID: String,
        token: String?,
        existingRemoteThreadID: String? = nil,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> CopilotStreamResult {
        guard let cleanToken = token?.trimmingCharacters(in: .whitespacesAndNewlines), !cleanToken.isEmpty else {
            throw CopilotAPIError.missingAuthenticationToken
        }

        var lastError: Error?

        // 1. Official GitHub Mobile Copilot Threads API (`https://api.githubcopilot.com/github/chat/threads`)
        do {
            let threadID = try await streamViaMobileThreadsAPI(
                messages: messages,
                modelID: modelID,
                token: cleanToken,
                existingRemoteThreadID: existingRemoteThreadID,
                onDelta: onDelta
            )
            return CopilotStreamResult(remoteThreadID: threadID)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            #if DEBUG
            print("[CopilotAPIClient] Tier 1 (mobile threads) fallback: \(error.localizedDescription)")
            #endif
            lastError = error
        }

        // 2. Direct Copilot Chat Completions (`https://api.githubcopilot.com/chat/completions` + v2 token exchange)
        do {
            try await streamViaCopilotChatCompletions(
                messages: messages,
                modelID: modelID,
                token: cleanToken,
                onDelta: onDelta
            )
            return CopilotStreamResult(remoteThreadID: existingRemoteThreadID)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            #if DEBUG
            print("[CopilotAPIClient] Tier 2 (copilot completions) fallback: \(error.localizedDescription)")
            #endif
            if lastError == nil { lastError = error }
        }

        // 3. GitHub Models Inference API (`https://models.github.ai/inference/chat/completions`)
        do {
            try await streamViaGitHubModelsInference(
                messages: messages,
                modelID: modelID,
                token: cleanToken,
                onDelta: onDelta
            )
            return CopilotStreamResult(remoteThreadID: existingRemoteThreadID)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            #if DEBUG
            print("[CopilotAPIClient] Tier 3 (models.github.ai) error: \(error.localizedDescription)")
            #endif
            throw lastError ?? error
        }
    }

    // MARK: - Tier 1: Official `Copilot.framework` Mobile Threads API

    private func streamViaMobileThreadsAPI(
        messages: [CopilotChatMessage],
        modelID: String,
        token: String,
        existingRemoteThreadID: String?,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> String {
        guard let latestUserPrompt = messages.last(where: { $0.role == .user })?.content, !latestUserPrompt.isEmpty else {
            throw CopilotAPIError.requestFailed(400, "Empty user message")
        }

        let threadID: String
        if let existingRemoteThreadID, !existingRemoteThreadID.isEmpty {
            threadID = existingRemoteThreadID
        } else {
            threadID = try await createMobileChatThread(token: token)
        }

        let preferredModel = Self.normalizeCAPIModelID(modelID)
        do {
            try await postMobileThreadMessage(
                threadID: threadID,
                content: latestUserPrompt,
                capiModel: preferredModel,
                token: token,
                onDelta: onDelta
            )
        } catch let CopilotAPIError.requestFailed(code, _) where preferredModel != nil && (code == 400 || code == 404 || code == 422) {
            // Retry with Auto server-selected model if custom model ID is unsupported on the user's tier
            try await postMobileThreadMessage(
                threadID: threadID,
                content: latestUserPrompt,
                capiModel: nil,
                token: token,
                onDelta: onDelta
            )
        }
        return threadID
    }

    private func createMobileChatThread(token: String) async throws -> String {
        var req = URLRequest(url: URL(string: "https://api.githubcopilot.com/github/chat/threads")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("copilot-mobile-ios", forHTTPHeaderField: "Copilot-Integration-Id")
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = Data("{}".utf8)

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw Self.parseHTTPError(code: code, data: data)
        }

        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CopilotAPIError.requestFailed(code, "Invalid thread creation JSON")
        }
        if let id = obj["thread_id"] as? String, !id.isEmpty {
            return id
        }
        if let threadObj = obj["thread"] as? [String: Any],
           let id = (threadObj["id"] as? String) ?? (threadObj["thread_id"] as? String),
           !id.isEmpty {
            return id
        }
        throw CopilotAPIError.requestFailed(code, "Missing thread_id in Copilot response")
    }

    private func postMobileThreadMessage(
        threadID: String,
        content: String,
        capiModel: String?,
        token: String,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws {
        let encodedThread = threadID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? threadID
        var req = URLRequest(url: URL(string: "https://api.githubcopilot.com/github/chat/threads/\(encodedThread)/messages")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("copilot-mobile-ios", forHTTPHeaderField: "Copilot-Integration-Id")
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")

        var payload: [String: Any] = [
            "content": content,
            "intent": "conversation",
            "references": [],
            "streaming": true,
        ]
        if let capiModel, !capiModel.isEmpty {
            payload["model"] = capiModel
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else { return }

        if !(200..<300).contains(http.statusCode) {
            let errText = try await Self.collectErrorText(from: bytes)
            throw Self.parseHTTPError(code: http.statusCode, rawString: errText)
        }

        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if contentType.contains("application/json") && !contentType.contains("event-stream") {
            var rawBody = Data()
            for try await b in bytes {
                rawBody.append(b)
            }
            if let obj = try? JSONSerialization.jsonObject(with: rawBody) as? [String: Any] {
                if let msg = obj["message"] as? [String: Any], let text = msg["content"] as? String, !text.isEmpty {
                    await onDelta(text)
                    return
                }
                if let msgs = obj["messages"] as? [[String: Any]],
                   let lastAssistant = msgs.last(where: { ($0["role"] as? String) == "assistant" }),
                   let text = lastAssistant["content"] as? String, !text.isEmpty {
                    await onDelta(text)
                    return
                }
                let extracted = Self.extractStreamDelta(from: obj)
                if let text = extracted.delta ?? extracted.fullFallback, !text.isEmpty {
                    await onDelta(text)
                    return
                }
            }
        }

        var emittedAnyDelta = false
        var fallbackCompleteMessage: String?

        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedLine.isEmpty else { continue }

            let rawJSON: String
            if trimmedLine.hasPrefix("data:") {
                rawJSON = trimmedLine.dropFirst(5).trimmingCharacters(in: .whitespaces)
            } else if trimmedLine.hasPrefix("{") {
                rawJSON = trimmedLine
            } else {
                continue
            }
            if rawJSON == "[DONE]" { break }
            guard let jsonData = rawJSON.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                continue
            }
            let extracted = Self.extractStreamDelta(from: obj)
            if let delta = extracted.delta, !delta.isEmpty {
                emittedAnyDelta = true
                await onDelta(delta)
            } else if let full = extracted.fullFallback, !full.isEmpty {
                fallbackCompleteMessage = full
            }
        }

        if !emittedAnyDelta, let fallbackCompleteMessage, !fallbackCompleteMessage.isEmpty {
            await onDelta(fallbackCompleteMessage)
            emittedAnyDelta = true
        }

        if !emittedAnyDelta {
            // Fetch persisted assistant reply from GET /github/chat/threads/{id}/messages if stream sent metadata-only events
            if let fetched = try? await fetchLatestThreadAssistantReply(threadID: threadID, token: token), !fetched.isEmpty {
                await onDelta(fetched)
                emittedAnyDelta = true
            }
        }
        guard emittedAnyDelta else {
            throw CopilotAPIError.requestFailed(http.statusCode, "Empty thread stream response")
        }
    }

    private func fetchLatestThreadAssistantReply(threadID: String, token: String) async throws -> String? {
        let encodedThread = threadID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? threadID
        var req = URLRequest(url: URL(string: "https://api.githubcopilot.com/github/chat/threads/\(encodedThread)/messages")!)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("copilot-mobile-ios", forHTTPHeaderField: "Copilot-Integration-Id")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let msgs = obj["messages"] as? [[String: Any]] else {
            return nil
        }
        return msgs.last(where: { ($0["role"] as? String) == "assistant" })?["content"] as? String
    }

    // MARK: - Tier 2: Copilot Chat Completions (`api.githubcopilot.com/chat/completions` + v2 token exchange)

    private func streamViaCopilotChatCompletions(
        messages: [CopilotChatMessage],
        modelID: String,
        token: String,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws {
        var bearer = token
        var baseEndpoint = "https://api.githubcopilot.com/chat/completions"
        var integrationHeader = "copilot-mobile-ios"

        // Attempt v2 Copilot session token exchange if available
        var tokenReq = URLRequest(url: URL(string: "https://api.github.com/copilot_internal/v2/token")!)
        tokenReq.httpMethod = "GET"
        tokenReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        tokenReq.setValue("application/json", forHTTPHeaderField: "Accept")
        tokenReq.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        tokenReq.setValue("vscode/1.99.0", forHTTPHeaderField: "Editor-Version")
        tokenReq.setValue("copilot-chat/0.26.0", forHTTPHeaderField: "Editor-Plugin-Version")
        tokenReq.setValue("GitHubCopilotChat/0.26.0", forHTTPHeaderField: "User-Agent")
        if let (tData, tResp) = try? await session.data(for: tokenReq),
           let tHTTP = tResp as? HTTPURLResponse,
           (200..<300).contains(tHTTP.statusCode),
           let tObj = try? JSONSerialization.jsonObject(with: tData) as? [String: Any],
           let exchanged = tObj["token"] as? String, !exchanged.isEmpty {
            bearer = exchanged
            integrationHeader = "vscode-chat"
            if let endpoints = tObj["endpoints"] as? [String: Any],
               let apiBase = endpoints["api"] as? String, !apiBase.isEmpty {
                baseEndpoint = apiBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/chat/completions"
            } else {
                baseEndpoint = "https://api.individual.githubcopilot.com/chat/completions"
            }
        }

        let targetModel = Self.normalizeCAPIModelID(modelID) ?? "gpt-4o"
        try await streamOpenAICompatibleEndpoint(
            url: URL(string: baseEndpoint)!,
            bearerToken: bearer,
            integrationID: integrationHeader,
            model: targetModel,
            messages: messages,
            onDelta: onDelta
        )
    }

    // MARK: - Tier 3: GitHub Models Inference (`models.github.ai`)

    private func streamViaGitHubModelsInference(
        messages: [CopilotChatMessage],
        modelID: String,
        token: String,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws {
        let primaryModel = Self.normalizeModelsInferenceID(modelID)
        let shortModel = primaryModel.components(separatedBy: "/").last ?? "gpt-4o-mini"
        do {
            try await streamOpenAICompatibleEndpoint(
                url: URL(string: "https://models.inference.ai.azure.com/chat/completions")!,
                bearerToken: token,
                integrationID: nil,
                model: shortModel,
                messages: messages,
                onDelta: onDelta
            )
            return
        } catch {
            // Fall through to models.github.ai
        }

        do {
            try await streamOpenAICompatibleEndpoint(
                url: URL(string: "https://models.github.ai/inference/chat/completions")!,
                bearerToken: token,
                integrationID: nil,
                model: primaryModel,
                messages: messages,
                onDelta: onDelta
            )
        } catch {
            try await streamOpenAICompatibleEndpoint(
                url: URL(string: "https://models.github.ai/inference/chat/completions")!,
                bearerToken: token,
                integrationID: nil,
                model: "openai/gpt-4o-mini",
                messages: messages,
                onDelta: onDelta
            )
        }
    }

    private func streamOpenAICompatibleEndpoint(
        url: URL,
        bearerToken: String,
        integrationID: String?,
        model: String,
        messages: [CopilotChatMessage],
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")
        if url.host == "models.github.ai" {
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        }
        if let integrationID {
            request.setValue(integrationID, forHTTPHeaderField: "Copilot-Integration-Id")
            request.setValue("vscode/1.99.0", forHTTPHeaderField: "Editor-Version")
            request.setValue("copilot-chat/0.26.0", forHTTPHeaderField: "Editor-Plugin-Version")
            request.setValue("conversation-panel", forHTTPHeaderField: "Openai-Intent")
        }

        let formattedMessages: [[String: String]] = messages.map { msg in
            [
                "role": msg.role.rawValue,
                "content": msg.content,
            ]
        }

        let payload: [String: Any] = [
            "model": model,
            "messages": formattedMessages,
            "stream": true,
            "temperature": 0.3,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { return }

        if !(200..<300).contains(http.statusCode) {
            let errText = try await Self.collectErrorText(from: bytes)
            throw Self.parseHTTPError(code: http.statusCode, rawString: errText)
        }

        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if contentType.contains("application/json") && !contentType.contains("event-stream") {
            var rawBody = Data()
            for try await b in bytes {
                rawBody.append(b)
            }
            if let obj = try? JSONSerialization.jsonObject(with: rawBody) as? [String: Any] {
                let extracted = Self.extractStreamDelta(from: obj)
                if let text = extracted.delta ?? extracted.fullFallback, !text.isEmpty {
                    await onDelta(text)
                    return
                }
            }
            let preview = String(data: rawBody.prefix(240), encoding: .utf8) ?? "Empty JSON completion"
            throw CopilotAPIError.requestFailed(http.statusCode, preview)
        }

        var emitted = false
        var fallbackComplete: String?
        var nonSSEBuffer = ""

        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let rawJSON: String
            if trimmed.hasPrefix("data:") {
                rawJSON = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("{") {
                rawJSON = trimmed
            } else {
                if nonSSEBuffer.count < 16_384 {
                    nonSSEBuffer += line + "\n"
                }
                continue
            }
            if rawJSON == "[DONE]" { break }
            guard let jsonData = rawJSON.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                if nonSSEBuffer.count < 16_384 {
                    nonSSEBuffer += line + "\n"
                }
                continue
            }
            let extracted = Self.extractStreamDelta(from: obj)
            if let content = extracted.delta, !content.isEmpty {
                emitted = true
                await onDelta(content)
            } else if let full = extracted.fullFallback, !full.isEmpty {
                fallbackComplete = full
            }
        }

        if !emitted, let fallbackComplete, !fallbackComplete.isEmpty {
            emitted = true
            await onDelta(fallbackComplete)
        }

        if !emitted, !nonSSEBuffer.isEmpty,
           let data = nonSSEBuffer.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let extracted = Self.extractStreamDelta(from: obj)
            if let text = extracted.delta ?? extracted.fullFallback, !text.isEmpty {
                emitted = true
                await onDelta(text)
            }
        }

        guard emitted else {
            let diag = nonSSEBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            throw CopilotAPIError.requestFailed(http.statusCode, diag.isEmpty ? "Empty stream response from \(url.host ?? "endpoint")" : String(diag.prefix(240)))
        }
    }

    private static func collectErrorText(from bytes: URLSession.AsyncBytes) async throws -> String {
        var text = ""
        for try await line in bytes.lines {
            text += line
            if text.count > 450 { break }
        }
        return text
    }

    private static func parseHTTPError(code: Int, data: Data) -> CopilotAPIError {
        parseHTTPError(code: code, rawString: String(data: data, encoding: .utf8) ?? "")
    }

    private static func parseHTTPError(code: Int, rawString: String) -> CopilotAPIError {
        if let data = rawString.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errObj = obj["error"] as? [String: Any],
               let msg = (errObj["message"] as? String) ?? (errObj["details"] as? String),
               !msg.isEmpty {
                if code == 403 || msg.lowercased().contains("copilot") {
                    return .copilotEntitlementRequired(msg)
                }
                return .requestFailed(code, msg)
            }
            if let msg = obj["message"] as? String, !msg.isEmpty {
                if code == 403 && msg.lowercased().contains("copilot") {
                    return .copilotEntitlementRequired(msg)
                }
                return .requestFailed(code, msg)
            }
        }
        let cleaned = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        return .requestFailed(code, cleaned.isEmpty ? HTTPURLResponse.localizedString(forStatusCode: code) : String(cleaned.prefix(240)))
    }
}
