import AVFoundation
import CoreGraphics
import CoreBluetooth
import Foundation
import IOKit.hidsystem

func check(_ condition: @autoclosure () throws -> Bool, _ label: String) rethrows {
    guard try condition() else { fatalError("Failed: \(label)") }
    print("PASS", label)
}

check(InterfaceLanguage.resolve(nil) == .english &&
      InterfaceLanguage.resolve("invalid") == .english,
      "default the interface to English without a valid saved language")
check(InterfaceLanguage.resolve("en") == .english &&
      InterfaceLanguage.resolve("zh-Hans") == .chinese,
      "restore the user's explicit interface language")
let statusText = InterfaceMessage("已保存", "Saved")
check(statusText.inLanguage(.english) == "Saved" && statusText.inLanguage(.chinese) == "已保存",
      "existing messages change language without clearing session state")
check(RemoteButton.menu.label(in: .english) == "Menu" && RemoteButton.menu.label(in: .chinese) == "菜单 (三横线)",
      "localize remote controls without changing the key binding")
let chineseLocale = Locale(identifier: "zh-CN")
check(InterfaceLanguage.english.speechName(chineseLocale).contains("Chinese") &&
      InterfaceLanguage.chinese.speechName(chineseLocale).contains("中文"),
      "translate the display name without changing the speech locale")

// Discovery receives only peripherals returned by CoreBluetooth's ATVV service filter.
final class TestRemote: ATVVDevice {
    let identifier: UUID
    init(_ identifier: UUID = UUID()) { self.identifier = identifier }
}
let first = TestRemote(), second = TestRemote()
var discovery = ATVVDiscovery<TestRemote>()
check(discovery.observe([first], connected: false) == nil, "nearby remotes need a selection")
check(discovery.observe([first], connected: true) === first, "one connected ATVV remote needs no brand name")
check(discovery.candidates.count == 1, "deduplicate scan and connected results")
discovery.confirmed(first)
check(discovery.observe([second], connected: true) == nil, "do not switch audio sources after disconnect")
check(discovery.observe([first], connected: false) === first, "reconnect the selected remote")
let rediscovered = TestRemote(first.identifier)
discovery.restartSearch()
check(discovery.candidates.isEmpty, "Bluetooth restart drops stale peripheral objects")
check(discovery.observe([rediscovered], connected: true) === rediscovered,
      "reconnect after wake when CoreBluetooth returns a new object for the selected device")
var relaunched = ATVVDiscovery<TestRemote>(saved: discovery.saved)
check(relaunched.observe([second], connected: true) == nil,
      "after restart, wait for the last working remote even if another connects first")
check(relaunched.observe([rediscovered], connected: false) === rediscovered,
      "a known remote can reconnect on a scan after restart")
check(relaunched.observe([second, first], connected: true) === first,
      "prefer the saved remote among multiple connected devices")
check(relaunched.candidates.count == 2 && relaunched.candidates.last === first,
      "keep one up-to-date candidate per remote")
relaunched.requireSelection()
relaunched.restartSearch()
check(relaunched.observe([first], connected: true) == nil, "switching suppresses automatic reconnection")
check(relaunched.saved == first.identifier.uuidString, "a failed switch keeps the last working remote")
relaunched.confirmed(second)
var afterSwitch = ATVVDiscovery<TestRemote>(saved: relaunched.saved)
check(afterSwitch.observe([first, second], connected: true) === second, "remember a successful switch")
var unknownPreference = ATVVDiscovery<TestRemote>(saved: "invalid")
check(unknownPreference.observe([first], connected: false) == nil &&
      unknownPreference.observe([first], connected: true) === first, "invalid preference uses first-launch rules")
discovery.rejected()
check(discovery.observe([first], connected: true) == nil, "do not loop on an incompatible remote")
check(discovery.observe([second], connected: true) == nil && discovery.candidates.count == 2,
      "another remote remains selectable after a failure")
discovery.restartSearch()
check(discovery.observe([rediscovered], connected: true) === rediscovered,
      "a fresh search after a failed connection retries the last working remote")
var multiple = ATVVDiscovery<TestRemote>()
check(multiple.observe([first, second], connected: true) == nil, "do not pick an arbitrary paired remote")

for name in ["小米蓝牙语音遥控器", "Xiaomi Bluetooth Remote 2", "MI RC"] {
    check(RemoteProfile(name: name) == .xiaomi, "RC001 keeps its keyboard profile")
}
for name: String? in [nil, "Chromecast Remote Plus", "Xiaomi TV", "Other ATVV"] {
    check(RemoteProfile(name: name) == .generic, "unverified remotes use voice only")
}
let cast = RemoteProfile(name: "Chromecast Remote")
check(cast == .chromecast && cast.keyboard == nil && !cast.allowsZeroFields,
      "Chromecast uses standard audio without the Xiaomi keyboard")
check(VoiceKey.matchesChromecast(product: "Chromecast Remote", page: 12, usage: 1) &&
      !VoiceKey.matchesChromecast(product: "Chromecast Remote", page: 1, usage: 6) &&
      !VoiceKey.matchesChromecast(product: "Headphones", page: 12, usage: 1) &&
      !VoiceKey.matchesChromecast(product: nil, page: 12, usage: 1),
      "require the exact Chromecast consumer control service")
var castButtons = ButtonSettings(cursor: false)
let castKeys = VoiceKey.chromecastKeys(buttons: castButtons, listening: true)
check(castKeys[0xC_0000_0041] == 0x7_0000_0028 && castKeys.values.filter { $0 == 0x7_0000_0028 }.count == 1,
      "only Chromecast Menu Pick becomes Return")
check([0x42,0x43,0x44,0x45].map { castKeys[0xC_0000_0000 | UInt64($0)] } ==
      [0x7_0000_0052,0x7_0000_0051,0x7_0000_0050,0x7_0000_004F], "Chromecast D-pad maps to four arrow keys")
check(castKeys[0xC_0000_0223] == VoiceKey.silent && castKeys[0xC_0000_0224] == 0x7_0000_002A &&
      castKeys[0xC_0000_00E2] == 0x7_0000_002C && castKeys.count == 8,
      "Chromecast Home uses the listener, Back deletes, Mute inserts a space and other buttons stay native")
let noListener = VoiceKey.chromecastKeys(buttons: castButtons, listening: false)
check(noListener[0xC_0000_0223] == nil && noListener.count == 7,
      "without input access never swallow Home or send Return instead of newline")
var castPress = EditPress()
castPress.buttons = castButtons
check(castPress.chromecast(usage: 0x223, down: true) == .newline &&
      castPress.chromecast(usage: 0x223, down: true) == nil &&
      castPress.chromecast(usage: 0x223, down: false) == nil &&
      castPress.chromecast(usage: 0x223, down: true) == .newline,
      "one Ctrl-J per Chromecast Home press")
check([0x41,0x42,0x224,0xE2,0xCD,0x221].allSatisfy { castPress.chromecast(usage: UInt32($0), down: true) == nil },
      "do not duplicate direct Chromecast keys or touch the microphone")
castButtons[.home] = .native
castButtons[.menu] = .newline
castButtons[.back] = .left
castPress.buttons = castButtons
let castCustom = VoiceKey.chromecastKeys(buttons: castButtons, listening: true)
check(castCustom[0xC_0000_0223] == nil && castCustom[0xC_0000_0224] == 0x7_0000_0050 &&
      castCustom[0xC_0000_00E2] == VoiceKey.silent && castPress.chromecast(usage: 0xE2, down: true) == .newline,
      "Chromecast obeys the editable Home, Back and Mute slots")
let otherKeys: VoiceKey.Mapping = [0xC_0000_0041: 0x7_0000_0029]
let conflict = VoiceKey.merge(current: otherKeys, owned: [:], requested: castKeys)
check(conflict.mapping[0xC_0000_0041] == otherKeys[0xC_0000_0041] && conflict.owned[0xC_0000_0041] == nil,
      "preserve a custom Chromecast center mapping")
let castWithVolume: VoiceKey.Mapping = [0xC_0000_00E9: 0x7_0000_0052]
let withOK = VoiceKey.merge(current: castWithVolume, owned: [:], requested: castKeys)
check(VoiceKey.merge(current: withOK.mapping, owned: withOK.owned, requested: [:]).mapping == castWithVolume,
      "leaving the terminal removes only the Chromecast keys added by RemoteTalk")
let noCast = VoiceKey(copyServices: { _ in [] })
check(noCast.prepare(profile: cast, buttons: ButtonSettings(), inTerminal: false, trusted: true)
      && !noCast.listening && !noCast.shortcutsReady, "release Chromecast mapping outside terminals")
check(!noCast.prepare(profile: cast, buttons: ButtonSettings(), inTerminal: true, trusted: true)
      && !noCast.listening && !noCast.shortcutsReady, "never claim OK is ready without the Chromecast service")
check(RemoteProfile(name: " mi rc ").keyboard == RemoteProfile.Keyboard(vendor: 0x2717, product: 0x32B8),
      "only the Xiaomi keyboard profile targets the existing editing hardware")
check(ATVV.audio != CBUUID(string: "AB5E0003-0000-0000-0000-000000000000"), "require the full ATVV audio UUID")
let standardCaps: [UInt8] = [0x0B,1,0,2,3,0,160,0,0]
let genericCaps = try ATVV.Capabilities(standardCaps + [1,2], profile: .generic)
check(genericCaps.frameBytes == 160, "read frame size and tolerate extra firmware fields")
let dualCaps = try ATVV.Capabilities([11,1,0,3,3,1,0,0,0], profile: .generic)
check(dualCaps.frameBytes == 256, "dual-rate capability with big-endian frame size")
let legacyXiaomi: [UInt8] = [11,1,0,0,3,0,120,0,0]
try check(try ATVV.Capabilities(legacyXiaomi, profile: .xiaomi).frameBytes == 120,
          "known Xiaomi zero codec quirk remains scoped to its profile")
for (packet, expected): ([UInt8], ATVV.Failure) in [
    ([11], .invalid), ([11,1,0,2,3,0,120], .invalid), ([11,1,0,2,3,0,0,0,0], .invalid),
    ([4,1,0,2,3,0,120,0,0], .invalid), ([11,0,4,0,1,0,134,0,0], .version),
    ([11,2,0,2,3,0,120,0,0], .version), (legacyXiaomi, .codec),
    ([11,1,0,1,3,0,120,0,0], .codec), ([11,1,0,2,0,0,120,0,0], .interaction),
    ([11,1,0,2,1,0,120,0,0], .interaction)
] {
    do {
        _ = try ATVV.Capabilities(packet, profile: .generic)
        fatalError("invalid or unsupported capabilities accepted")
    } catch let error as ATVV.Failure {
        check(error == expected, "explain incompatible ATVV response")
    }
}
check(genericCaps.startFailure([4,3,2,1]) == nil, "accept 16 kHz hold stream")
check(genericCaps.startFailure([4,3,1,1]) == .codec && genericCaps.startFailure([4,3,2]) == .invalid,
      "a capability report cannot authorize malformed or 8 kHz audio")
check(genericCaps.startFailure([4,1,2,1]) == .interaction, "do not assume a toggle will stop on release")
check(dualCaps.syncFailure([10,1,0,0,0,0,0]) == .codec, "detect mid-stream downgrade to 8 kHz")
check(genericCaps.syncFailure([10,2,0,0,0,0,89]) == .invalid, "reject invalid decoder state")
check(genericCaps.syncFailure([10,0,0,0,0,0,0]) == .codec, "reject unannounced generic sync codec")
let rcCaps = try ATVV.Capabilities(legacyXiaomi, profile: .xiaomi)
check(rcCaps.startFailure([4,0,2,0]) == nil && rcCaps.syncFailure([10,0,0,0,0,0,0]) == nil,
      "RC001 legacy capture remains valid")
let testStream = RemoteCapture()
let genericStart: [UInt8] = [4,3,2,1]
check(genericCaps.startFailure(genericStart) == nil && testStream.start(genericStart), "open generic capture")
let genericSync: [UInt8] = [10,2,0,0,0,0,0]
check(genericCaps.syncFailure(genericSync) == nil, "accept a valid 16 kHz sync")
testStream.sync(genericSync)
testStream.append(Data(count: 40))
testStream.append(Data(count: 120))
var genericSamples: Data?
testStream.end { data, _ in genericSamples = data }
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
check(genericSamples?.count == 640, "one fragmented 160-byte frame produces 20 ms of PCM")
var remote = RemoteAudio()
remote.append(Data([0x77]))
check(remote.stop() == nil, "ignore audio outside a session")
check(!remote.start([4, 0, 1, 0]), "unsupported codec")
check(remote.start([4, 0, 2, 0]), "start 16 kHz stream")
remote.append(Data([0x17]))
remote.append(Data([0x89]))
check(remote.stop() == Data([1,0,12,0,10,0,6,0]), "ADPCM state across packets")
check(remote.stop() == nil, "duplicate stop")
check(remote.start([4,0,2,0]), "second session")
remote.sync([10,0,0,0,255,255,0])
remote.append(Data([0]))
check(remote.stop() == Data([255,255,255,255]), "signed sync predictor")

let capture = RemoteCapture()
var dropped: [Int] = []
capture.onDiscardedAudio = { dropped.append($0) }
capture.append(Data(count: 160))
check(dropped.isEmpty, "ignore stray packets before first recording")
let startPacket: [UInt8] = [4,0,2,0]
var completions: [(Data?, Int)] = []
func collect(_ pcm: Data?, _ lateMs: Int) { completions.append((pcm, lateMs)) }
check(capture.start(startPacket), "start capture")
capture.append(Data([0x17]))
capture.end(collect)
check(completions.isEmpty, "stop signal does not discard in-flight packets")
capture.end(collect)
capture.append(Data([0x89]))
capture.append(Data(count: 160))
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
check(completions.count == 1 && completions[0].0?.count == 648 && completions[0].1 == 20,
      "one completion includes only actual late audio in the tail count")
check(completions[0].0?.prefix(8) == Data([1,0,12,0,10,0,6,0]), "tail continues decoder state")
capture.append(Data(count: 160))
capture.append(Data(count: 160))
check(dropped == [20,40], "count audio arriving after finalization without changing the clip")
check(completions[0].0?.count == 648, "discarded audio is excluded from playback and ASR")
check(capture.start(startPacket), "new capture after drain")
capture.append(Data([0x17]))
capture.end(collect)
check(capture.start(startPacket), "new press during drain")
check(completions.count == 2 && completions[1].0 == Data([1,0,12,0]) && completions[1].1 == 0,
      "new start flushes the previous capture without mixing")
capture.append(Data([0x77]))
capture.end(collect)
capture.cancel()
capture.append(Data(count: 160))
check(dropped == [20,40], "disconnect stops counting discarded audio")
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
check(completions.count == 2, "disconnect cancels pending finish")
check(capture.start(startPacket), "restart after disconnect")
capture.append(Data(count: 15_600 * 32 / 4))
capture.end(collect)
for _ in 0..<25 {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    capture.append(Data(count: 160))
}
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
check(completions.count == 3 && completions.last?.0?.count == 16_100 * 32 && completions.last?.1 == 500,
      "16.1 seconds of audio survive a half-second backlog")
check(capture.start(startPacket), "start continuous late packets")
capture.end(collect)
for _ in 0..<30 {
    capture.append(Data(count: 160))
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
}
check(completions.count == 4 && completions.last!.1 < 600, "continuous late audio cannot postpone finish forever")
check(capture.start(startPacket), "restart after deadline")
capture.append(Data(count: 800))
capture.end(collect)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
check(completions.count == 5 && completions.last?.0?.count == 3200 && completions.last?.1 == 0,
      "quiet finish needs no extra packets and reports zero late audio")

check(RemoteCapture.validQuietMs(0) == 160 && RemoteCapture.validQuietMs(1201) == 160,
      "missing or invalid wait settings restore the original 160 ms")
check(RemoteCapture.validQuietMs(100) == 100 && RemoteCapture.validQuietMs(1200) == 1200,
      "support both ends of the wait slider")
let delayed = RemoteCapture()
check(delayed.start(startPacket), "start a long recording with a custom wait")
delayed.append(Data(count: 16_000 * 8))
delayed.end(quietMs: 400, collect)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.24))
delayed.append(Data(count: 400 * 8))
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.24))
check(completions.count == 5, "late audio restarts the custom quiet interval")
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.26))
check(completions.count == 6 && completions.last?.0?.count == 16_400 * 32 && completions.last?.1 == 400,
      "a 400 ms wait preserves the full ending after a 240 ms gap")

let raw = Data([1,0,12,0,10,0,6,0])
let replay = AudioReplay()
check(!replay.available && !replay.playing, "no recording on launch")
replay.replace(with: raw)
check(replay.available && !replay.playing, "recordings are never played automatically")
replay.clear()
check(!replay.available && !replay.playing, "clearing removes the only replay")
replay.replace(with: Data())
check(!replay.available, "empty capture cannot play stale audio")
let testClip = Data(count: 32000)
let testPlayer = try AVAudioPlayer(data: RemoteWAV.encode(testClip))
check(testPlayer.numberOfChannels == 1 && abs(testPlayer.duration - 1) < 0.001,
      "system player decodes one second without recognition padding")
let localBuffer = try OnDevice.recognitionBuffer(raw)
check(localBuffer.frameLength == 8004, "half a second of trailing silence for local recognition")
let localSamples = UnsafeBufferPointer(start: localBuffer.int16ChannelData![0], count: Int(localBuffer.frameLength))
check(localSamples.prefix(4).elementsEqual([1,12,10,6]) && localSamples.dropFirst(4).allSatisfy { $0 == 0 },
      "preserve the last real sample before silence")
check(Draft.clean("  hello\r\n世界\u{1B}\t ") == "hello 世界", "one editable line")
check(Draft.clean(" \n") == nil, "ignore blank draft")

var history = DictationHistory()
let historyAudio = Data(repeating: 0, count: 3200)
func addClip(_ number: Int, failed: Bool = false) -> UUID {
    let id = UUID()
    history.add(id: id, transcript: failed ? nil : "raw \(number)", draft: failed ? nil : "draft \(number)",
                audio: historyAudio, usingAI: false)
    return id
}
_ = addClip(0)
check(history.entries.isEmpty && !history.keepAudio, "history and retention of audio start off")
history.setLimit(5)
let firstClip = addClip(1)
_ = addClip(2, failed: true)
check(history.entries.count == 1 && history.entries.first?.audio == nil &&
      history.entries.first?.transcript == "raw 1" && history.entries.first?.draft == "draft 1",
      "text-only history keeps the raw and delivered versions without empty failures")
history.setKeepAudio(true)
let failedClip = addClip(3, failed: true)
check(history.entries.first?.audio == historyAudio && history.entries.first?.draft == nil &&
      history.entries.last?.audio == nil, "audio retention can rescue failed transcriptions without backfilling older entries")
history.setRetry("new\nresult", usingAI: true, for: failedClip)
check(history.entries.first?.retry?.text == "new result" && history.entries.first?.retry?.usingAI == true &&
      history.entries.first?.draft == nil, "retry stays separate and safe for single-line insertion")
let recentClip = addClip(4)
history.setRetry("alternative", usingAI: false, for: recentClip)
check(history.entries[0].retry?.usingAI == false, "label local retries separately from cloud retries")
check(history.entries.first?.draft == "draft 4" && history.entries.first?.retry?.text == "alternative" &&
      history.entries[1].retry?.text == "new result", "compare by recording ID without changing either draft")
history.clearAudio(for: recentClip)
check(history.entries.first?.audio == nil && history.entries[1].audio != nil,
      "clear the current recording without deleting other recordings")
history.remove(failedClip)
history.setRetry("late", usingAI: false, for: failedClip)
check(history.entries.map(\.id) == [recentClip, firstClip], "a late retry never revives a removed recording")
history.setLimit(10)
for number in 5...16 { _ = addClip(number) }
check(history.entries.count == 10 && history.entries.first?.draft == "draft 16" &&
      history.entries.last?.draft == "draft 7", "evict the oldest recordings first")
history.setLimit(5)
check(history.entries.count == 5 && history.entries.last?.draft == "draft 12", "lowering the limit trims immediately")
_ = addClip(17, failed: true)
history.setKeepAudio(false)
check(history.entries.allSatisfy { $0.audio == nil && $0.draft != nil },
      "turning audio off drops all clips and removes empty failure rows")
history.clear()
check(history.entries.isEmpty && history.limit == 5, "clear history without changing preferences")
history.setKeepAudio(true)
_ = addClip(18)
history.setLimit(0)
_ = addClip(19)
check(history.entries.isEmpty && !history.keepAudio, "disabling history purges entries and audio consent")

let pairs: [Corrections.Rule] = [
    .init(" 方向剑 ", " 方向键 "), .init("deep sick", "DeepSeek"),
    .init("remote", "远程"), .init("remote talk", "RemoteTalk"),
    .init("git", "Git"), .init("a.b", "$1"), .init("甲", "乙"), .init("乙", "丙"),
    .init("", "")
]
let corrections = try Corrections(enabled: true, rules: pairs)
let plain = Corrections.saved(nil)
check(plain.formattedDraft("我今天做了一个interview。") == "我今天做了一个 interview。",
      "space English before Chinese punctuation without enabling corrections")
check(plain.formattedDraft("用V0.4版本测试V8发动机和0.4.3 Pro版") == "用 V0.4 版本测试 V8 发动机和 0.4.3 Pro 版",
      "keep versions and alphanumeric names together")
check(plain.formattedDraft("请用Codex CLI检查API_KEY和C++代码") == "请用 Codex CLI 检查 API_KEY 和 C++ 代码",
      "format English names and identifiers on both sides of Chinese")
check(plain.formattedDraft("今天有3个 API, 已经  OK了!") == "今天有3个 API, 已经  OK 了!",
      "preserve quantities, existing spaces and punctuation")
check(corrections.formattedDraft("用deep sick检查方向剑") == "用 DeepSeek 检查方向键",
      "apply dictionary corrections before spacing")
check(plain.formattedDraft(" \n") == nil, "ignore empty formatted speech")
check(!Corrections.saved(nil).enabled, "corrections default to off")
check(corrections.rules.count == 8, "skip empty editor rows")
check(corrections.draft(" 方向剑和方向剑\nDeep  Sick的结果 ") == "方向键和方向键 DeepSeek的结果",
      "correct repeated phrases and mixed-language drafts after cleaning")
check(corrections.draft("看REMOTE TALK和remote") == "看RemoteTalk和远程", "prefer longer phrases at one position")
check(corrections.draft("甲乙甲") == "乙丙乙", "never apply a second rule to a replacement")
check(corrections.draft("git GitHub _git git_key git2 2git 用git.") == "Git GitHub _git git_key git2 2git 用Git.",
      "avoid replacing part of an ASCII identifier")
check(corrections.draft("a.b a-b") == "$1 a-b", "treat both sides literally")
let international = try Corrections(enabled: true, rules: [.init("cafe", "café"), .init("тест", "текст")])
check(international.draft("cafe précafe cafeïne тест тесты") == "café précafe cafeïne текст тесты",
      "multilingual corrections respect whole words")
check(corrections.draft("\n") == nil, "ignore empty speech")
let paused = try Corrections(enabled: false, rules: pairs)
let savedRules = Corrections.saved(paused.storedValue)
check(!savedRules.enabled && savedRules.rules.count == 8 && savedRules.draft(" 方向剑 ") == "方向剑",
      "disabling corrections keeps the dictionary across launches")
let encodedRules = try PropertyListSerialization.data(fromPropertyList: corrections.storedValue, format: .binary, options: 0)
let preferences = try PropertyListSerialization.propertyList(from: encodedRules, format: nil) as? [String: Any]
check(Corrections.saved(preferences).draft("方向剑") == "方向键", "restore active corrections from preferences")
for invalid: [Corrections.Rule] in [
    [.init(" ", "text")], [.init("text", "")], [.init("text", "a\nb")],
    [.init("text", "a\u{1B}b")], [.init("Deep Sick", "A"), .init(" deep  sick ", "B")]
] {
    do {
        _ = try Corrections(enabled: true, rules: invalid)
        fatalError("accepted invalid correction")
    } catch let error as VoiceError {
        check(error.message.inLanguage(.chinese).contains("条") && error.message.inLanguage(.english).contains("Row"),
              "identify the incomplete, unsafe or duplicate rule in both languages")
    }
}

check(Corrections.matches("  DEEP  sick ", source: "deep sick", replacement: "DeepSeek") &&
      Corrections.matches("seek", source: "另一种写法", replacement: "DeepSeek") &&
      !Corrections.matches("方向", source: "deep sick", replacement: "DeepSeek"),
      "dictionary filters by both spellings, ignoring case and repeated spaces")
let manual = try Corrections(enabled: false, rules: [.init("deep sick", "DeepSeek")])
check(manual.containsSource("Deep   Sick") && manual.draft("deep sick") == "deep sick",
      "paused rules stay visible without changing speech")

// Preserve scoped entries from other editions without applying them globally.
let scoped = try Corrections(enabled: true, rules: [.init("main", "Main", context: "branch")])
let restored = Corrections.saved(scoped.storedValue)
check(restored.rules.first?.context == "branch" && restored.draft("main") == "main",
      "keep scoped corrections inactive in Basic")

let configFile = URL(fileURLWithPath: ".build/ai-test-\(UUID().uuidString)/ai.json")
let supported = Set(["zh-CN", "en-GB", "en-US", "fr-FR"].map { Locale(identifier: $0) })
check(OnDevice.match("zh-Hans-CN", supported: supported)?.identifier == "zh-CN",
      "match the Mac's simplified Chinese preference to mainland Mandarin")
check(OnDevice.match("en-GB", supported: supported)?.identifier == "en-GB" &&
      OnDevice.match("fr", supported: supported)?.identifier == "fr-FR",
      "match the preferred language and region rather than hardcoding Mandarin")
check(OnDevice.match("es-ES", supported: supported) == nil, "never substitute an unrelated language")
let defaultAI = try AISettings.load(from: configFile)
check(defaultAI == AISettings() && defaultAI.isDeepSeek && defaultAI.keySource == .environment,
      "default to DeepSeek with the existing DS_APIKEY")
try FileManager.default.createDirectory(at: configFile.deletingLastPathComponent(), withIntermediateDirectories: true)
let legacy = #"{"deepSeekSource":"keychain","deepSeekURL":"https://api.deepseek.com/v1/tools/asr","doubaoSource":"environment","doubaoModel":"unused"}"#
try Data(legacy.utf8).write(to: configFile)
let migrated = try AISettings.load(from: configFile)
check(migrated.keySource == .keychain && migrated.account == "deepseek" && migrated.model.isEmpty,
      "preserve the previous DeepSeek Keychain account and request format")
try migrated.save(to: configFile)
let fields = try JSONSerialization.jsonObject(with: Data(contentsOf: configFile)) as? [String: String]
check(Set(fields?.keys.map { $0 } ?? []) == ["endpoint", "model", "keySource"],
      "one ASR configuration without provider lists or secrets")
var settings = AISettings(endpoint: "https://speech.example.org:8443/v1/audio/transcriptions",
                          model: "vendor/speech-v2", keySource: .keychain)
try settings.save(to: configFile)
let restoredAI = try AISettings.load(from: configFile)
check(restoredAI == settings && !settings.isDeepSeek && settings.account != migrated.account,
      "custom ASR settings persist without sharing the DeepSeek key")
let customRequest = try AIASR(key: "test-only", settings: restoredAI).request(Data([0,0]), boundary: "boundary")
check(customRequest.url?.absoluteString == settings.endpoint &&
      customRequest.value(forHTTPHeaderField: "Authorization") == "Bearer test-only" &&
      String(decoding: customRequest.httpBody!, as: UTF8.self).contains("name=\"model\"\r\n\r\nvendor/speech-v2\r\n--boundary"),
      "custom endpoints receive a model alongside the audio file")
var other = settings
other.endpoint = "https://second.example.com/recognize"
check(other.account != settings.account, "never reuse a stored key for a different ASR URL")
other.keySource = .environment
do { try other.validate(); fatalError("custom service received DeepSeek environment credentials") }
catch is VoiceError { print("PASS no environment key for custom endpoints") }
for invalid in ["", "bad key", "test-only\n"] {
    do { _ = try PlanKey.validated(invalid); fatalError("invalid key accepted") }
    catch let error as VoiceError {
        check(!error.localizedDescription.contains("test-only"), "reject invalid keys without echoing values")
    }
}
for invalid in ["http://speech.example.org/asr", "https://api.deepseek.com@invalid.test/asr",
                "https://speech.example.org/asr?token=test", "https://speech.example.org/v1/chat/completions",
                "https://speech.example.org/v1/audio/speech", "https://speech.example.org"] {
    var bad = settings
    bad.endpoint = invalid
    do { try bad.save(to: configFile); fatalError("invalid endpoint saved") }
    catch is VoiceError { print("PASS reject malformed or non-ASR endpoint") }
}
var badModel = settings
badModel.model = "bad\r\nX-Test: value"
do { try badModel.save(to: configFile); fatalError("invalid model saved") }
catch is VoiceError { print("PASS reject invalid multipart model") }
try check(try AISettings.load(from: configFile) == settings, "failed edit preserves saved AI settings")
try Data("{".utf8).write(to: configFile)
do { _ = try AISettings.load(from: configFile); fatalError("malformed configuration ignored") }
catch is VoiceError { print("PASS malformed configuration never silently changes credential source") }

let ds = AIASR(key: "test-only")
let upload = try ds.request(raw, boundary: "testBoundary")
check(upload.url?.absoluteString == "https://api.deepseek.com/v1/tools/asr" && upload.httpMethod == "POST",
      "DeepSeek uses the official audio endpoint")
check(upload.value(forHTTPHeaderField: "Authorization") == "Bearer test-only" &&
      upload.value(forHTTPHeaderField: "Content-Type") == "multipart/form-data; boundary=testBoundary",
      "DeepSeek bearer and multipart headers")
let prefix = Data("--testBoundary\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
let wavHeader = Data([82,73,70,70,44,0,0,0,87,65,86,69,102,109,116,32,16,0,0,0,1,0,1,0,
                      128,62,0,0,0,125,0,0,2,0,16,0,100,97,116,97,8,0,0,0])
try check(try RemoteWAV.encode(raw) == wavHeader + raw, "playback preserves raw samples through the last byte")
check(upload.httpBody == prefix + wavHeader + raw + Data("\r\n--testBoundary--\r\n".utf8),
      "single 16 kHz mono PCM WAV part preserves the final sample")
try check(try AIASR.result(Data(#"{"text":"你好","duration_ms":3200}"#.utf8), status: 200) == "你好",
      "DeepSeek returns the transcript")
for status in [200, 401, 402, 429, 503] {
    do {
        _ = try AIASR.result(Data(#"{"error":"private-test-detail"}"#.utf8), status: status)
        fatalError("invalid DeepSeek response accepted")
    } catch let error as VoiceError {
        check(!error.localizedDescription.contains("private-test-detail"), "DeepSeek errors exclude response body")
    }
}
for invalid in [Data(), Data([0x12])] {
    do {
        _ = try ds.request(invalid)
        fatalError("invalid PCM accepted")
    } catch is VoiceError { print("PASS reject invalid PCM") }
}
let ordinary = [UInt64(7) << 32 | 4: UInt64(7) << 32 | 5]
check(!VoiceKey.needsInputAccess(trusted: true, listening: false, access: kIOHIDAccessTypeGranted),
      "a missing keyboard listener with permission is not a permission failure")
check(VoiceKey.needsInputAccess(trusted: true, listening: false, access: kIOHIDAccessTypeDenied) &&
      VoiceKey.needsInputAccess(trusted: true, listening: false, access: kIOHIDAccessTypeUnknown),
      "request missing input access for the remote listener")
check(!VoiceKey.needsInputAccess(trusted: false, listening: false, access: kIOHIDAccessTypeUnknown) &&
      !VoiceKey.needsInputAccess(trusted: true, listening: true, access: kIOHIDAccessTypeDenied),
      "do not reprompt a working listener or a user who still needs accessibility")
let f5Mapping = [VoiceKey.f5: VoiceKey.silent]
let muted = VoiceKey.merge(current: ordinary, owned: [:], requested: f5Mapping)
check(muted.mapping[VoiceKey.f5] == VoiceKey.silent, "mute remote F5 only")
check(VoiceKey.merge(current: [VoiceKey.f5: 1234], owned: [:], requested: f5Mapping).owned.isEmpty, "respect existing key maps")
check(muted.mapping[ordinary.keys.first!] == ordinary.values.first, "retain unrelated keys")
// Simulate the audio connection surviving a lost keyboard service. Never map real keys in tests.
var attempts: [IOHIDEventSystemClient] = []
let disconnectedKeys = VoiceKey(copyServices: { client in
    attempts.append(client)
    return []
})
check(!disconnectedKeys.prepare(profile: .generic, buttons: ButtonSettings(newline: "home", cursor: true), inTerminal: true, trusted: true)
      && attempts.isEmpty && !disconnectedKeys.listening, "generic voice never opens the Xiaomi keyboard path")
for _ in 0..<2 {
    check(!disconnectedKeys.prepare(profile: .xiaomi, buttons: ButtonSettings(newline: "home", cursor: false), inTerminal: true, trusted: false),
          "a missing remote cannot report working mappings")
}
check(attempts.count == 2 && attempts[0] !== attempts[1],
      "retry discovers the remote through a fresh HID client")
disconnectedKeys.restore()
_ = disconnectedKeys.prepare(profile: .xiaomi, buttons: ButtonSettings(newline: "home", cursor: false), inTerminal: false, trusted: false)
check(attempts.count == 3 && attempts[1] !== attempts[2], "reconnect does not reuse a disconnected HID client")
var oversized = RemoteAudio()
check(oversized.start([4,0,2,0]), "start bounded recording")
oversized.append(Data(count: 480001))
check(oversized.stop() == nil, "discard oversized recording")
check(ButtonSettings()[.home] == .newline, "default newline is Home")
check(ButtonSettings(newline: "menu")[.menu] == .newline && ButtonSettings(newline: "off")[.home] == .native, "restore selected key or disable")
check(RemoteButton.home.usage == 0x4A, "Xiaomi Home usage")
check(!RemoteButton.allCases.contains { $0.usage == 0x28 || $0.usage == 0x3E }, "reserve OK and voice")
var presses = EditPress()
check(presses.handle(usage: 0x65, down: true) == nil, "inactive listener cannot insert spaces")
check(presses.handle(usage: 0xF1, down: true) == nil, "inactive listener cannot delete")
presses.buttons = ButtonSettings(newline: "home")
let menu = presses.handle(usage: 0x65, down: true)
for down in [true, false] {
    let event = menu?.event(down: down)
    check(event?.type == (down ? .keyDown : .keyUp) && event?.getIntegerValueField(.keyboardEventKeycode) == 49
          && event?.flags == [], "Menu sends a plain Mac Space")
}
check(presses.handle(usage: 0x65, down: true) == nil, "holding Menu does not repeat spaces")
check(presses.handle(usage: 0x65, down: false) == nil, "release inserts no extra space")
check(presses.handle(usage: 0x65, down: true)?.rawValue == 49, "second Menu press inserts another space")
check(presses.handle(usage: 0x28, down: true) == nil, "OK never inserts newline")
check(presses.handle(usage: 0x50, down: true) == nil, "directional left never deletes")
check(presses.handle(usage: 0x4A, down: true) == .newline, "one newline on press")
check(presses.handle(usage: 0x4A, down: true) == nil, "no repeats while held")
check(presses.handle(usage: .max, down: true) == nil, "ignore HID array marker")
let back = presses.handle(usage: 0xF1, down: true)
check(back == .backspace, "raw Xiaomi Back deletes even while Home is held")
for down in [true, false] {
    let event = back?.event(down: down)
    check(event?.type == (down ? .keyDown : .keyUp) && event?.getIntegerValueField(.keyboardEventKeycode) == 51
          && event?.flags == [], "send plain Mac Backspace")
}
check(presses.handle(usage: 0xF1, down: true) == nil, "holding Back does not repeat deletion")
check(presses.handle(usage: 0xF1, down: false) == nil, "release does not delete")
check(presses.handle(usage: 0xF1, down: true) == .backspace, "second Back press deletes once")
check(presses.handle(usage: 0x4A, down: false) == nil, "release inserts nothing")
let newline = presses.handle(usage: 0x4A, down: true)
for down in [true, false] {
    let event = newline?.event(down: down)
    check(event?.type == (down ? .keyDown : .keyUp) && event?.getIntegerValueField(.keyboardEventKeycode) == 38
          && event?.flags == .maskControl, "Home sends Ctrl-J for multiline prompts in Codex CLI and Claude Code")
}
presses.buttons = ButtonSettings(newline: "off")
check(presses.handle(usage: 0x4A, down: true) == nil, "disabled newline")
check(presses.handle(usage: 0xF1, down: true) == .backspace, "Back works with newline off")
check(presses.handle(usage: 0x65, down: true)?.rawValue == 49, "Menu works with newline off")
presses.buttons = ButtonSettings(newline: "menu")
check(presses.handle(usage: 0x65, down: true) == .newline, "explicit Menu newline takes precedence over space")
presses.buttons = ButtonSettings(newline: "back")
check(presses.handle(usage: 0xF1, down: true) == .newline, "Back assigned to newline does not delete")
let home: UInt64 = 0x7_0000_004A
let shortcuts = VoiceKey.shortcuts(buttons: ButtonSettings(newline: "home", cursor: true), inTerminal: true, listening: true)
check(shortcuts[home] == VoiceKey.silent, "prevent native Home jumping to line start")
check(shortcuts[0x7_0000_0080] == 0x7_0000_0052, "volume plus to up")
check(shortcuts[0x7_0000_0081] == 0x7_0000_0051, "volume minus to down")
check(shortcuts[0x7_0000_0028] == nil, "OK passes through")
check(shortcuts[0x7_0000_00F1] == VoiceKey.silent, "suppress native Back so only the listener sends Backspace")
check(shortcuts[0x7_0000_0065] == VoiceKey.silent, "suppress native Menu while the listener handles it")
for arrow: UInt64 in 0x4F...0x52 {
    check(shortcuts[VoiceKey.silent | arrow] == nil, "preserve native arrow keys for CLI prompt editing")
}
check(VoiceKey.shortcuts(buttons: ButtonSettings(newline: "back", cursor: true), inTerminal: true, listening: true)[0x7_0000_00F1] == VoiceKey.silent,
      "Back selected for newline never also deletes")
check(VoiceKey.shortcuts(buttons: ButtonSettings(newline: "back", cursor: true), inTerminal: true, listening: false)[0x7_0000_00F1] == nil,
      "missing input permission never turns a newline into deletion")
check(VoiceKey.shortcuts(buttons: ButtonSettings(newline: "off", cursor: false), inTerminal: true, listening: true)[0x7_0000_00F1] == VoiceKey.silent,
      "listener owns Back even with newline and cursor shortcuts off")
check(VoiceKey.shortcuts(buttons: ButtonSettings(newline: "home", cursor: false), inTerminal: true, listening: false).isEmpty,
      "no listener leaves Home and Back untouched")
check(VoiceKey.shortcuts(buttons: ButtonSettings(newline: "home", cursor: true), inTerminal: false, listening: true).isEmpty,
      "normal keys outside terminal")
let buttonURL = configFile.deletingLastPathComponent().appendingPathComponent("buttons.json")
let previousButtons = ButtonSettings(newline: "tv", cursor: false)
let firstButtons = try ButtonSettings.loadOrCreate(from: buttonURL, legacy: previousButtons)
check(firstButtons[.tv] == .newline && firstButtons[.home] == .native && firstButtons[.volumeUp] == .native &&
      firstButtons[.volumeDown] == .native && firstButtons[.menu] == .space && firstButtons[.back] == .backspace,
      "migrate existing newline choice and disabled volume mapping")
var customButtons = firstButtons
customButtons[.back] = .native
customButtons[.menu] = .backspace
customButtons[.volumeUp] = .left
customButtons[.volumeDown] = .space
customButtons[.home] = .right
try customButtons.save(to: buttonURL, replacing: firstButtons)
let loadedButtons = try ButtonSettings.loadOrCreate(from: buttonURL, legacy: ButtonSettings())
check(loadedButtons == customButtons, "file wins over old preferences after restart")
let customMap = VoiceKey.shortcuts(buttons: loadedButtons, inTerminal: true, listening: true)
check(customMap[0x7_0000_0080] == 0x7_0000_0050 && customMap[0x7_0000_0081] == VoiceKey.silent &&
      customMap[0x7_0000_00F1] == nil && customMap[home] == VoiceKey.silent, "map each button independently and release native buttons")
presses.buttons = loadedButtons
check(presses.handle(usage: 0xF1, down: true) == nil && presses.handle(usage: 0x65, down: true) == .backspace &&
      presses.handle(usage: 0x80, down: true) == nil && presses.handle(usage: 0x81, down: true) == .space &&
      presses.handle(usage: 0x4A, down: true) == .right, "direct arrows never repeat through the listener")
check(VoiceKey.shortcuts(buttons: loadedButtons, inTerminal: false, listening: true).isEmpty,
      "custom mappings are terminal-only")
do {
    try firstButtons.save(to: buttonURL, replacing: firstButtons)
    fatalError("overwrote an external edit")
} catch is VoiceError { print("PASS reject stale button editor saves") }
let buttonData = try Data(contentsOf: buttonURL)
let goodFile = try JSONDecoder().decode([String:String].self, from: buttonData)
check(goodFile.count == 6 && goodFile["menu"] == "backspace" && goodFile["volumeUp"] == "left",
      "button file uses readable names")
for entry in [("menu", "send"), ("ok", "newline"), ("voice", "backspace"), ("back", nil)] {
    var badFile = goodFile
    badFile[entry.0] = entry.1
    let data = try JSONEncoder().encode(badFile)
    try data.write(to: buttonURL)
    do {
        _ = try ButtonSettings.loadOrCreate(from: buttonURL, legacy: previousButtons)
        fatalError("accepted an invalid mapping")
    } catch is VoiceError {
        try check(Data(contentsOf: buttonURL) == data, "keep invalid button file intact for manual repair")
    }
}
let existing = [home: UInt64(1234)]
let combined = VoiceKey.merge(current: existing, owned: [:], requested: shortcuts)
check(combined.mapping[home] == 1234 && combined.owned[home] == nil, "do not overwrite existing key maps")
let off = VoiceKey.merge(current: combined.mapping, owned: combined.owned, requested: [:])
check(off.mapping == existing, "restore when leaving terminal")
let replaced = VoiceKey.merge(current: existing, owned: shortcuts, requested: [:])
check(replaced.mapping == existing, "preserve a user's later changes")
check(OnDevice.context.contains("方向键") && OnDevice.context.contains("方向下键"), "remote terms in Chinese speech context")
