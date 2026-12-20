// Device-scoped key mapping based on taliove/MiVibe.
// Copyright (c) 2026 taliove. MIT license, see MiVibe-LICENSE.
// https://github.com/taliove/MiVibe/blob/adc31b3e5d4c2292868a6dfbba4b4c8ac40926df/Sources/MiVibeCore/Remote/RemoteKeyRemapper.swift
import Foundation
import IOKit.hid
import IOKit.hidsystem

/// Xiaomi sends F5 with voice and Return with OK. Chromecast OK sends Consumer Menu Pick.
final class VoiceKey {
    static let silent: UInt64 = 0x7_0000_0000
    static let f5 = silent | 0x3E
    // USB HID Usage Tables, Consumer page 0x0C. Leave Play/Pause, volume and voice alone.
    static func chromecastKeys(buttons: ButtonSettings, listening: Bool) -> Mapping {
        var keys: Mapping = [
            0xC_0000_0041: silent | 0x28, // Menu Pick -> Return
            0xC_0000_0042: silent | 0x52, 0xC_0000_0043: silent | 0x51, // Up, Down
            0xC_0000_0044: silent | 0x50, 0xC_0000_0045: silent | 0x4F  // Left, Right
        ]
        for (button, usage) in RemoteButton.chromecast {
            let source = 0xC_0000_0000 | UInt64(usage)
            switch buttons[button] {
            case .native: break
            case .newline: if listening { keys[source] = silent }
            case .space: keys[source] = silent | 0x2C
            case .backspace: keys[source] = silent | 0x2A
            case .up: keys[source] = silent | 0x52
            case .down: keys[source] = silent | 0x51
            case .left: keys[source] = silent | 0x50
            case .right: keys[source] = silent | 0x4F
            }
        }
        return keys
    }
    private var activeProfile: RemoteProfile?
    private var client: IOHIDEventSystemClient?
    private let copyServices: (IOHIDEventSystemClient) -> [IOHIDServiceClient]?
    private let property = kIOHIDUserKeyUsageMapKey as CFString
    private let source = kIOHIDKeyboardModifierMappingSrcKey
    private let destination = kIOHIDKeyboardModifierMappingDstKey
    private let listener = EditListener()
    var navigation: SessionNavigation { listener.navigation }
    var navigationDelay = 0

    func needsChromecastListener(_ buttons: ButtonSettings) -> Bool {
        navigationDelay > 0 || buttons.chromecastNeedsListener
    }

    private var changed: [(service: IOHIDServiceClient, owned: Mapping)] = []
    typealias Mapping = [UInt64: UInt64]
    private(set) var listening = false
    private(set) var shortcutsReady = false

    init(copyServices: @escaping (IOHIDEventSystemClient) -> [IOHIDServiceClient]? = {
        IOHIDEventSystemClientCopyServices($0) as? [IOHIDServiceClient]
    }) {
        self.copyServices = copyServices
    }

    static func needsInputAccess(trusted: Bool, listening: Bool, access: IOHIDAccessType) -> Bool {
        trusted && !listening && access != kIOHIDAccessTypeGranted
    }

    static func shortcuts(buttons: ButtonSettings, inTerminal: Bool, listening: Bool) -> Mapping {
        guard inTerminal else { return [:] }
        var result: Mapping = [:]
        for button in RemoteButton.allCases where buttons[button] != .native {
            let source = silent | UInt64(button.usage)
            if let arrow = buttons.directArrow(for: button) {
                result[source] = silent | arrow
            } else if listening {
                // Raw Back (0xF1) reaches the listener but direct remapping failed on RC001.
                result[source] = silent
            }
        }
        return result
    }

    /// Restore only entries we actually wrote, retaining edits made by other apps.
    static func merge(current: Mapping, owned: Mapping, requested: Mapping) -> (mapping: Mapping, owned: Mapping) {
        var mapping = current
        for (key, value) in owned where current[key] == value {
            mapping.removeValue(forKey: key)
        }
        let additions = requested.filter { mapping[$0.key] == nil }
        mapping.merge(additions) { old, _ in old }
        return (mapping, additions)
    }

    private func mappings(_ service: IOHIDServiceClient) -> [UInt64: UInt64]? {
        guard let raw = IOHIDServiceClientCopyProperty(service, property) else { return [:] }
        guard let entries = raw as? [[String: NSNumber]] else { return nil }
        var result: [UInt64: UInt64] = [:]
        for entry in entries {
            guard let src = entry[source], let dst = entry[destination],
                  result[src.uint64Value] == nil else { return nil }
            result[src.uint64Value] = dst.uint64Value
        }
        return result
    }

    private func write(_ map: [UInt64: UInt64], to service: IOHIDServiceClient) -> Bool {
        let array = map.map { [source: NSNumber(value: $0.key), destination: NSNumber(value: $0.value)] }
        return IOHIDServiceClientSetProperty(service, property, array as CFArray)
    }

    static func matchesChromecast(product: String?, page: Int?, usage: Int?) -> Bool {
        product == RemoteProfile.chromecastName && page == 0x0C && usage == 1
    }

    private func apply(_ requested: Mapping, to service: IOHIDServiceClient, inTerminal: Bool) -> (actual: Mapping, ready: Bool)? {
        guard let current = mappings(service) else { return nil }
        let index = changed.firstIndex { CFEqual($0.service, service) }
        let owned = index.map { changed[$0].owned } ?? [:]
        var requested = requested
        let profile = activeProfile ?? .generic
        let directions = inTerminal && listening && navigationDelay > 0
            ? SessionNavigation.sources(profile: profile, current: current, owned: owned) : [:]
        for key in directions.keys { requested[key] = Self.silent }
        let next = Self.merge(current: current, owned: owned, requested: requested)
        guard next.mapping == current || write(next.mapping, to: service) else { return nil }
        if let index { changed.remove(at: index) }
        if !next.owned.isEmpty { changed.append((service, next.owned)) }
        guard let actual = mappings(service), actual == next.mapping else { return nil }
        navigation.configure(directions, delay: navigationDelay)
        let ready = requested.allSatisfy { $0.key == Self.f5 || actual[$0.key] == $0.value }
        return (actual, ready)
    }

    private func matches(_ service: IOHIDServiceClient, profile: RemoteProfile) -> Bool {
        func property(_ key: String) -> Any? { IOHIDServiceClientCopyProperty(service, key as CFString) }
        if let keyboard = profile.keyboard {
            return property(kIOHIDVendorIDKey) as? Int == keyboard.vendor &&
                property(kIOHIDProductIDKey) as? Int == keyboard.product
        }
        return profile == .chromecast && Self.matchesChromecast(
            product: property(kIOHIDProductKey) as? String,
            page: property(kIOHIDPrimaryUsagePageKey) as? Int,
            usage: property(kIOHIDPrimaryUsageKey) as? Int)
    }

    private func startListener(for profile: RemoteProfile) -> Bool {
        if let keyboard = profile.keyboard { return listener.start(keyboard: keyboard) }
        return profile == .chromecast && listener.startChromecast()
    }

    /// Enter test mode only after verifying that the entire mapped set is silent.
    func startTest(profile: RemoteProfile, receive: @escaping (RemoteKey, Bool) -> Void) -> Bool {
        restore()
        guard profile != .generic,
              IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else { return false }
        client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        activeProfile = profile
        let services = (client.flatMap(copyServices) ?? []).filter { matches($0, profile: profile) }
        let inputs = profile.testInputs
        let silent = inputs.mapValues { _ in Self.silent }
        guard services.count == 1, let service = services.first,
              let current = mappings(service), current.keys.allSatisfy({ inputs[$0] == nil }),
              startListener(for: profile),
              let result = apply(silent, to: service, inTerminal: false),
              silent.allSatisfy({ result.actual[$0.key] == $0.value }) else {
            restore()
            return false
        }
        listener.onTestInput = { source, down in
            if let key = inputs[source] { receive(key, down) }
        }
        return true
    }

    func prepare(profile: RemoteProfile, buttons: ButtonSettings, inTerminal: Bool, trusted: Bool) -> Bool {
        if profile == .generic || (profile == .chromecast && (!inTerminal || !trusted)) {
            restore()
            return profile == .chromecast && !inTerminal
        }
        // Bluetooth audio can stay connected while the keyboard service disappears.
        // Service references and mapping ownership belong to the same HID client.
        if client == nil || activeProfile != profile {
            restore()
            activeProfile = profile
            client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        }
        let services = client.flatMap(copyServices) ?? []
        if profile == .chromecast {
            let devices = services.filter { matches($0, profile: profile) }
            guard devices.count == 1, let service = devices.first else {
                restore()
                return false
            }
            let needsListener = needsChromecastListener(buttons)
            if !needsListener { listener.stop() }
            listening = needsListener && listener.startChromecast()
            let requested = Self.chromecastKeys(buttons: buttons, listening: listening)
            guard let (actual, ready) = apply(requested, to: service, inTerminal: inTerminal),
                  actual[0xC_0000_0041] == Self.silent | 0x28 else {
                restore()
                return false
            }
            var active = buttons
            for (button, usage) in RemoteButton.chromecast where actual[0xC_0000_0000 | UInt64(usage)] != Self.silent {
                active[button] = .native
            }
            listener.press.buttons = listening ? active : nil
            shortcutsReady = true
            return (!needsListener || listening) && ready
        }
        guard let keyboard = profile.keyboard else { return false }
        if !trusted { listener.stop() }
        listening = trusted && listener.start(keyboard: keyboard)
        let shortcuts = Self.shortcuts(buttons: buttons, inTerminal: inTerminal, listening: listening)
        var requested = shortcuts
        requested[Self.f5] = Self.silent
        var voiceReady = false
        var mapped = false
        var verified = false
        for service in services {
            guard matches(service, profile: profile),
                  let (actual, ready) = apply(requested, to: service, inTerminal: inTerminal) else { continue }
            verified = true
            if actual[Self.f5] == Self.silent { voiceReady = true }
            if ready { mapped = true }
        }
        shortcutsReady = mapped && listening
        listener.press.buttons = inTerminal && shortcutsReady ? buttons : nil
        // A conflict with a user mapping is not a stale connection.
        if !verified {
            navigation.configure()
            client = nil
        }
        return voiceReady
    }

    func restore() {
        listener.stop()
        listening = false
        shortcutsReady = false
        for (service, owned) in changed {
            guard let current = mappings(service) else { continue }
            let next = Self.merge(current: current, owned: owned, requested: [:])
            if current != next.mapping { _ = write(next.mapping, to: service) }
        }
        changed.removeAll()
        client = nil
        activeProfile = nil
    }
}
