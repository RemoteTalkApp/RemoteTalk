import Foundation
import IOKit.hid

enum RemoteButton: String, CaseIterable {
    case home, menu, back, tv, volumeUp, volumeDown

    // Consumer page on the Chromecast Voice Remote. Mute shares Xiaomi's Menu setting.
    static let chromecast: [RemoteButton: UInt32] = [.home: 0x223, .back: 0x224, .menu: 0xE2]

    // Xiaomi button codes verified against taliove/MiVibe (MIT, see MiVibe-LICENSE).
    // https://github.com/taliove/MiVibe/blob/adc31b3e5d4c2292868a6dfbba4b4c8ac40926df/Sources/MiVibeCore/Core/RemoteButton.swift
    var usage: UInt32 {
        switch self {
        case .home: return 0x4A
        case .menu: return 0x65
        case .back: return 0xF1
        case .tv: return 0x35
        case .volumeUp: return 0x80
        case .volumeDown: return 0x81
        }
    }

    func label(in language: InterfaceLanguage, compact: Bool = false, chromecast: Bool = false) -> String {
        if chromecast && self == .menu { return language.text("静音", "Mute") }
        switch self {
        case .home: return compact ? "Home" : language.text("Home (小房子)", "Home")
        case .menu: return language.text(compact ? "菜单" : "菜单 (三横线)", "Menu")
        case .back: return language.text("返回", "Back")
        case .tv: return language.text("电视", "TV")
        case .volumeUp: return language.text("音量 +", "Volume +")
        case .volumeDown: return language.text("音量 -", "Volume -")
        }
    }
}

struct EditPress {
    private var held = Set<UInt32>()
    var buttons: ButtonSettings? {
        didSet { if oldValue != buttons { held.removeAll() } }
    }

    mutating func handle(usage: UInt32, down: Bool) -> Terminal.Edit? {
        guard let buttons else { return nil }
        guard down else { held.remove(usage); return nil }
        guard let button = RemoteButton.allCases.first(where: { $0.usage == usage }),
              buttons.directArrow(for: button) == nil, let edit = buttons[button].edit else { return nil }
        return held.insert(usage).inserted ? edit : nil
    }

    mutating func chromecast(usage: UInt32, down: Bool) -> Terminal.Edit? {
        guard let buttons, let button = RemoteButton.chromecast.first(where: { $0.value == usage })?.key,
              buttons[button] == .newline else { return nil }
        guard down else { held.remove(usage); return nil }
        return held.insert(usage).inserted ? .newline : nil
    }
}

/// Only listen to hardware matched by the active editing profile.
final class EditListener {
    private var manager: IOHIDManager?
    private var castDevice: IOHIDDevice?
    var press = EditPress()
    let navigation = SessionNavigation()
    var onTestInput: ((UInt64, Bool) -> Void)?

    // Consume even unrecognized inputs during a test. Never dispatch terminal actions.
    func handle(_ source: UInt64, down: Bool) {
        if let onTestInput { onTestInput(source, down); return }
        if navigation.input(source, down: down) { return }
        let usage = UInt32(truncatingIfNeeded: source)
        let edit = source >> 32 == 0x0C
            ? press.chromecast(usage: usage, down: down)
            : press.handle(usage: usage, down: down)
        if let edit { Terminal.focused()?.send(edit) }
    }

    func startChromecast() -> Bool {
        guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else {
            stop()
            return false
        }
        if castDevice != nil { return true }
        // The selected remote outlives the temporary discovery manager.
        let hid = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDManagerOptions.independentDevices.rawValue)
        IOHIDManagerSetDeviceMatching(hid, [kIOHIDPrimaryUsagePageKey: 12, kIOHIDPrimaryUsageKey: 1] as CFDictionary)
        let devices = (IOHIDManagerCopyDevices(hid) as? Set<IOHIDDevice> ?? []).filter {
            VoiceKey.matchesChromecast(
                product: IOHIDDeviceGetProperty($0, kIOHIDProductKey as CFString) as? String,
                page: IOHIDDeviceGetProperty($0, kIOHIDPrimaryUsagePageKey as CFString) as? Int,
                usage: IOHIDDeviceGetProperty($0, kIOHIDPrimaryUsageKey as CFString) as? Int)
        }
        guard devices.count == 1, let device = devices.first,
              IOHIDDeviceOpen(device, 0) == kIOReturnSuccess else { return false }
        IOHIDDeviceRegisterInputValueCallback(device, { context, status, _, value in
            guard status == kIOReturnSuccess, let context else { return }
            let element = IOHIDValueGetElement(value)
            guard IOHIDElementGetUsagePage(element) == 0x0C else { return }
            let listener = Unmanaged<EditListener>.fromOpaque(context).takeUnretainedValue()
            listener.handle(0xC_0000_0000 | UInt64(IOHIDElementGetUsage(element)), down: IOHIDValueGetIntegerValue(value) != 0)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        castDevice = device
        return true
    }

    func start(keyboard: RemoteProfile.Keyboard) -> Bool {
        if manager != nil { return true }
        let hid = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(hid, [
            kIOHIDVendorIDKey: keyboard.vendor, kIOHIDProductIDKey: keyboard.product
        ] as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(hid, { context, status, _, value in
            guard status == kIOReturnSuccess, let context else { return }
            let listener = Unmanaged<EditListener>.fromOpaque(context).takeUnretainedValue()
            let element = IOHIDValueGetElement(value)
            guard IOHIDElementGetUsagePage(element) == 0x07 else { return }
            let usage = IOHIDElementGetUsage(element)
            listener.handle(VoiceKey.silent | UInt64(usage), down: IOHIDValueGetIntegerValue(value) != 0)
        }, context)
        IOHIDManagerScheduleWithRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        guard IOHIDManagerOpen(hid, 0) == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(hid, 0)
            return false
        }
        manager = hid
        return true
    }

    func stop() {
        onTestInput = nil
        navigation.configure()
        press.buttons = nil
        if let device = castDevice {
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(device, 0)
            castDevice = nil
        }
        guard let hid = manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(hid, 0)
        manager = nil
    }
}
