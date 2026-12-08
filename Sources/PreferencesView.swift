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
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: 740, height: 520)
        .onDisappear {
            stopRecording(resumeHotKeys: true)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(PrefTab.allCases) { tab in
                let active = selectedTab == tab
                Button {
                    stopRecording(resumeHotKeys: true)
                    selectedTab = tab
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 13.5, weight: .medium))
                            .frame(width: 18)
                            .foregroundStyle(active ? .white : .secondary)
                        Text(tab.title)
                            .font(.system(size: 13, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? .white : .primary)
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
                .padding(.bottom, 14)
        }
        .padding(.horizontal, 10)
        .padding(.top, 14)
        .frame(width: 136)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.025))
    }

    private var tileTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Toggle("启用窗口分屏快捷键", isOn: $store.settings.hotkeysEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Button("恢复默认") {
                    stopRecording(resumeHotKeys: false)
                    store.restoreDefaultShortcuts()
                }
                .controlSize(.small)
            }

            if !accessibilityGranted {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("分屏需要「辅助功能」权限才能调整其他应用窗口")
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
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 12) {
                    sectionCard(title: "基础与半屏") {
                        actionRows([.center, .fullscreen, .missionControl, .halfLeft, .halfRight, .halfTop, .halfBottom])
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 12) {
                    sectionCard(title: "四分角") {
                        actionRows([.upperLeft, .upperRight, .lowerLeft, .lowerRight])
                    }
                    sectionCard(title: "三分屏") {
                        actionRows([.nextThird, .previousThird, .firstTwoThirds, .lastTwoThirds])
                    }
                }
                .frame(maxWidth: .infinity)
            }

            Text(store.statusMessage ?? "点击右侧键帽即可重新录制快捷键，按 Esc 或点击空白处取消。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(20)
    }

    private func actionRows(_ actions: [WindowAction]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { idx, action in
                hotkeyRow(for: action)
                if idx < actions.count - 1 {
                    Divider().opacity(0.5)
                }
            }
        }
    }

    private func hotkeyRow(for action: WindowAction) -> some View {
        let isRecording = recordingAction == action
        let combo = store.settings.combo(for: action)

        return HStack(spacing: 8) {
            Text(action.title)
                .font(.system(size: 12.5))
                .foregroundStyle(store.settings.hotkeysEnabled ? .primary : .secondary)

            Spacer(minLength: 8)

            Button {
                if isRecording {
                    stopRecording(resumeHotKeys: true)
                } else {
                    startRecording(for: action)
                }
            } label: {
                Text(isRecording ? "请按键…" : (combo?.keycapDisplayString ?? "未设置"))
                    .font(.system(size: 12, weight: .medium))
                    .tracking(0.8)
                    .foregroundStyle(isRecording ? Color.white : (combo == nil ? .secondary : .primary))
                    .frame(minWidth: 86)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isRecording ? Color.accentColor : Color.primary.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(
                                isRecording ? Color.accentColor : Color.primary.opacity(0.12),
                                lineWidth: 1
                            )
                    )
            }
            .buttonStyle(.plain)
            .disabled(!store.settings.hotkeysEnabled)

            Button {
                stopRecording(resumeHotKeys: false)
                store.settings.setCombo(nil, for: action)
                store.statusMessage = "已清除「\(action.title)」快捷键"
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(combo == nil ? 0 : 0.7)
            .disabled(!store.settings.hotkeysEnabled || combo == nil)
            .help("清除快捷键")
        }
        .padding(.vertical, 6)
    }

    private var windowTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionCard(title: "窗口预览切换") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("启用窗口缩略图切换器")
                            .font(.system(size: 13))
                        Spacer()
                        Toggle("", isOn: $store.settings.switcherEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    Divider().opacity(0.5)

                    HStack(spacing: 12) {
                        Text("当前窗口切换")
                            .font(.system(size: 12.5))
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.settings.switcherModifier },
                            set: { newMod in
                                let oldMod = store.settings.switcherModifier
                                store.settings.switcherModifier = newMod
                                if store.settings.allWindowsModifier == newMod {
                                    store.settings.allWindowsModifier = oldMod
                                }
                            }
                        )) {
                            ForEach(SwitcherModifier.allCases) { mod in
                                Text("\(mod.symbol) + Tab").tag(mod)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 250)
                        .disabled(!store.settings.switcherEnabled)
                    }

                    HStack(spacing: 12) {
                        Text("全部窗口（含隐藏）")
                            .font(.system(size: 12.5))
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.settings.allWindowsModifier },
                            set: { newMod in
                                let oldMod = store.settings.allWindowsModifier
                                store.settings.allWindowsModifier = newMod
                                if store.settings.switcherModifier == newMod {
                                    store.settings.switcherModifier = oldMod
                                }
                            }
                        )) {
                            ForEach(SwitcherModifier.allCases) { mod in
                                Text("\(mod.symbol) + Tab").tag(mod)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 250)
                        .disabled(!store.settings.switcherEnabled)
                    }

                    if (store.settings.switcherModifier == .command || store.settings.allWindowsModifier == .command) && !accessibilityGranted {
                        Text("使用 Command + Tab 接管系统切换器需要开启下方「辅助功能」权限。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.orange)
                    }

                    Divider().opacity(0.5)

                    HStack(spacing: 12) {
                        Text("切换浮窗尺寸")
                            .font(.system(size: 12.5))
                        Spacer()
                        Slider(value: $store.settings.switcherScale, in: 0.7...2.0, step: 0.05)
                            .frame(width: 210)
                            .disabled(!store.settings.switcherEnabled)
                        Text("\(Int(round(store.settings.switcherScale * 100)))%")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                        Button("重置") {
                            store.settings.switcherScale = 1.0
                        }
                        .controlSize(.small)
                        .disabled(!store.settings.switcherEnabled || abs(store.settings.switcherScale - 1.0) < 0.001)
                    }

                    Text("\(store.settings.switcherModifier.symbol)+Tab 切换在屏窗口，\(store.settings.allWindowsModifier.symbol)+Tab 显示全部窗口（含 ⌘H 隐藏），按 W 或 × 关闭，松键立即切换。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            sectionCard(
                title: "系统权限",
                headerTrailing: {
                    Button {
                        refreshPermissions()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .medium))
                            Text("刷新")
                                .font(.system(size: 11.5))
                        }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("刷新权限状态")
                }
            ) {
                VStack(spacing: 10) {
                    permissionRow(
                        title: "辅助功能（窗口分屏、精准切窗与关闭窗口）",
                        granted: accessibilityGranted,
                        actionTitle: "前往设置"
                    ) {
                        PermissionHelper.promptAccessibilityIfNeeded()
                        PermissionHelper.openAccessibilitySettings()
                    }
                    Divider().opacity(0.5)
                    permissionRow(
                        title: "屏幕录制（显示实时窗口缩略图）",
                        granted: screenRecordingGranted,
                        actionTitle: "前往设置"
                    ) {
                        PermissionHelper.requestScreenRecordingAccess()
                        PermissionHelper.openScreenRecordingSettings()
                    }
                }
            }
        }
        .padding(20)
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
        VStack(alignment: .leading, spacing: 14) {
            sectionCard(title: "外观与启动") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("在顶部菜单栏显示图标")
                            .font(.system(size: 13))
                        Spacer()
                        Toggle("", isOn: $store.settings.showMenuBarIcon)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    Text("隐藏后，再次打开 SnapFlow.app 或在窗口切换浮窗中按 ⌘, 可重新打开设置。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    Divider().opacity(0.5)

                    HStack {
                        Text("开机自动启动 SnapFlow")
                            .font(.system(size: 13))
                        Spacer()
                        Toggle("", isOn: $store.launchAtLogin)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
            }

            sectionCard(title: "软件更新") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("每小时自动检查一次更新")
                            .font(.system(size: 13))
                        Spacer()
                        Toggle("", isOn: $store.settings.autoCheckUpdates)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    Divider().opacity(0.5)

                    HStack {
                        Text("当前版本：v\(UpdateManager.currentVersion)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("立即检查更新") {
                            onCheckUpdate()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(20)
    }

    private func sectionCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        sectionCard(title: title, headerTrailing: { EmptyView() }, content: content)
    }

    private func sectionCard<HeaderTrailing: View, Content: View>(
        title: String,
        @ViewBuilder headerTrailing: () -> HeaderTrailing,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                headerTrailing()
                Spacer()
            }
            .padding(.horizontal, 4)

            content()
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.primary.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        }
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
}
