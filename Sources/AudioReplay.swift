import AVFoundation
import Combine
import Foundation

enum RemoteWAV {
    static func encode(_ pcm: Data) throws -> Data {
        guard !pcm.isEmpty, pcm.count.isMultiple(of: 2), pcm.count <= 60 * 32_000 else {
            throw VoiceError("录音长度无效", "Invalid recording length.")
        }
        var body = Data(capacity: 44 + pcm.count)
        // Wrap the remote's 16 kHz mono Int16 PCM in a WAV header, entirely in memory.
        func littleEndian<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { body.append(contentsOf: $0) }
        }
        body.append(contentsOf: "RIFF".utf8)
        littleEndian(UInt32(36 + pcm.count))
        body.append(contentsOf: "WAVEfmt ".utf8)
        littleEndian(UInt32(16)) // PCM format chunk
        littleEndian(UInt16(1))  // linear PCM
        littleEndian(UInt16(1))  // mono
        littleEndian(UInt32(16_000))
        littleEndian(UInt32(32_000))
        littleEndian(UInt16(2))
        littleEndian(UInt16(16))
        body.append(contentsOf: "data".utf8)
        littleEndian(UInt32(pcm.count))
        body.append(pcm)
        return body
    }
}

final class AudioReplay: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private var pcm: Data?
    @Published private var player: AVAudioPlayer?
    @Published private(set) var failed = false
    var available: Bool { pcm != nil }
    var playing: Bool { player != nil }

    func replace(with data: Data) {
        clear()
        if !data.isEmpty { pcm = data }
    }

    func clear() {
        stop()
        pcm = nil
        failed = false
    }

    func stop() {
        player?.delegate = nil
        player?.stop()
        player = nil
    }

    func toggle() {
        if playing { stop(); return }
        guard let pcm else { return }
        do {
            let next = try AVAudioPlayer(data: RemoteWAV.encode(pcm))
            next.delegate = self
            failed = !next.play()
            if !failed { player = next }
        } catch {
            failed = true
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard player === self.player else { return }
        self.player = nil
        failed = !flag
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }
}
