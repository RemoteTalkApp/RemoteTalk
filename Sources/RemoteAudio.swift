import Foundation

struct RemoteAudio {
    private var decoder = ADPCM.State()
    private var samples: Data?
    var byteCount: Int { samples?.count ?? 0 }
    private static let maxBytes = 60 * 32_000

    mutating func start(_ bytes: [UInt8]) -> Bool {
        guard bytes.count >= 4, bytes[0] == 4, bytes[2] == 2, samples == nil else { return false }
        decoder = ADPCM.State()
        samples = Data()
        return true
    }

    // ADPCM sync field layout follows taliove/MiVibe (MIT, see MiVibe-LICENSE).
    // https://github.com/taliove/MiVibe/blob/adc31b3e5d4c2292868a6dfbba4b4c8ac40926df/Sources/MiVibeCore/Remote/RemoteManager.swift
    mutating func sync(_ bytes: [UInt8]) {
        guard samples != nil, bytes.count >= 7, bytes[6] <= 88 else { return }
        let predictor = Int16(bitPattern: UInt16(bytes[4]) << 8 | UInt16(bytes[5]))
        decoder = ADPCM.State(predictor: Int32(predictor), index: Int32(bytes[6]))
    }

    mutating func append(_ data: Data) {
        guard let count = samples?.count else { return }
        guard count + data.count * 4 <= Self.maxBytes else {
            samples = nil
            return
        }
        let output = ADPCM.decode(data, state: decoder)
        samples?.append(output.pcm)
        decoder = output.state
    }

    mutating func stop() -> Data? {
        defer { samples = nil }
        return samples
    }
}

/// CoreBluetooth delivers control and audio separately on the main run loop.
final class RemoteCapture {
    static let defaultQuietMs = 160
    static let quietRange = 100...1200
    static func validQuietMs(_ value: Int) -> Int {
        quietRange.contains(value) ? value : defaultQuietMs
    }

    private var quietTime: TimeInterval = 0
    private var audio: RemoteAudio?
    private var timer: Timer?
    private var deadline = Date.distantPast
    private var bytesAtEnd = 0
    private var completion: ((Data?, Int) -> Void)?
    private var discardedBytes: Int?
    var onDiscardedAudio: ((Int) -> Void)?

    func start(_ bytes: [UInt8]) -> Bool {
        var next = RemoteAudio()
        guard audio == nil || timer != nil, next.start(bytes) else { return false }
        // A new valid start is a hard boundary between utterances.
        if timer != nil { finish() }
        discardedBytes = nil
        audio = next
        return true
    }

    func sync(_ bytes: [UInt8]) { audio?.sync(bytes) }
    func append(_ data: Data) {
        guard !data.isEmpty else { return }
        if let discardedBytes {
            // Count only, without decoding or retaining packets after finalization.
            let total = discardedBytes + data.count
            self.discardedBytes = total
            onDiscardedAudio?(total / 8) // 16 kHz, two ADPCM samples per byte
            return
        }
        audio?.append(data)
        if let timer {
            timer.fireDate = min(Date(timeIntervalSinceNow: quietTime), deadline)
        }
    }

    func end(quietMs: Int = RemoteCapture.defaultQuietMs, _ completion: @escaping (Data?, Int) -> Void) {
        guard let audio, timer == nil else { return }
        bytesAtEnd = audio.byteCount
        self.completion = completion
        // Freeze the setting for this clip. Later packets reset only the quiet interval.
        quietTime = Double(Self.validQuietMs(quietMs)) / 1000
        deadline = Date(timeIntervalSinceNow: Double(Self.quietRange.upperBound) / 1000)
        let timer = Timer(timeInterval: quietTime, repeats: false) { [weak self] _ in
            self?.finish()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func finish() {
        guard let completion else { return }
        let pcm = audio?.stop()
        let lateMs = pcm.map { ($0.count - bytesAtEnd) / 32 } ?? 0
        cancel()
        if pcm != nil { discardedBytes = 0 }
        completion(pcm, lateMs)
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        completion = nil
        discardedBytes = nil
        audio = nil
    }
}

enum Draft {
    static func clean(_ raw: String) -> String? {
        let line = raw.components(separatedBy: CharacterSet.controlCharacters.union(.newlines))
            .filter { !$0.isEmpty }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : line
    }
}
