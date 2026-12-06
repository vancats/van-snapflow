import AppKit
import Carbon
import SwiftUI

struct PreferencesView: View {
    @ObservedObject var store: AppSettingsStore
    let hotKeyManager: HotKeyManager
    let onCheckUpdate: () -> Void

    @State private var selectedTab: PrefTab = .tile
    @State private var recordingAction: WindowAction? = nil
    @State private var keyMonitor: Any? = nil
    @State private var mouseMonitor: Any? = nil
    @State private var accessibilityGranted = PermissionHelper.isAccessibilityTrusted
    @State private var screenRecordingGranted = PermissionHelper.isScreenRecordingGranted

    enum PrefTab: String, CaseIterable, Identifiable {
        case tile
        case tab
        case update

        var id: String { rawValue }

        var title: String {
            switch self {
            case .tile: return "布局"
            case .tab: return "窗口"
            case .update: return "更新"
            }
        }

        var subtitle: String {
            switch self {
            case .tile: return "Tile"
            case .tab: return "Tab"
            case .update: return "Update"
            }
        }

        var icon: String {
            switch self {
            case .tile: return "rectangle.split.2x2"
            case .tab: return "macwindow.on.rectangle"
            case .update: return "arrow.triangle.2.circlepath"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    Group {
                        switch selectedTab {
                        case .tile:
                            tileTab
                        case .tab:
                            windowTab
                        case .update:
                            updateTab
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                HStack(spacing: 10) {
                    if let msg = store.statusMessage, !msg.isEmpty {
                        Text(msg)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("打开配置文件") {
                        openConfigFile()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
        }
        .frame(width: 780, height: 530)
        .onDisappear {
            stopRecording(resumeHotKeys: true)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SnapFlow")
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.top, 16)
                .padding(.bottom, 8)

            ForEach(PrefTab.allCases) { tab in
                let active = selectedTab == tab
                Button {
                    stopRecording(resumeHotKeys: true)
                    selectedTab = tab
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 14, weight: .medium))
                            .frame(width: 20)
                            .foregroundStyle(active ? .white : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tab.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(active ? .white : .primary)
                            Text(tab.subtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(active ? Color.white.opacity(0.8) : .secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(active ? Color.accentColor : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Text("v\(UpdateManager.currentVersion)")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 8)
        .frame(width: 152)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.03))
    }

    private var tileTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !accessibilityGranted {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("分屏需要「辅助功能」权限才能移动与缩放其他应用窗口")
                        .font(.system(size: 12))
                    Spacer()
                    Button("前往授权") {
                        PermissionHelper.openAccessibilitySettings()
                    }
                    .controlSize(.small)
                    Button("刷新") {
                        refreshPermissions()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
            }

            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(WindowAction.leftColumnActions) { action in
                        hotkeyRow(for: action)
                        if action == .fullscreen || action == .halfBottom {
                            Spacer().frame(height: 4)
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 6) {
                    Text("四分角布局")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 2)
                    ForEach(WindowAction.rightColumnActions) { action in
                        hotkeyRow(for: action)
                    }

                    Spacer().frame(height: 16)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("提示")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("• 点击快捷键胶囊即可重新录制，按 Esc 或点击空白处取消。")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                }
                .frame(maxWidth: .infinity)
            }

            Divider()

            HStack {
                Toggle("启用窗口分屏快捷键", isOn: $store.settings.hotkeysEnabled)
                Spacer()
                Button("恢复默认") {
                    stopRecording(resumeHotKeys: false)
                    store.restoreDefaultShortcuts()
                }
            }
        }
        .padding(18)
    }

    private func hotkeyRow(for action: WindowAction) -> some View {
        let isRecording = recordingAction == action
        let combo = store.settings.combo(for: action)

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(action.title)
                    .font(.system(size: 12.5, weight: .medium))
                Text(action.englishSubtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 98, alignment: .leading)

            Button {
                if isRecording {
                    stopRecording(resumeHotKeys: true)
                } else {
                    startRecording(for: action)
                }
            } label: {
                Text(isRecording ? "请按快捷键…" : (combo?.displayString ?? "未设置"))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.bordered)
            .tint(isRecording ? .accentColor : nil)
            .disabled(!store.settings.hotkeysEnabled)

            if combo != nil {
                Button {
                    stopRecording(resumeHotKeys: false)
                    store.settings.setCombo(nil, for: action)
                    store.statusMessage = "已清除「\(action.title)」快捷键"
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("清除快捷键")
                .disabled(!store.settings.hotkeysEnabled)
            }
        }
    }

    private var windowTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("窗口预览切换 (Tab)") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("启用 Option + Tab 缩略图窗口切换器", isOn: $store.settings.switcherEnabled)
                    Text("按住 ⌥ + Tab 唤出跨应用窗口缩略图浮窗，继续按 Tab / Shift+Tab 或方向键选择，按 W 或点击卡片右上角 × 可直接关闭窗口，松开 ⌥ 立即聚焦目标窗口。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)

                    Divider()

                    HStack(spacing: 12) {
                        Text("切换浮窗尺寸")
                            .font(.system(size: 12.5))
                        Slider(value: $store.settings.switcherScale, in: 0.7...1.5, step: 0.05)
                            .frame(maxWidth: 220)
                            .disabled(!store.settings.switcherEnabled)
                        Text("\(Int(round(store.settings.switcherScale * 100)))%")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .trailing)
                        Button("重置") {
                            store.settings.switcherScale = 1.0
                        }
                        .controlSize(.small)
                        .disabled(!store.settings.switcherEnabled || abs(store.settings.switcherScale - 1.0) < 0.001)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("系统权限状态") {
                VStack(spacing: 12) {
                    permissionRow(
                        title: "辅助功能（窗口分屏、精准切窗与关闭窗口）",
                        granted: accessibilityGranted,
                        actionTitle: "打开辅助功能设置"
                    ) {
                        PermissionHelper.promptAccessibilityIfNeeded()
                        PermissionHelper.openAccessibilitySettings()
                    }
                    Divider()
                    permissionRow(
                        title: "屏幕录制（显示实时窗口缩略图）",
                        granted: screenRecordingGranted,
                        actionTitle: "打开屏幕录制设置"
                    ) {
                        PermissionHelper.requestScreenRecordingAccess()
                        PermissionHelper.openScreenRecordingSettings()
                    }
                    HStack {
                        Spacer()
                        Button("刷新权限状态") {
                            refreshPermissions()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(8)
            }
        }
        .padding(18)
        .onAppear {
            refreshPermissions()
        }
    }

    private func permissionRow(
        title: String,
        granted: Bool,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? .green : .orange)
            Text(title)
                .font(.system(size: 12.5))
            Spacer()
            if granted {
                Text("已授权")
                    .font(.system(size: 12))
                    .foregroundStyle(.green)
            } else {
                Button(actionTitle, action: action)
                    .controlSize(.small)
            }
        }
    }

    private var updateTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("外观与启动") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("在顶部菜单栏显示图标", isOn: $store.settings.showMenuBarIcon)
                    Text("隐藏菜单栏图标后，可通过再次打开 SnapFlow.app 或在 ⌥Tab 切换浮窗中按 ⌘, 重新打开本设置窗口。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Toggle("开机自动启动 SnapFlow", isOn: $store.launchAtLogin)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("自动更新") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("每天自动检查一次更新", isOn: $store.settings.autoCheckUpdates)
                    HStack {
                        Text("当前版本：v\(UpdateManager.currentVersion)")
                            .font(.system(size: 12.5))
                        Spacer()
                        Button("立即检查更新") {
                            onCheckUpdate()
                        }
                    }
                    HStack {
                        Text("更新仓库：")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        TextField("owner/repo", text: $store.settings.updateRepo)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 260)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
    }

    private func refreshPermissions() {
        accessibilityGranted = PermissionHelper.isAccessibilityTrusted
        screenRecordingGranted = PermissionHelper.isScreenRecordingGranted
    }

    private func startRecording(for action: WindowAction) {
        stopRecording(resumeHotKeys: false)
        recordingAction = action
        hotKeyManager.suspendAll()
        store.statusMessage = "正在录制「\(action.title)」快捷键，按 Esc 取消"

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording(resumeHotKeys: true)
                store.statusMessage = "已取消录制"
                return nil
            }
            let mods = KeyCombo.carbonModifiers(from: event.modifierFlags.rawValue)
            let combo = KeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
            guard combo.isValidGlobalShortcut else {
                store.statusMessage = "请至少包含一个修饰键（⌘/⌥/⌃/⇧）或使用功能键"
                return nil
            }

            if let conflict = store.settings.conflictingAction(for: combo, excluding: action) {
                store.statusMessage = "与「\(conflict.title)」快捷键冲突，已保留原设置"
                stopRecording(resumeHotKeys: true)
                return nil
            }

            guard hotKeyManager.canRegister(combo) else {
                store.statusMessage = "快捷键 \(combo.displayString) 已被系统或其他应用占用，已回滚"
                stopRecording(resumeHotKeys: true)
                return nil
            }

            store.settings.setCombo(combo, for: action)
            store.statusMessage = "已将「\(action.title)」更新为 \(combo.displayString)"
            stopRecording(resumeHotKeys: true)
            return nil
        }

        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            stopRecording(resumeHotKeys: true)
            store.statusMessage = "已取消录制"
            return event
        }
    }

    private func stopRecording(resumeHotKeys: Bool) {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        if let m = mouseMonitor { NSEvent.removeMonitor(m); mouseMonitor = nil }
        recordingAction = nil
        if resumeHotKeys {
            hotKeyManager.resumeAll(with: store.settings)
        }
    }

    private func openConfigFile() {
        store.save()
        NSWorkspace.shared.activateFileViewerSelecting([store.storageURL])
    }
}
