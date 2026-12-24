import Foundation

enum PrivacyProviderCategory: String, Codable, Sendable { case aiText = "ai_text", voiceGeneration = "voice_generation" }
enum PrivacyRequestType: String, Codable, Sendable { case liveCoaching = "live_coaching", postRunReport = "post_run_report", tts = "tts" }

struct PrivacyGuardViolation: Error, Equatable, Sendable {
    var type: String
    var field: String
}

struct PrivacyDiagnosticRecord: Codable, Identifiable, Sendable {
    var id: UUID
    var timestamp: Date
    var providerCategory: String
    var requestType: String
    var violationType: String
    var payloadField: String
    var sanitizationStage: String
    var payloadSent: Bool
    var guardVersion: Int
    var promptSchemaVersion: Int
    var appVersion: String
    var buildNumber: String
    var lengthBucket: String
}

actor OutboundPrivacyGuard {
    static let shared = OutboundPrivacyGuard()
    static let guardVersion = 1
    static let promptSchemaVersion = 1
    static let customIntentLimit = 160

    private static let detectors: [(String, String)] = [
        ("coordinate_pattern", #"[-+]?\d{1,3}\.\d{4,}\s*[, ]\s*[-+]?\d{1,3}\.\d{4,}"#),
        ("email_pattern", #"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#),
        ("url_pattern", #"(?:https?://|www\.)\S+"#),
        ("phone_pattern", #"(?:^|\s)\+?\d[\d\s().-]{7,}\d(?:$|\s)"#),
        ("secret_pattern", #"(?:sk|key|token)[-_]?[A-Z0-9]{16,}"#),
        ("long_identifier_pattern", #"\b\d{9,}\b"#),
        ("raw_heart_rate_pattern", #"\b(?:heart\s*rate|pulse|bpm)\b"#),
        ("weight_pattern", #"\b(?:weight|weighs?)\s*[:=]?\s*\d{1,3}(?:\.\d+)?\s*(?:kilograms?|kgs?|pounds?|lbs?)?\b|\b\d{1,3}(?:\.\d+)?\s*(?:kilograms?|kgs?|pounds?|lbs?)\b"#),
        ("age_pattern", #"\b(?:age|i\s+am|i'm)\s*[:=]?\s*\d{1,3}\b"#),
        ("account_identifier_pattern", #"\b(?:firebase\s*uid|account\s*id|user\s*id|email)\b"#),
    ]

    static func sanitizeCustomIntent(_ raw: String) -> String {
        sanitize(raw, limit: customIntentLimit, normalizeWhitespace: true)
    }

    static func sanitizeOutbound(_ raw: String) -> String {
        sanitize(raw, limit: nil, normalizeWhitespace: false)
    }

    private static func sanitize(_ raw: String, limit: Int?, normalizeWhitespace: Bool) -> String {
        var value = raw.precomposedStringWithCanonicalMapping
        if normalizeWhitespace {
            value = value.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        for (_, pattern) in detectors {
            value = value.replacingOccurrences(
                of: pattern, with: "[private detail removed]",
                options: [.regularExpression, .caseInsensitive]
            )
        }
        if let limit, value.count > limit { value = String(value.prefix(limit)) }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Redacts locally, verifies the result, then allows the cloud request to continue.
    /// The original text and matched value are never recorded or transmitted.
    func prepare(
        _ text: String,
        provider: PrivacyProviderCategory,
        requestType: PrivacyRequestType,
        field: String
    ) async throws -> String {
        guard let initialMatch = Self.firstViolation(in: text) else { return text }
        var sanitized = Self.sanitizeOutbound(text)
        if provider == .voiceGeneration {
            sanitized = sanitized.replacingOccurrences(of: "[private detail removed]", with: "that detail")
        }
        if let residualMatch = Self.firstViolation(in: sanitized) {
            let violation = PrivacyGuardViolation(type: residualMatch, field: field)
            await record(
                violation, textLength: text.count, provider: provider,
                requestType: requestType, stage: "outbound_guard", payloadSent: false
            )
            throw violation
        }
        let redaction = PrivacyGuardViolation(type: initialMatch, field: field)
        await record(
            redaction, textLength: text.count, provider: provider,
            requestType: requestType, stage: "local_redaction", payloadSent: true
        )
        return sanitized
    }

    func validate(
        _ text: String,
        provider: PrivacyProviderCategory,
        requestType: PrivacyRequestType,
        field: String
    ) async throws {
        guard let match = Self.firstViolation(in: text) else { return }
        let violation = PrivacyGuardViolation(type: match, field: field)
        await record(
            violation, textLength: text.count, provider: provider,
            requestType: requestType, stage: "outbound_guard", payloadSent: false
        )
        throw violation
    }

    static func firstViolation(in text: String) -> String? {
        for (type, pattern) in detectors where text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            return type
        }
        return nil
    }

    private func record(
        _ violation: PrivacyGuardViolation,
        textLength: Int,
        provider: PrivacyProviderCategory,
        requestType: PrivacyRequestType,
        stage: String,
        payloadSent: Bool
    ) async {
        let record = PrivacyDiagnosticRecord(
            id: UUID(), timestamp: Date(), providerCategory: provider.rawValue,
            requestType: requestType.rawValue, violationType: violation.type,
            payloadField: violation.field, sanitizationStage: stage,
            payloadSent: payloadSent, guardVersion: Self.guardVersion,
            promptSchemaVersion: Self.promptSchemaVersion,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            buildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0",
            lengthBucket: Self.lengthBucket(textLength)
        )
        var records = loadRecords().filter { Date().timeIntervalSince($0.timestamp) < 30 * 86_400 }
        records.append(record)
        if records.count > 100 { records.removeFirst(records.count - 100) }
        saveRecords(records)
        await MainActor.run {
            if record.payloadSent {
                RallyAnalytics.privacyPayloadSanitized(record)
            } else {
                RallyAnalytics.privacyPayloadBlocked(record)
            }
        }
    }

    private static func lengthBucket(_ count: Int) -> String {
        switch count { case 0...40: "0-40"; case 41...80: "41-80"; case 81...160: "81-160"; default: "161+" }
    }

    private var storageURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("RAlly", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("privacy-diagnostics.json")
    }

    private func loadRecords() -> [PrivacyDiagnosticRecord] {
        guard let data = try? Data(contentsOf: storageURL) else { return [] }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([PrivacyDiagnosticRecord].self, from: data)) ?? []
    }

    private func saveRecords(_ records: [PrivacyDiagnosticRecord]) {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(records) { try? data.write(to: storageURL, options: .atomic) }
    }

}
