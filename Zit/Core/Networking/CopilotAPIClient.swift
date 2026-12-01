import Foundation

nonisolated enum CopilotAPIError: Error, LocalizedError, Sendable {
    case missingAuthenticationToken
    case requestFailed(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingAuthenticationToken:
            "Sign in with a GitHub token (`models:read` or Copilot access) to chat live with GitHub AI models."
        case .requestFailed(let code, let detail):
            "GitHub AI inference returned HTTP \(code): \(detail)"
        }
    }
}

nonisolated struct CopilotAPIClient: Sendable {
    private let session: URLSession

    init(session: URLSession) {
        self.session = session
    }

    func streamCompletion(
        messages: [CopilotChatMessage],
        modelID: String,
        token: String?,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws {
        guard let token, !token.isEmpty else {
            throw CopilotAPIError.missingAuthenticationToken
        }

        let endpoint = URL(string: "https://models.github.ai/inference/chat/completions")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        let formattedMessages: [[String: String]] = messages.map { msg in
            [
                "role": msg.role.rawValue,
                "content": msg.content,
            ]
        }

        let payload: [String: Any] = [
            "model": modelID,
            "messages": formattedMessages,
            "stream": true,
            "temperature": 0.3,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { return }

        if !(200..<300).contains(http.statusCode) {
            var errorBody = ""
            for try await line in bytes.lines {
                errorBody += line
                if errorBody.count > 400 { break }
            }
            throw CopilotAPIError.requestFailed(http.statusCode, errorBody)
        }

        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let rawJSON = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if rawJSON == "[DONE]" { break }
            guard let jsonData = rawJSON.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any],
                  let content = delta["content"] as? String,
                  !content.isEmpty else {
                continue
            }
            await onDelta(content)
        }
    }
}
