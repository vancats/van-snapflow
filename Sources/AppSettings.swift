import Foundation

struct AppSettings: Codable, Equatable, Sendable {
    var hotkeysEnabled: Bool
    var switcherEnabled: Bool
    var switcherModifier: SwitcherModifier
    var allWindowsModifier: SwitcherModifier
    var switcherScale: Double
    var showMenuBarIcon: Bool
    var autoCheckUpdates: Bool
    var updateRepo: String
    var shortcuts: [String: KeyCombo]

    static let defaultSettings = AppSettings(
        hotkeysEnabled: true,
        switcherEnabled: true,
        switcherModifier: .command,
        allWindowsModifier: .option,
        switcherScale: 1.0,
        showMenuBarIcon: true,
        autoCheckUpdates: true,
        updateRepo: "vancats/van-snapflow",
        shortcuts: defaultShortcutMap()
    )

    static func defaultShortcutMap() -> [String: KeyCombo] {
        var map: [String: KeyCombo] = [:]
        for action in WindowAction.allCases {
            map[action.rawValue] = action.defaultKeyCombo
        }
        return map
    }

    init(
        hotkeysEnabled: Bool = true,
        switcherEnabled: Bool = true,
        switcherModifier: SwitcherModifier = .command,
        allWindowsModifier: SwitcherModifier = .option,
        switcherScale: Double = 1.0,
        showMenuBarIcon: Bool = true,
        autoCheckUpdates: Bool = true,
        updateRepo: String = "vancats/van-snapflow",
        shortcuts: [String: KeyCombo] = AppSettings.defaultShortcutMap()
    ) {
        self.hotkeysEnabled = hotkeysEnabled
        self.switcherEnabled = switcherEnabled
        self.switcherModifier = switcherModifier
        self.allWindowsModifier = allWindowsModifier == switcherModifier
            ? (switcherModifier == .option ? .command : .option)
            : allWindowsModifier
        self.switcherScale = min(max(switcherScale, 0.7), 2.0)
        self.showMenuBarIcon = showMenuBarIcon
        self.autoCheckUpdates = autoCheckUpdates
        self.updateRepo = updateRepo
        self.shortcuts = shortcuts
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = AppSettings.defaultSettings
        hotkeysEnabled = try c.decodeIfPresent(Bool.self, forKey: .hotkeysEnabled) ?? def.hotkeysEnabled
        switcherEnabled = try c.decodeIfPresent(Bool.self, forKey: .switcherEnabled) ?? def.switcherEnabled
        if let decodedAll = try c.decodeIfPresent(SwitcherModifier.self, forKey: .allWindowsModifier) {
            let decodedMain = try c.decodeIfPresent(SwitcherModifier.self, forKey: .switcherModifier) ?? def.switcherModifier
            switcherModifier = decodedMain
            allWindowsModifier = decodedAll == decodedMain
                ? (decodedMain == .option ? .command : .option)
                : decodedAll
        } else {
            // Migrate legacy single-modifier configs to the new defaults (Cmd = visible, Opt = all incl. hidden).
            switcherModifier = def.switcherModifier
            allWindowsModifier = def.allWindowsModifier
        }
        let rawScale = try c.decodeIfPresent(Double.self, forKey: .switcherScale) ?? def.switcherScale
        switcherScale = min(max(rawScale, 0.7), 2.0)
        showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? def.showMenuBarIcon
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? def.autoCheckUpdates
        updateRepo = try c.decodeIfPresent(String.self, forKey: .updateRepo) ?? def.updateRepo
        var decodedShortcuts = try c.decodeIfPresent([String: KeyCombo].self, forKey: .shortcuts) ?? def.shortcuts
        if decodedShortcuts[WindowAction.missionControl.rawValue] == nil && decodedShortcuts.count == 14 {
            decodedShortcuts[WindowAction.missionControl.rawValue] = WindowAction.missionControl.defaultKeyCombo
        }
        shortcuts = decodedShortcuts
    }

    func combo(for action: WindowAction) -> KeyCombo? {
        shortcuts[action.rawValue]
    }

    mutating func setCombo(_ combo: KeyCombo?, for action: WindowAction) {
        if let combo {
            shortcuts[action.rawValue] = combo
        } else {
            shortcuts.removeValue(forKey: action.rawValue)
        }
    }

    func conflictingAction(for combo: KeyCombo, excluding target: WindowAction) -> WindowAction? {
        for action in WindowAction.allCases where action != target {
            if shortcuts[action.rawValue] == combo {
                return action
            }
        }
        return nil
    }
}

enum LaunchAtLoginStore {
    static let label = "me.vancats.snapflow"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    // shortcut: manages a user LaunchAgent plist so ad-hoc signed builds work without Developer ID notarization
    static func setEnabled(_ enabled: Bool) {
        let fm = FileManager.default
        if enabled {
            let dir = plistURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let execPath = Bundle.main.executablePath
                ?? "/Applications/SnapFlow.app/Contents/MacOS/SnapFlow"
            let home = NSHomeDirectory()
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": ["SuccessfulExit": false],
                "StandardOutPath": "\(home)/Library/Logs/snapflow.log",
                "StandardErrorPath": "\(home)/Library/Logs/snapflow.err.log",
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: plistURL, options: .atomic)
            }
        } else {
            try? fm.removeItem(at: plistURL)
        }
    }
}

@MainActor
final class AppSettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            save()
            onSettingsChanged?(settings)
        }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != LaunchAtLoginStore.isEnabled else { return }
            LaunchAtLoginStore.setEnabled(launchAtLogin)
        }
    }
    @Published var statusMessage: String?

    var onSettingsChanged: ((AppSettings) -> Void)?
    let storageURL: URL

    init(storageURL: URL = AppSettingsStore.defaultStorageURL()) {
        self.storageURL = storageURL
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = .defaultSettings
        }
        self.launchAtLogin = LaunchAtLoginStore.isEnabled
    }

    nonisolated static func defaultStorageURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("SnapFlow", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    func restoreDefaultShortcuts() {
        settings.shortcuts = AppSettings.defaultShortcutMap()
        statusMessage = "已恢复默认分屏快捷键"
    }

    func save() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(settings) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
