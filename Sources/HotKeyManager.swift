import Carbon
import CoreGraphics
import Foundation

enum HotKeyEvent: Equatable, Sendable {
    case windowAction(WindowAction)
    case switcher(backward: Bool, includeHidden: Bool, modifier: SwitcherModifier)
}

final class HotKeyManager {
    private static let signature: OSType = 0x534E464C // "SNFL"

    var onTrigger: ((HotKeyEvent) -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var idToEvent: [UInt32: HotKeyEvent] = [:]
    private var nextHotKeyID: UInt32 = 1
    private var isSuspended = false

    private var cmdTabEventTap: CFMachPort?
    private var cmdTabRunLoopSource: CFRunLoopSource?
    private var cmdTabIncludeHidden = false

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
            registerSwitcher(modifier: settings.switcherModifier, includeHidden: false)
            if settings.allWindowsModifier != settings.switcherModifier {
                registerSwitcher(modifier: settings.allWindowsModifier, includeHidden: true)
            }
        }

        return failures
    }

    private func registerSwitcher(modifier: SwitcherModifier, includeHidden: Bool) {
        switch modifier {
        case .option, .control:
            let mod = modifier.carbonModifier
            let forward = KeyCombo(keyCode: UInt32(kVK_Tab), carbonModifiers: mod)
            let backward = KeyCombo(keyCode: UInt32(kVK_Tab), carbonModifiers: mod | UInt32(shiftKey))
            _ = register(
                combo: forward,
                event: .switcher(backward: false, includeHidden: includeHidden, modifier: modifier)
            )
            _ = register(
                combo: backward,
                event: .switcher(backward: true, includeHidden: includeHidden, modifier: modifier)
            )
        case .command:
            cmdTabIncludeHidden = includeHidden
            installCommandTabTap()
        }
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
        removeCommandTabTap()
    }

    private func installCommandTabTap() {
        removeCommandTabTap()
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, userData in
            guard let userData else { return Unmanaged.passUnretained(event) }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = manager.cmdTabEventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            guard !manager.isSuspended, type == .keyDown else {
                return Unmanaged.passUnretained(event)
            }

            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            guard keyCode == Int64(kVK_Tab) else {
                return Unmanaged.passUnretained(event)
            }

            let flags = event.flags
            let hasCmd = flags.contains(.maskCommand)
            let hasOpt = flags.contains(.maskAlternate)
            let hasCtrl = flags.contains(.maskControl)
            guard hasCmd && !hasOpt && !hasCtrl else {
                return Unmanaged.passUnretained(event)
            }

            let isBackward = flags.contains(.maskShift)
            let includeHidden = manager.cmdTabIncludeHidden
            DispatchQueue.main.async { [weak manager] in
                manager?.onTrigger?(.switcher(backward: isBackward, includeHidden: includeHidden, modifier: .command))
            }
            return nil
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        cmdTabEventTap = tap
        cmdTabRunLoopSource = source
    }

    private func removeCommandTabTap() {
        if let source = cmdTabRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            cmdTabRunLoopSource = nil
        }
        if let tap = cmdTabEventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            cmdTabEventTap = nil
        }
    }
}
