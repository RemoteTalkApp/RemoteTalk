import AVFoundation
import CoreGraphics
import CoreBluetooth
import Foundation
import IOKit.hidsystem

func check(_ condition: @autoclosure () throws -> Bool, _ label: String) rethrows {
    guard try condition() else { fatalError("Failed: \(label)") }
    print("PASS", label)
}

let buildInfo = BuildInfo(["CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "42",
                           "RemoteTalkRevision": "aabbccddee-modified", "Path": "private"])
check(buildInfo.description == "\(BuildInfo.edition) 1.2.3 (42) · Git aabbccddee-modified",
      "support text identifies modified builds without including other metadata")
check(BuildInfo([:]).revision == "unknown", "builds without Git metadata do not invent a revision")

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
var switching = ATVVDiscovery<TestRemote>(saved: first.identifier.uuidString)
switching.requireSelection()
switching.rejected(retry: first, now: 0)
check(!switching.retryDue(at: 60), "do not schedule reconnection during manual selection")
switching.restartSearch()
check(switching.observe([first], connected: true) == nil,
      "a failed manual switch must not grab the old remote on wake")
var recovering = ATVVDiscovery<TestRemote>(saved: first.identifier.uuidString)
recovering.rejected(retry: first, now: 0)
check(!recovering.retryDue(at: 1) && recovering.observe([rediscovered], connected: true) == nil,
      "avoid immediately reconnecting a stale paired peripheral")
check(recovering.retryDue(at: 2), "retry a transient failure on the next search tick")
recovering.restartSearch()
check(!recovering.retryDue(at: 2) && recovering.observe([second], connected: true) == nil &&
      recovering.observe([rediscovered], connected: false) === rediscovered,
      "resume discovery only for the last ready remote")
for delay in [4, 8, 16, 30, 30] {
    recovering.rejected(retry: rediscovered, now: 100)
    check(!recovering.retryDue(at: 100 + Double(delay) - 1) && recovering.retryDue(at: 100 + Double(delay)),
          "back off repeated failures up to 30 seconds")
    recovering.restartSearch()
}
recovering.confirmed(rediscovered)
recovering.rejected(retry: first, now: 0)
check(recovering.retryDue(at: 2), "a successful handshake resets the retry delay")
recovering.requireSelection()
check(!recovering.retryDue(at: 60), "switching remotes cancels delayed recovery")
recovering.confirmed(first)
recovering.rejected(retry: second, now: 0)
check(!recovering.retryDue(at: 60), "a failure on a different remote cannot auto-select the old one")
recovering.confirmed(first)
recovering.rejected()
check(!recovering.retryDue(at: .infinity), "incompatible voice profiles do not trigger retries")
var multiple = ATVVDiscovery<TestRemote>()
check(multiple.observe([first, second], connected: true) == nil, "do not pick an arbitrary paired remote")
var timedOut = ATVVDiscovery<TestRemote>(saved: first.identifier.uuidString)
check(!timedOut.retryTimeout(second), "a timeout on another remote must not switch back automatically")
check(timedOut.retryTimeout(first), "retry a timed-out connection to the last working remote")
timedOut.restartSearch()
check(timedOut.observe([second, rediscovered], connected: true) === rediscovered,
      "a fresh Bluetooth manager can recover the saved remote")
check(!timedOut.retryTimeout(rediscovered), "only restart the Bluetooth manager once per outage")
timedOut.rejected(retry: rediscovered, now: 0)
check(timedOut.retryDue(at: 2), "a second timeout can recover without another immediate restart")
timedOut.confirmed(rediscovered)
check(timedOut.retryTimeout(rediscovered), "a successful handshake resets timeout recovery")
timedOut.confirmed(first)
timedOut.requireSelection()
check(!timedOut.retryTimeout(first), "respect an explicit remote switch on timeout")

for name in ["小米蓝牙语音遥控器", "Xiaomi Bluetooth Remote 2", "MI RC"] {
    check(RemoteProfile(name: name) == .xiaomi, "RC001 keeps its keyboard profile")
}
for name: String? in [nil, "Chromecast Remote Plus", "Xiaomi TV", "Other ATVV"] {
    check(RemoteProfile(name: name) == .generic, "unverified remotes use voice only")
}
// The diagram, editing list and hardware test must agree for every supported model.
do {
    for profile in RemoteProfile.allCases {
        let rows = profile.keyRows.flatMap { $0 }
        let mapped = profile.testInputs.values.compactMap { key -> RemoteButton? in
            if case .mapped(let button) = key { return button }
            return nil
        }
        check(rows.count == Set(rows).count && rows.contains(.voice) &&
              Set(mapped) == Set(profile.editableButtons), "diagram matches the editable inputs for \(profile)")
        if let center = profile.centerKey {
            check(profile.testInputs[center] == .center && RemoteDirection.allCases.allSatisfy {
                guard let source = $0.source(profile) else { return false }
                return profile.testInputs[source] == .direction($0)
            }, "test mode covers all five D-pad inputs for \(profile)")
        }
    }
    check(RemoteProfile.generic.testInputs.isEmpty && RemoteProfile.generic.keyRows == [[.voice]],
          "unknown remotes never acquire guessed mappings")
    check(Set(RemoteProfile.xiaomi.editableButtons) == Set(RemoteButton.allCases) &&
          RemoteProfile.xiaomi.testInputs[VoiceKey.f5] == .voice, "all Xiaomi keys appear on the diagram")
    check(RemoteProfile.chromecast.testInputs[0xC_0000_00E2] == .mapped(.menu) &&
          RemoteProfile.chromecast.testInputs.count == 8, "Mute shares Menu while native Chromecast keys stay untouched")
    var settings = ButtonSettings()
    let home = RemoteKey.mapped(.home)
    check(home.role(settings) == .editing, "newline uses editing color")
    settings[.home] = .left
    check(home.role(settings) == .navigation, "color follows an unsaved change to cursor movement")
    settings[.home] = .native
    check(home.role(settings) == .native, "restoring native behavior removes the action color")
    let listener = EditListener()
    var events: [Bool] = []
    listener.onTestInput = { _, down in events.append(down) }
    listener.handle(0x7_0000_0028, down: true)
    listener.handle(0x7_0000_0028, down: false)
    listener.stop()
    check(events == [true,false] && listener.onTestInput == nil, "test captures press and release and stops on teardown")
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
let punctuationRequest = OnDevice.request(locale: Locale(identifier: "zh-CN"), terms: [], model: nil)
check(punctuationRequest.requiresOnDeviceRecognition && punctuationRequest.addsPunctuation,
      "request Apple punctuation without cloud recognition")
check(Draft.local("请检查给他仓库的多可配置，看看连接池有没有内存泄漏，然后运行测试") ==
      "请检查 GitHub 仓库的 Docker 配置，看看连接池有没有内存泄漏，然后运行测试。", "local terms and sentence ending")
check(Draft.local("打开给他 仓库") == "打开 GitHub 仓库" &&
      Draft.local("检查多可镜像") == "检查 Docker 镜像", "developer terms depend on adjacent context")
check(Draft.local("帮我看看 Poster SQL 连接池") == "帮我看看 PostgreSQL 连接池" &&
      Draft.local("Can you review this pool request?") == "Can you review this pull request?" &&
      Draft.local("Check the doctor configuration, then rerun the tests") ==
      "Check the Docker configuration, then rerun the tests.", "English speech variants in developer contexts")
for phrase in ["给他打电话", "我给他仓库的钥匙", "给他仓库的钥匙", "最多可配置", "更多可配置选项", "doctor appointment",
               "swimming pool request", "git status", "git commit -m 'fix, then test'", "/tmp/project/main.swift",
               "v0.4.3", "请帮我检查配置文件，版本是 v1.2.3", "检查 GitHub 仓库，测试通过了吗？"] {
    check(Draft.local(phrase) == phrase, "keep unrelated speech, commands, versions and punctuation intact")
}
check(Draft.formatted("检查给他仓库") == "检查给他仓库", "cloud formatting does not apply local speech rules")
check(Draft.local("想把 session 切换功能也放到贝壳里面") == "想把 Session 切换功能也放到 Basic 里面" &&
      Draft.local("按键设置加入贝壳版") == "按键设置加入 Basic 版" &&
      Draft.local("在终端里切换下一个 Station") == "在终端里切换下一个 Session", "mixed-language navigation phrases")
for phrase in ["我在海边捡到了贝壳", "把它放到贝壳里面", "切换 Python 版本", "切换 Station", "open Central Station",
               "查看 sessionStorage", "把 Python 切换到虚拟环境", "session_id = '123'"] {
    check(Draft.local(phrase) == phrase, "preserve ambiguous speech and code")
}
// Mixed dictation. Preserve the words outside a high-confidence term.
let developerDrafts = [
    ("帮我检查给 tab 仓库的 Docker 配置", "帮我检查 GitHub 仓库的 Docker 配置"),
    ("看一下 PostgreSQL 的连接池有没有内存泄漏", "看一下 PostgreSQL 的连接池有没有内存泄漏"),
    ("把塞省切换功能放到 Basic 和 por 里面", "把 Session 切换功能放到 Basic 和 Pro 里面"),
    ("用 Clack code 的检查一下，code 是刚才提交代码。", "用 Claude Code 的检查一下，code 是刚才提交代码。"),
    ("检查 PPT 是否过期，然后重启了地址服务。", "检查 PPT 是否过期，然后重启了地址服务。"),
    ("帮我检查 get up 仓库的 do 可配置。", "帮我检查 GitHub 仓库的 Docker 配置。"),
    ("看一下 Postgressircle 的连接尺有没有内存泄露。", "看一下 PostgreSQL 的连接池有没有内存泄露。"),
    ("把 Seshon 切换功能放到 bashic 和 Paul 里面。", "把 Session 切换功能放到 Basic 和 Pro 里面。"),
    ("用 clocod 检查一下 codex 刚才提交的代码。", "用 Claude Code 检查一下 Codex 刚才提交的代码。"),
    ("检查 APIK 是否过期，然后重启 retit 服务。", "检查 API Key 是否过期，然后重启 Redis 服务。")
]
for (heard, expected) in developerDrafts {
    check(Draft.local(heard) == expected, "repair mixed dictation: \(heard)")
    check(Draft.local(expected) == expected, "repeated local formatting is stable")
}
for (heard, expected) in [
    ("检查 Gathop 仓库", "检查 GitHub 仓库"),
    ("在 gidlap 创建项目", "在 GitLab 创建项目"),
    ("交给 cloccode 修复", "交给 Claude Code 修复"),
    ("同步 Githbu 代码库", "同步 GitHub 代码库"),
    ("查看 Gitlba 仓库", "查看 GitLab 仓库"),
    ("请切换到下一个 Sesion", "请切换到下一个 Session"),
    ("赛声切换功能", "Session 切换功能"),
    ("检查多克容器", "检查 Docker 容器"),
    ("Inspect the Doker image.", "Inspect the Docker image."),
    ("Rotate the API kee before it expires.", "Rotate the API Key before it expires."),
    ("检查 PostgresQL 的连接池", "检查 PostgreSQL 的连接池"),
    ("重启 Redsi 服务", "重启 Redis 服务")
] {
    check(Draft.local(heard) == expected, "recover a technical name with a nearby cue: \(heard)")
}
for phrase in [
    "给 tab 换个颜色", "get up early", "Git 仓库", "检查 Git 仓库", "检查 GitHubEnterprise 仓库",
    "打开 GithbuRepo", "检查 GitLub 仓库", "重启 RedsiService", "APIKexpires",
    "查看 Dockers 容器", "重启 Redist 服务", "用 Cloud Code 检查代码", "用 codec 检查代码",
    "这是 Seshon 切换, 不是 Session 切换", "设置 DokerImage 标签", "给 Paul 打电话", "我和 Paul 里面只有他懂编程", "把照片放到 Basic 和 Paul 里面",
    "Session 切换完成后通知 Paul", "这个人叫 Seshon", "APIK 是项目名", "检查 API 是否过期",
    "检查 PPT 是否过期", "重启地址服务", "重启 Reddit 服务", "检查 code 刚才提交的代码",
    "请保留 APIK 的拼写", "我说的是 Seshon 切换, 不是 Session 切换", "检查 'get up 仓库' 的拼写",
    "git commit -m '检查 get up 仓库'", "查看 /var/getup 仓库", "检查 get-up 仓库",
    "重启 retit.service", "检查 APIK.json 是否过期", "Restart the editor service.",
    "Open a Git repository.", "Switch to the next section.", "检查很多可配置选项"
] {
    check(Draft.local(phrase) == phrase, "do not guess ambiguous names or edit code: \(phrase)")
}
check(Draft.formatted("检查 get up 仓库") == "检查 get up 仓库", "keep cloud ASR independent of local repairs")
let mixedPhrases = DeveloperVocabulary.phrases(for: Locale(identifier: "zh-CN"), prioritizing: ["MyProject"])
check(["Basic", "Pro", "Session", "切换 Session", "Session 切换", "Basic 版", "Python"].allSatisfy {
    OnDevice.hints([], chinese: true).contains($0) && mixedPhrases.contains($0)
}, "mixed speech phrases are available during preparation and in the local model")
check(!DeveloperVocabulary.phrases(for: Locale(identifier: "en-US"), prioritizing: []).contains("切换 Session") &&
      !OnDevice.hints([], chinese: false).contains("Basic 版"), "English dictation skips Mandarin prompts")
let englishVocabulary = DeveloperVocabulary.english
let chineseVocabulary = DeveloperVocabulary.chinese
for words in [englishVocabulary, chineseVocabulary] {
    check(words.count >= 300 && Set(words.map { $0.lowercased() }).count == words.count &&
          words.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
          "at least 300 distinct built-in phrases per language")
}
for (id, words) in [("en-US", englishVocabulary), ("zh-CN", chineseVocabulary)] {
    let phrases = DeveloperVocabulary.phrases(for: Locale(identifier: id), prioritizing: ["ExampleKit", "GitHub"])
    check(phrases.first == "ExampleKit" && Set(words).isSubset(of: Set(phrases)) &&
          phrases.filter { $0 == "GitHub" }.count == 1, "compile all phrases including those beyond the hint budget")
    let hints = OnDevice.hints(["ExampleKit"], chinese: id == "zh-CN")
    check(hints.count <= 100 && hints.first == "ExampleKit" && hints.contains("Codex"), "bounded hints keep personal terms first")
}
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
                audio: historyAudio)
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
history.setRetry("new\nresult", for: failedClip)
check(history.entries.first?.retry?.text == "new result" &&
      history.entries.first?.draft == nil, "retry stays separate and safe for single-line insertion")
let recentClip = addClip(4)
history.setRetry("alternative", for: recentClip)
check(history.entries.first?.draft == "draft 4" && history.entries.first?.retry?.text == "alternative" &&
      history.entries[1].retry?.text == "new result", "compare by recording ID without changing either draft")
history.clearAudio(for: recentClip)
check(history.entries.first?.audio == nil && history.entries[1].audio != nil,
      "clear the current recording without deleting other recordings")
history.remove(failedClip)
history.setRetry("late", for: failedClip)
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

check(Draft.formatted("我今天做了一个interview。") == "我今天做了一个 interview。",
      "space English before Chinese punctuation without enabling corrections")
check(Draft.formatted("用V0.4版本测试V8发动机和0.4.3 Pro版") == "用 V0.4 版本测试 V8 发动机和 0.4.3 Pro 版",
      "keep versions and alphanumeric names together")
check(Draft.formatted("请用Codex CLI检查API_KEY和C++代码") == "请用 Codex CLI 检查 API_KEY 和 C++ 代码",
      "format English names and identifiers on both sides of Chinese")
check(Draft.formatted("今天有3个 API, 已经  OK了!") == "今天有3个 API, 已经  OK 了!",
      "preserve quantities, existing spaces and punctuation")
check(Draft.formatted(" \n") == nil, "ignore empty formatted speech")
check(Draft.formatted("用deep sick检查方向剑") == "用 deep sick 检查方向剑",
      "Basic adds spacing without applying dictionary replacements")

let supported = Set(["zh-CN", "en-GB", "en-US", "fr-FR"].map { Locale(identifier: $0) })
check(OnDevice.match("zh-Hans-CN", supported: supported)?.identifier == "zh-CN",
      "match the Mac's simplified Chinese preference to mainland Mandarin")
check(OnDevice.match("en-GB", supported: supported)?.identifier == "en-GB" &&
      OnDevice.match("fr", supported: supported)?.identifier == "fr-FR",
      "match the preferred language and region rather than hardcoding Mandarin")
check(OnDevice.match("es-ES", supported: supported) == nil, "never substitute an unrelated language")
let localRequest = OnDevice.request(locale: Locale(identifier: "en-US"), terms: [], model: nil)
check(localRequest.requiresOnDeviceRecognition && localRequest.customizedLanguageModel == nil &&
      localRequest.contextualStrings.contains("GitHub") && localRequest.contextualStrings.contains("Claude Code"),
      "Basic keeps developer hints and requires on-device recognition even without a compiled model")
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
let buttonURL = URL(fileURLWithPath: ".build/button-test-\(UUID().uuidString)/buttons.json")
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
check(OnDevice.developerTerms.contains("Claude Code") && OnDevice.developerTerms.contains("GitHub") &&
      OnDevice.context.starts(with: OnDevice.developerTerms), "developer hints in local recognition")
check(OnDevice.context.contains("方向键") && OnDevice.context.contains("方向下键"), "remote terms in Chinese speech context")

final class NavigationTestTarget: SessionTarget {
    var focused = true
    var taps: [Terminal.Edit] = []
    var navigationSucceeded = true
    var switches: [RemoteDirection] = []
    func stillFocused() -> Bool { focused }
    func send(_ edit: Terminal.Edit) { taps.append(edit) }
    func navigate(_ direction: RemoteDirection) -> Bool {
        switches.append(direction)
        return navigationSucceeded
    }
}

do {
    for limit in [0, 1, 3, 16, 17, 20] {
        let draft = "编译🧑‍💻abcdefghijklmnopq"
        var typed = ""
        let delivered = Terminal.deliverDraft(draft, stillFocused: { typed.count < limit }) {
            typed.append($0)
            return true
        }
        check(typed == String(draft.prefix(limit)) && delivered == (limit >= draft.count),
              "stop before the next character when a same-process pane changes after \(limit) characters")
    }
}

do {
    for scenario in ["send", "focus", "cancel", "interrupted"] {
        var typed = [String]()
        var keys = [Terminal.Edit]()
        var focused = true
        var result: Bool?
        let start = ProcessInfo.processInfo.systemUptime
        let work = Task { @MainActor in
            result = await Terminal.deliverPhoneDraft("检查 GitHub\n再编译", stillFocused: { focused }, typeLine: {
                typed.append($0)
                return scenario != "interrupted"
            }, post: {
                keys.append($0)
                return true
            })
        }
        while typed.isEmpty && ProcessInfo.processInfo.systemUptime - start < 1 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        check(!typed.isEmpty && !keys.contains(.submit), "phone OK separates typing from Return (\(scenario))")
        if scenario == "focus" { focused = false }
        if scenario == "cancel" { work.cancel() }
        while result == nil && ProcessInfo.processInfo.systemUptime - start < 2 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        if scenario == "send" {
            check(result == true && typed == ["检查 GitHub", "再编译"] && keys == [.newline, .submit] &&
                  ProcessInfo.processInfo.systemUptime - start >= 0.2, "phone OK submits once after the paste window")
        } else {
            check(result == false && !keys.contains(.submit), "suppress pending Return on \(scenario)")
        }
    }
}

do {
    let pane = NavigationTestTarget()
    let draft = DraftFocus(pid: nil, stillFocused: pane.stillFocused)
    draft.checkFocus()
    check(draft.valid, "keep the draft bound while focus is unchanged")
    pane.focused = false
    let deadline = Date(timeIntervalSinceNow: 1)
    while draft.valid && Date() < deadline {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }
    pane.focused = true
    draft.checkFocus()
    check(!draft.valid, "returning to a pane cannot rearm a pending draft")
    let next = DraftFocus(pid: nil, stillFocused: pane.stillFocused)
    check(next.valid, "the next recording gets its own destination")
    next.invalidate()
    check(!next.valid, "a focus event cancels insertion even between focus checks")
}

do {
    let iterm = "com.googlecode.iterm2"
    check(SessionNavigation.delay(bundleID: iterm, preference: nil) == 600 &&
          SessionNavigation.delay(bundleID: iterm + "-nightly", preference: 2000) == 2000 &&
          SessionNavigation.delay(bundleID: iterm, preference: -1) == 600, "iTerm2 hold defaults and overrides")
    check(SessionNavigation.delay(bundleID: iterm, preference: 600) == 600 &&
          SessionNavigation.delay(bundleID: "com.apple.Terminal", preference: 600) == 0 &&
          SessionNavigation.delay(bundleID: iterm, preference: 0) == 0, "both editions support iTerm2, other apps and Off keep native arrows")
    let pads: [(RemoteProfile, [UInt64])] = [
        (.xiaomi, [0x7_0000_0050, 0x7_0000_004F, 0x7_0000_0052, 0x7_0000_0051]),
        (.chromecast, [0xC_0000_0044, 0xC_0000_0045, 0xC_0000_0042, 0xC_0000_0043])
    ]
    check(RemoteDirection.allCases.map(\.menuID) == ["Select Previous Tab", "Select Next Tab", "Previous Pane", "Next Pane"],
          "direction pad navigates tabs horizontally and panes vertically")
    for (profile, keys) in pads {
        let pad = SessionNavigation.sources(profile: profile, current: [:], owned: [:])
        check(keys.compactMap { pad[$0] } == [.left, .right, .up, .down], "physical direction codes for \(profile)")
        let conflict = [keys[0]: UInt64(123)]
        check(SessionNavigation.sources(profile: profile, current: conflict, owned: [:]).isEmpty &&
              SessionNavigation.sources(profile: profile, current: conflict, owned: conflict) == pad,
              "respect other apps' mappings and allow changes to our own")
        let target = NavigationTestTarget()
        let nav = SessionNavigation { target }
        var draftTarget: NavigationTestTarget? = target
        nav.onSwitch = { draftTarget = nil }
        nav.configure(pad, delay: 600)
        for key in keys {
            nav.input(key, down: true)
            nav.input(key, down: true)
            nav.input(key, down: false)
            nav.input(key, down: false)
        }
        check(target.taps == [.left, .right, .up, .down] && target.switches.isEmpty && draftTarget != nil,
              "one cursor movement on release per tap")
        target.taps = []
        nav.input(keys[1], down: true)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        check(target.taps.isEmpty && target.switches.isEmpty, "no premature arrow or switch")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
        check(target.switches == [.right] && draftTarget == nil, "hold switches before release and invalidates dictation destination")
        nav.input(keys[1], down: true)
        nav.input(keys[1], down: false)
        check(target.taps.isEmpty && target.switches == [.right], "repeat and release after a hold do nothing")
        nav.configure(pad, delay: 40)
        nav.input(keys[0], down: true)
        Thread.sleep(forTimeInterval: 0.06)
        nav.input(keys[0], down: false)
        check(target.switches == [.right, .left] && draftTarget == nil, "delayed timer and return to original pane keep draft local")
        nav.input(keys[2], down: true)
        nav.configure()
        nav.input(keys[2], down: false)
        nav.configure(pad, delay: 40)
        nav.input(keys[3], down: true)
        target.focused = false
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        nav.input(keys[3], down: false)
        check(target.switches == [.right, .left] && target.taps.isEmpty, "disconnect and lost focus cancel pending holds")
        target.focused = true
        let center: UInt64 = profile == .xiaomi ? 0x7_0000_0028 : 0xC_0000_0041
        check(!nav.input(center, down: true) && !nav.input(center, down: false), "direction navigation leaves native OK alone")
        for key in keys.suffix(2) {
            nav.input(key, down: true)
            Thread.sleep(forTimeInterval: 0.06)
            nav.input(key, down: false)
        }
        check(target.switches == [.right, .left, .up, .down] && target.taps.isEmpty, "holds navigate both panes without cursor input")
        draftTarget = target
        target.navigationSucceeded = false
        nav.input(keys[3], down: true)
        Thread.sleep(forTimeInterval: 0.06)
        nav.input(keys[3], down: false)
        check(draftTarget == nil && target.switches.count == 5,
              "a navigation request with an uncertain result keeps the draft local")
        target.navigationSucceeded = true
    }
}

do {
    var link = PhoneInput()
    link.approve()
    let pcm = Data(repeating: 1, count: 3200)
    func hold() -> UUID {
        precondition(link.start() && link.append(pcm))
        return link.finish()!.id
    }
    let first = hold()
    check(link.review("A🐞B", id: first), "dictate the first part of a phone draft")
    link.edit("left")
    link.edit("newline")
    let cancelled = hold()
    check(!link.reviewing && link.takeDraft() == nil &&
          !link.replaceDraft("stale", cursorUTF16: 0, id: first), "lock unsent text during recognition")
    link.cancelCapture()
    check(link.reviewing && link.text == "A🐞\nB" && link.cursor == 3 &&
          !link.review("late", id: cancelled), "cancel only this hold, including late results")
    let oversized = hold()
    check(!link.review(String(repeating: "x", count: 8192), id: oversized), "limit the combined draft")
    link.cancelCapture()
    let next = hold()
    check(link.review("继续", id: next) && link.cursor == 5 &&
          !link.replaceDraft("old", cursorUTF16: 0, id: first), "insert at the saved cursor and retire stale edits")
    let third = hold()
    check(link.review("测试", id: third) && link.takeDraft() == "A🐞\n继续测试B" &&
          link.takeDraft() == nil, "OK consumes all dictated segments once")
    let fresh = hold()
    check(link.review("new", id: fresh) && link.text == "new", "start fresh after submission")
}

do {
    var link = PhoneInput()
    let audio = Data(repeating: 1, count: 3200)
    check(!link.replaceDraft("x", cursorUTF16: 1, id: UUID()), "ignore unpaired keyboard input")
    link.approve()
    check(link.start() && link.append(audio), "start keyboard review fixture")
    let id = link.finish()!.id
    check(!link.replaceDraft("x", cursorUTF16: 1, id: id) && link.review("原文", id: id), "require a recognized draft before editing")
    let revised = "修🐞\nGitHub: OK"
    check(!link.replaceDraft(revised, cursorUTF16: 3, id: UUID()), "reject an edit for a different recording")
    check(!link.replaceDraft(revised, cursorUTF16: 2, id: id) &&
          !link.replaceDraft("e\u{301}", cursorUTF16: 1, id: id), "require a complete grapheme at the keyboard cursor")
    for bad in ["x\r", "x\u{1B}[A", "x\t", "x\u{0085}", "x\u{2028}", String(repeating: "键", count: 2731)] {
        check(!link.replaceDraft(bad, cursorUTF16: 0, id: id) && link.text == "原文", "reject control characters or oversized edits without replacing text")
    }
    check(link.replaceDraft("", cursorUTF16: 0, id: id) && link.takeDraft() == nil, "empty edits cannot submit")
    check(link.replaceDraft(revised, cursorUTF16: 3, id: id) && link.cursor == 2, "map the native UTF-16 cursor to Swift characters")
    link.edit("delete")
    check(link.takeDraft() == "修\nGitHub: OK" && !link.replaceDraft("again", cursorUTF16: 5, id: id),
          "remote keys continue at the edited cursor and consumed drafts stay closed")
}

// Phone input must stay inert before Mac approval and after cancellation.
do {
    var link = PhoneInput()
    let audio = Data(repeating: 1, count: 3200)
    check(!link.start() && !link.append(audio) && link.takeDraft() == nil, "unpaired phone cannot dictate or send")
    link.approve()
    check(link.start() && !link.start(), "accept exactly one phone recording")
    check(link.append(audio), "receive 16 kHz PCM")
    let capture = link.finish()
    check(capture?.pcm == audio && link.finish() == nil && !link.start(), "release submits one recognition job")
    link.disconnect()
    link.approve()
    check(!link.review("old", id: capture!.id) && link.takeDraft() == nil, "a replacement phone never sees a late draft")
    check(link.start() && !link.append(Data([1])) && link.finish() == nil, "reject partial PCM samples")
    check(link.start() && !link.append(Data(count: 60 * 32000 + 2)) && link.finish() == nil, "cap phone recordings at one minute")
    check(link.start() && link.append(audio), "retry after a rejected frame")
    let second = link.finish()!
    check(link.review("修复🐞", id: second.id) && !link.review("replayed", id: second.id), "bind draft to its original recording")
    link.edit("left")
    link.edit("delete")
    link.edit("space")
    check(link.text == "修 🐞" && link.cursor == 2, "edit by grapheme without arbitrary text injection")
    check(link.takeDraft() == "修 🐞" && link.takeDraft() == nil, "OK consumes exactly one reviewed phone draft")
    check(link.start() && link.append(audio), "start a new phone draft")
    link.cancel()
    check(link.finish() == nil && link.takeDraft() == nil, "a cancelled hold never submits audio or text")
}
