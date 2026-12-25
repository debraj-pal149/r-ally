import Foundation

/// Shares one provider request across every simultaneous consumer of the same
/// cache key. The provider task is cancelled only after its final waiter leaves.
actor InFlightDataRequestPool {
    private struct Entry {
        let task: Task<Data, Error>
        var waiters: Set<UUID>
    }

    private var entries: [String: Entry] = [:]

    func value(
        for key: String,
        operation: @escaping @Sendable () async throws -> Data
    ) async throws -> (data: Data, joined: Bool) {
        let waiterID = UUID()
        let task: Task<Data, Error>

        let joined: Bool
        if var entry = entries[key] {
            joined = true
            entry.waiters.insert(waiterID)
            entries[key] = entry
            task = entry.task
        } else {
            joined = false
            task = Task { try await operation() }
            entries[key] = Entry(task: task, waiters: [waiterID])
        }

        do {
            let data = try await withTaskCancellationHandler {
                let value = try await task.value
                try Task.checkCancellation()
                return value
            } onCancel: {
                Task { await self.release(key: key, waiterID: waiterID, cancelWhenEmpty: true) }
            }
            release(key: key, waiterID: waiterID, cancelWhenEmpty: false)
            return (data, joined)
        } catch {
            release(key: key, waiterID: waiterID, cancelWhenEmpty: true)
            throw error
        }
    }

    private func release(key: String, waiterID: UUID, cancelWhenEmpty: Bool) {
        guard var entry = entries[key], entry.waiters.remove(waiterID) != nil else { return }
        if entry.waiters.isEmpty {
            if cancelWhenEmpty { entry.task.cancel() }
            entries[key] = nil
        } else {
            entries[key] = entry
        }
    }
}

enum CloudTTSProvider: String, Sendable, CaseIterable {
    case fishAudio = "Fish Audio"
    case elevenLabs = "ElevenLabs"
    case appleFallback = "Apple Neural"
}

/// One delivery contract for both paid providers. Provider-specific values are
/// calibrated equivalents; final rate and loudness are normalized by SpeechEngine.
enum CloudVoiceDeliverySettings {
    static let speakingSpeed = 1.0
    static let fishVolumeDB = 7.0
    static let normalizeLoudness = true
    static let elevenStability = 0.40
    static let elevenSimilarity = 0.90
    static let elevenExpressiveness = 0.65
    static let playbackRate: Float = 1.05
    static let playbackVolume: Float = 1.0
}

struct CoachVoiceOption: Identifiable, Equatable, Sendable, Hashable {
    var id: String
    var title: String
    var subtitle: String
    var vibe: String
    var previewText: String
    var elevenLabsVoiceId: String?

    static let defaultVoiceId = "a0ef13957a8442dca8139d6a345bdf66"

    static let catalog: [CoachVoiceOption] = Persona.all.map { p in
        CoachVoiceOption(
            id: p.voiceId,
            title: p.name,
            subtitle: p.tagline,
            vibe: p.archetype,
            previewText: FallbackLines.preview(persona: p),
            elevenLabsVoiceId: p.elevenLabsVoiceId
        )
    }

    /// Back-compat alias used by older call sites.
    static var top5: [CoachVoiceOption] { catalog }

    static func find(_ id: String) -> CoachVoiceOption {
        catalog.first { $0.id == id } ?? catalog[0]
    }
}

actor CloudTTSService {
    static let shared = CloudTTSService()

    private let session: URLSession
    private var memoryCache: [String: Data] = [:]
    private let fileManager = FileManager.default
    private let requestPool = InFlightDataRequestPool()

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 6.0
        config.timeoutIntervalForResource = 12.0
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    /// Read API keys from Bundle
    nonisolated static func fishAudioKey() -> String {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "FISH_AUDIO_API_KEY") as? String,
              !key.isEmpty, !key.hasPrefix("$") else {
            return ""
        }
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func elevenLabsKey() -> String {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "ELEVENLABS_API_KEY") as? String,
              !key.isEmpty, !key.hasPrefix("$") else {
            return ""
        }
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Preferred configured provider. Runtime synthesis uses Fish → ElevenLabs → Apple.
    nonisolated static var activeProvider: CloudTTSProvider {
        let fish = fishAudioKey()
        let eleven = elevenLabsKey()
        if !fish.isEmpty {
            return .fishAudio
        } else if !eleven.isEmpty {
            return .elevenLabs
        } else {
            return .appleFallback
        }
    }

    nonisolated static var hasCloudAPI: Bool {
        activeProvider != .appleFallback
    }

    nonisolated static func providerChain(fishKey: String, elevenKey: String) -> [CloudTTSProvider] {
        var result: [CloudTTSProvider] = []
        if !fishKey.isEmpty { result.append(.fishAudio) }
        if !elevenKey.isEmpty { result.append(.elevenLabs) }
        result.append(.appleFallback)
        return result
    }

    func synthesize(text: String, voiceId: String, prefetchID: UUID? = nil) async throws -> Data {
        try Task.checkCancellation()
        let safeText = try await OutboundPrivacyGuard.shared.prepare(
            text,
            provider: .voiceGeneration,
            requestType: .tts,
            field: "spoken_text"
        )
        let providers = Self.providerChain(fishKey: Self.fishAudioKey(), elevenKey: Self.elevenLabsKey())
        var lastError: Error = CloudTTSError.noAPIKey
        for provider in providers {
            guard provider != .appleFallback else { break }
            do { return try await synthesize(text: safeText, voiceId: voiceId, provider: provider, prefetchID: prefetchID) }
            catch is CancellationError { throw CancellationError() }
            catch { lastError = error; await RunCostLedger.shared.fallback() }
        }
        throw lastError
    }

    private func synthesize(text: String, voiceId: String, provider: CloudTTSProvider, prefetchID: UUID?) async throws -> Data {
        let cacheKey = "\(provider.rawValue):\(voiceId):\(text)"
        if let mem = memoryCache[cacheKey] { await RunCostLedger.shared.cacheHit(memory: true); return mem }
        let diskURL = cacheURL(key: cacheKey)
        if let diskData = try? Data(contentsOf: diskURL), !diskData.isEmpty {
            memoryCache[cacheKey] = diskData
            await RunCostLedger.shared.cacheHit(memory: false)
            return diskData
        }
        let result = try await requestPool.value(for: cacheKey) { [self] in
            let data = provider == .fishAudio
                ? try await fetchFishAudio(text: text, voiceId: voiceId)
                : try await fetchElevenLabs(text: text, voiceId: voiceId)
            await RunCostLedger.shared.ttsNetwork(provider: provider, text: text, prefetchID: prefetchID)
            return data
        }
        if result.joined { await RunCostLedger.shared.dedupJoin() }
        guard !result.data.isEmpty else { throw CloudTTSError.emptyResponse }
        memoryCache[cacheKey] = result.data
        try? result.data.write(to: diskURL, options: .atomic)
        return result.data
    }

    nonisolated func prefetch(text: String, voiceId: String) {
        Task {
            _ = try? await self.synthesize(text: text, voiceId: voiceId)
        }
    }

    func cachedData(text: String, voiceId: String) -> Data? {
        let provider = Self.activeProvider
        let cacheKey = "\(provider.rawValue):\(voiceId):\(text)"
        if let mem = memoryCache[cacheKey] { return mem }
        let diskURL = cacheURL(key: cacheKey)
        if let diskData = try? Data(contentsOf: diskURL), !diskData.isEmpty {
            memoryCache[cacheKey] = diskData
            return diskData
        }
        return nil
    }

    private func fetchFishAudio(text: String, voiceId: String) async throws -> Data {
        let apiKey = Self.fishAudioKey()
        guard !apiKey.isEmpty else { throw CloudTTSError.noAPIKey }

        guard let url = URL(string: "https://api.fish.audio/v1/tts") else {
            throw CloudTTSError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("s2-pro", forHTTPHeaderField: "model")

        // Louder coach over music: +7 dB with loudness normalize (Fish prosody).
        let payload: [String: Any] = [
            "text": text,
            "reference_id": voiceId,
            "format": "mp3",
            "latency": "balanced",
            "prosody": [
                "speed": CloudVoiceDeliverySettings.speakingSpeed,
                "volume": CloudVoiceDeliverySettings.fishVolumeDB,
                "normalize_loudness": CloudVoiceDeliverySettings.normalizeLoudness
            ]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else {
            throw CloudTTSError.invalidResponse
        }

        guard (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw CloudTTSError.serverError(statusCode: http.statusCode, message: msg)
        }

        return data
    }

    private func fetchElevenLabs(text: String, voiceId: String) async throws -> Data {
        let apiKey = Self.elevenLabsKey()
        guard !apiKey.isEmpty else { throw CloudTTSError.noAPIKey }

        let opt = CoachVoiceOption.find(voiceId)
        let resolvedVoiceId = opt.elevenLabsVoiceId ?? "onwK4e9ZLuTAKqWW03F9"

        guard let url = URL(string: "https://api.elevenlabs.io/v1/text-to-speech/\(resolvedVoiceId)?output_format=mp3_44100_128") else {
            throw CloudTTSError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "text": text,
            "model_id": "eleven_turbo_v2_5",
            "voice_settings": [
                "stability": CloudVoiceDeliverySettings.elevenStability,
                "similarity_boost": CloudVoiceDeliverySettings.elevenSimilarity,
                "style": CloudVoiceDeliverySettings.elevenExpressiveness,
                "speed": CloudVoiceDeliverySettings.speakingSpeed,
                "use_speaker_boost": true
            ]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else {
            throw CloudTTSError.invalidResponse
        }

        guard (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw CloudTTSError.serverError(statusCode: http.statusCode, message: msg)
        }

        return data
    }

    private func cacheURL(key: String) -> URL {
        let dir = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tts-cloud", isDirectory: true)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        var hash: UInt64 = 5381
        for byte in key.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return dir.appendingPathComponent("\(String(hash, radix: 16)).mp3")
    }
}

enum CloudTTSError: LocalizedError, Sendable {
    case noAPIKey
    case invalidURL
    case invalidResponse
    case emptyResponse
    case serverError(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .noAPIKey: return "No cloud TTS API key configured."
        case .invalidURL: return "Invalid TTS request URL."
        case .invalidResponse: return "Invalid server response."
        case .emptyResponse: return "Received empty audio from TTS provider."
        case .serverError(let code, let msg): return "TTS Server Error (\(code)): \(msg)"
        }
    }
}
