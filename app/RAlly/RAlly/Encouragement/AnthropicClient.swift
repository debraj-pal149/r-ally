import Foundation

struct PepLines: Codable, Sendable {
    var pre_quit_fade: [String]
    var pace_slip: [String]?
    var keep_going: [String]?
    var stopped: [String]
    var still_stopped: [String]?
    var recovery: [String]?
    var grind_support: [String]
    var final_push: [String]?
    var final_final_push: [String]?
}

struct AnthropicUsage: Codable, Sendable, Equatable {
    var input_tokens: Int
    var output_tokens: Int
    var cache_creation_input_tokens: Int?
    var cache_read_input_tokens: Int?

    var cacheWriteTokens: Int { cache_creation_input_tokens ?? 0 }
    var cacheReadTokens: Int { cache_read_input_tokens ?? 0 }
    /// Anthropic reports uncached, cache-write, and cache-read input separately.
    var totalInputTokens: Int { input_tokens + cacheWriteTokens + cacheReadTokens }
}

struct GeneratedPepLines: Sendable { var lines: PepLines; var usage: AnthropicUsage }

enum AnthropicConfiguration {
    static let modelID = "claude-haiku-5-5"
    /// The live response contains 18 complete coaching lines plus JSON structure.
    static let liveCoachMaxTokens = 1_000
    static let postRunReportMaxTokens = 500
    static let thinkingType = "disabled"
    /// Haiku 5.5 rejects temperature. Effort is the supported control; low keeps live lines fast.
    static let effort = "low"
    static let cacheWriteMultiplier = 1.25
    static let cacheReadMultiplier = 0.10
    /// Live batches recently finished in about 5 to 6 seconds. Keep the client above that.
    static let liveCoachTimeoutSec: TimeInterval = 12
}

enum AnthropicFailureClass: String, Sendable, Equatable {
    case timeout
    case httpError = "http_error"
    case maxTokens = "max_tokens"
    case parseFailure = "parse_failure"
}

enum AnthropicAPIError: Error, Equatable {
    case invalidResponse
    case http(status: Int, message: String)
    case missingText
    case truncated
}

struct AnthropicCallError: Error, Equatable {
    var failureClass: AnthropicFailureClass
    var usage: AnthropicUsage?
    /// True when Claude billed a reply that contained no coaching text.
    var thinkingOnly: Bool = false
}

struct AnthropicMessagesResponse: Decodable {
    var content: [Block]
    var usage: AnthropicUsage
    var stop_reason: String?

    struct Block: Decodable {
        var type: String?
        var text: String?
    }

    var text: String? {
        content.first(where: { $0.type == "text" && $0.text != nil })?.text
            ?? content.first(where: { $0.text != nil })?.text
    }
}

struct AnthropicClient: Sendable {
    var apiKey: String
    var session: URLSession = .shared

    static func keyFromBundle() -> String {
        (Bundle.main.object(forInfoDictionaryKey: "ANTHROPIC_API_KEY") as? String) ?? ""
    }

    var isConfigured: Bool { !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func generate(system: String, user: String) async throws -> GeneratedPepLines {
        let safeUser = try await OutboundPrivacyGuard.shared.prepare(
            user,
            provider: .aiText,
            requestType: .liveCoaching,
            field: "live_prompt"
        )
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = AnthropicConfiguration.liveCoachTimeoutSec
        req.addValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.addValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.addValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: Self.liveRequestBody(system: system, user: safeUser))

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw AnthropicCallError(failureClass: Self.classify(error), usage: nil)
        }

        do {
            let decoded = try Self.decodeResponse(data: data, response: response)
            let thinkingOnly = Self.isThinkingOnlyEmptyReply(decoded)
            guard decoded.stop_reason != "max_tokens" else {
                throw AnthropicCallError(failureClass: .maxTokens, usage: decoded.usage, thinkingOnly: thinkingOnly)
            }
            guard let text = decoded.text, !text.isEmpty else {
                throw AnthropicCallError(failureClass: .parseFailure, usage: decoded.usage, thinkingOnly: true)
            }
            do {
                return GeneratedPepLines(lines: try Self.parseLines(text), usage: decoded.usage)
            } catch {
                throw AnthropicCallError(failureClass: .parseFailure, usage: decoded.usage)
            }
        } catch let error as AnthropicCallError {
            throw error
        } catch let error as AnthropicAPIError {
            if case .http = error {
                throw AnthropicCallError(failureClass: .httpError, usage: nil)
            }
            throw AnthropicCallError(failureClass: Self.classify(error), usage: Self.usage(from: data))
        } catch {
            throw AnthropicCallError(failureClass: .parseFailure, usage: Self.usage(from: data))
        }
    }

    static func liveRequestBody(system: String, user: String) -> [String: Any] {
        [
            "model": AnthropicConfiguration.modelID,
            "max_tokens": AnthropicConfiguration.liveCoachMaxTokens,
            "thinking": ["type": AnthropicConfiguration.thinkingType],
            "output_config": ["effort": AnthropicConfiguration.effort],
            "system": [[
                "type": "text",
                "text": system,
                "cache_control": ["type": "ephemeral"],
            ]],
            "messages": [["role": "user", "content": user]],
        ]
    }

    static func decodeResponse(data: Data, response: URLResponse) throws -> AnthropicMessagesResponse {
        guard let http = response as? HTTPURLResponse else { throw AnthropicAPIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { $0["error"] as? [String: Any] }?["message"] as? String ?? "Anthropic request failed"
            throw AnthropicAPIError.http(status: http.statusCode, message: message)
        }
        return try JSONDecoder().decode(AnthropicMessagesResponse.self, from: data)
    }

    static func usage(from data: Data) -> AnthropicUsage? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let usage = object["usage"] as? [String: Any],
              let input = usage["input_tokens"] as? Int,
              let output = usage["output_tokens"] as? Int else { return nil }
        return AnthropicUsage(
            input_tokens: input,
            output_tokens: output,
            cache_creation_input_tokens: usage["cache_creation_input_tokens"] as? Int,
            cache_read_input_tokens: usage["cache_read_input_tokens"] as? Int
        )
    }

    static func isThinkingOnlyEmptyReply(_ decoded: AnthropicMessagesResponse) -> Bool {
        let text = decoded.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty
    }

    static func classify(_ error: Error) -> AnthropicFailureClass {
        if let call = error as? AnthropicCallError { return call.failureClass }
        if let url = error as? URLError, url.code == .timedOut { return .timeout }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorTimedOut { return .timeout }
        if let api = error as? AnthropicAPIError {
            switch api {
            case .http, .invalidResponse: return .httpError
            case .truncated: return .maxTokens
            case .missingText: return .parseFailure
            }
        }
        if error is DecodingError { return .parseFailure }
        return .httpError
    }

    static func parseLines(_ text: String) throws -> PepLines {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let json: String = {
            if let start = trimmed.firstIndex(of: "{"), let end = trimmed.lastIndex(of: "}") {
                return String(trimmed[start...end])
            }
            return trimmed
        }()
        guard let data = json.data(using: .utf8) else { throw URLError(.cannotDecodeContentData) }
        return Self.scrub(try JSONDecoder().decode(PepLines.self, from: data))
    }

    private static func scrub(_ pep: PepLines) -> PepLines {
        var p = pep
        p.pre_quit_fade = DashNormalizer.normalizeLines(p.pre_quit_fade)
        p.pace_slip = p.pace_slip.map(DashNormalizer.normalizeLines)
        p.keep_going = p.keep_going.map(DashNormalizer.normalizeLines)
        p.stopped = DashNormalizer.normalizeLines(p.stopped)
        p.still_stopped = p.still_stopped.map(DashNormalizer.normalizeLines)
        p.recovery = p.recovery.map(DashNormalizer.normalizeLines)
        p.grind_support = DashNormalizer.normalizeLines(p.grind_support)
        p.final_push = p.final_push.map(DashNormalizer.normalizeLines)
        p.final_final_push = p.final_final_push.map(DashNormalizer.normalizeLines)
        return p
    }
}
