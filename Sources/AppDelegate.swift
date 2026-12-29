import AppKit
import Combine
import SwiftUI

@main
enum Entry {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let reopenNotification = Notification.Name("me.vancats.snapflow.openPreferences")

    private let store = AppSettingsStore()
    private let hotKeyManager = HotKeyManager()
    private let tilingEngine = WindowTilingEngine()
    private let switcherEngine = WindowSwitcherEngine()
    private lazy var switcherController = SwitcherPanelController(engine: switcherEngine)
    private let updateManager = UpdateManager()

    private var statusItem: NSStatusItem?
    private var preferencesWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if forwardToExistingInstanceIfNeeded() {
            NSApp.terminate(nil)
            return
        }

        NSApp.setActivationPolicy(.accessory)
        installMainMenu()
        registerReopenObserver()

        switcherController.onOpenPreferences = { [weak self] in
            self?.openPreferences()
        }

        hotKeyManager.onTrigger = { [weak self] event in
            guard let self else { return }
            switch event {
            case .windowAction(let action):
                self.tilingEngine.perform(action)
            case .switcher(let backward, let includeHidden, let modifier):
                self.switcherController.trigger(
                    backward: backward,
                    includeHidden: includeHidden,
                    modifier: modifier,
                    triggeredByKeyboard: true
                )
            }
        }

        store.onSettingsChanged = { [weak self] settings in
            self?.applySettings(settings)
        }

        applySettings(store.settings)
        switcherEngine.startTrackingFocus()

        Task { @MainActor [weak self] in
            self?.switcherController.prewarm()
        }

        updateManager.startDailySchedule(
            settingsProvider: { [weak self] in
                self?.store.settings ?? .defaultSettings
            },
            onUpdateFound: { [weak self] release in
                self?.promptForUpdate(release: release)
            }
        )

        let isLaunchAgent = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == LaunchAtLoginStore.label
        if !isLaunchAgent && !PermissionHelper.isAccessibilityTrusted {
            openPreferences()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPreferences()
        return true
    }

    private func forwardToExistingInstanceIfNeeded() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != currentPID }
        guard !others.isEmpty else { return false }

        DistributedNotificationCenter.default().postNotificationName(
            Self.reopenNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        return true
    }

    private func registerReopenObserver() {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleReopenNotification),
            name: Self.reopenNotification,
            object: nil
        )
    }

    @objc private func handleReopenNotification() {
        DispatchQueue.main.async { [weak self] in
            self?.openPreferences()
        }
    }

    private func applySettings(_ settings: AppSettings) {
        updateStatusItemVisibility(settings.showMenuBarIcon)
        switcherController.updateScale(settings.switcherScale)
        switcherController.updateModifier(settings.switcherModifier)
        let failures = hotKeyManager.registerAll(settings: settings)
        if !failures.isEmpty {
            let names = failures.keys.map(\.title).sorted().joined(separator: "、")
            store.statusMessage = "部分快捷键注册冲突：\(names)"
        }
    }

    private func updateStatusItemVisibility(_ visible: Bool) {
        if visible {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                if let btn = item.button {
                    btn.image = makeMenuBarIcon()
                    btn.toolTip = "SnapFlow 窗口分屏与切换"
                }
                item.menu = buildStatusMenu()
                statusItem = item
            }
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.labelColor.setFill()
            NSColor.labelColor.setStroke()

            // Crisp asymmetric 3-tile window icon matching SnapFlow's AppIcon
            let leftTile = NSRect(x: 1.5, y: 2.5, width: 7.2, height: 13.0)
            NSBezierPath(roundedRect: leftTile, xRadius: 2.0, yRadius: 2.0).fill()

            let topRight = NSRect(x: 10.3, y: 9.7, width: 6.2, height: 5.8)
            NSBezierPath(roundedRect: topRight, xRadius: 1.6, yRadius: 1.6).fill()

            let bottomRight = NSRect(x: 10.3, y: 2.5, width: 6.2, height: 5.6)
            let brPath = NSBezierPath(roundedRect: bottomRight, xRadius: 1.6, yRadius: 1.6)
            brPath.lineWidth = 1.4
            brPath.stroke()

            return true
        }
        image.isTemplate = true
        return image
    }

    private func buildStatusMenu() -> NSMenu {
        let menu = NSMenu()

        let prefsItem = NSMenuItem(title: "设置…", action: #selector(openPreferencesAction), keyEquivalent: ",")
        prefsItem.target = self
        menu.addItem(prefsItem)

        menu.addItem(.separator())

        let updateItem = NSMenuItem(title: "检查更新…", action: #selector(checkUpdatesAction), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 SnapFlow", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "退出 SnapFlow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        fileMenu.addItem(NSMenuItem(title: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func openPreferencesAction() {
        openPreferences()
    }

    @objc private func checkUpdatesAction() {
        checkForUpdatesManually()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    func openPreferences() {
        if preferencesWindow == nil {
            let rootView = PreferencesView(
                store: store,
                hotKeyManager: hotKeyManager,
                onCheckUpdate: { [weak self] in
                    self?.checkForUpdatesManually()
                }
            )
            let hosting = NSHostingController(rootView: rootView)
            let win = NSWindow(contentViewController: hosting)
            win.title = "SnapFlow 设置"
            win.styleMask = [.titled, .closable, .miniaturizable]
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.center()
            preferencesWindow = win
        }

        preferencesWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func checkForUpdatesManually() {
        store.statusMessage = "正在检查更新…"
        updateManager.checkForUpdates(settings: store.settings, recordTimestamp: true) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .updateAvailable(let release):
                self.store.statusMessage = "发现新版本 v\(release.version)"
                self.promptForUpdate(release: release)
            case .upToDate(let current, _):
                self.store.statusMessage = "已是最新版本 v\(current)"
                self.showAlert(title: "已是最新版本", message: "当前版本 v\(current) 已是最新。")
            case .error(let msg):
                self.store.statusMessage = msg
                self.showAlert(title: "检查更新失败", message: msg)
            }
        }
    }

    private func promptForUpdate(release: ReleaseInfo) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "发现新版本 SnapFlow v\(release.version)"
        alert.informativeText = release.notes.isEmpty ? "是否立即下载并安装更新？" : release.notes
        alert.addButton(withTitle: "立即更新")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn {
            store.statusMessage = "正在下载更新 v\(release.version)…"
            updateManager.installUpdate(release: release) { [weak self] err in
                self?.store.statusMessage = "更新失败：\(err)"
                self?.showAlert(title: "安装更新失败", message: err)
            }
        }
    }

    private func showAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
