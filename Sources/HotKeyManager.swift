import Carbon
import Foundation

enum HotKeyEvent: Equatable, Sendable {
    case windowAction(WindowAction)
    case switcherForward
    case switcherBackward
}

final class HotKeyManager {
    private static let signature: OSType = 0x534E464C // "SNFL"

    var onTrigger: ((HotKeyEvent) -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var idToEvent: [UInt32: HotKeyEvent] = [:]
    private var nextHotKeyID: UInt32 = 1
    private var isSuspended = false

    init() {
        installHandler()
    }

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == HotKeyManager.signature else {
                return noErr
            }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            manager.handleHotKey(id: hotKeyID.id)
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    private func handleHotKey(id: UInt32) {
        guard !isSuspended, let event = idToEvent[id] else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onTrigger?(event)
        }
    }

    @discardableResult
    func registerAll(settings: AppSettings) -> [WindowAction: OSStatus] {
        unregisterAll()
        isSuspended = false

        var failures: [WindowAction: OSStatus] = [:]

        if settings.hotkeysEnabled {
            for action in WindowAction.allCases {
                guard let combo = settings.combo(for: action), combo.isValidGlobalShortcut else {
                    continue
                }
                let status = register(combo: combo, event: .windowAction(action))
                if status != noErr {
                    failures[action] = status
                }
            }
        }

        if settings.switcherEnabled {
            let optTab = KeyCombo(keyCode: UInt32(kVK_Tab), carbonModifiers: UInt32(optionKey))
            let optShiftTab = KeyCombo(
                keyCode: UInt32(kVK_Tab),
                carbonModifiers: UInt32(optionKey | shiftKey)
            )
            _ = register(combo: optTab, event: .switcherForward)
            _ = register(combo: optShiftTab, event: .switcherBackward)
        }

        return failures
    }

    func suspendAll() {
        isSuspended = true
        unregisterAll()
    }

    func resumeAll(with settings: AppSettings) {
        isSuspended = false
        _ = registerAll(settings: settings)
    }

    func canRegister(_ combo: KeyCombo) -> Bool {
        guard combo.isValidGlobalShortcut else { return false }
        let probeID = EventHotKeyID(signature: Self.signature, id: UInt32.max)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            probeID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if let ref {
            UnregisterEventHotKey(ref)
        }
        return status == noErr
    }

    private func register(combo: KeyCombo, event: HotKeyEvent) -> OSStatus {
        let id = nextHotKeyID
        nextHotKeyID &+= 1
        if nextHotKeyID == 0 { nextHotKeyID = 1 }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs[id] = ref
            idToEvent[id] = event
        }
        return status
    }

    private func unregisterAll() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        idToEvent.removeAll()
    }
}
