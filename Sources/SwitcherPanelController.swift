import AppKit
import Carbon
import SwiftUI

@MainActor
final class SwitcherViewModel: ObservableObject {
    @Published var windows: [SwitchableWindow] = []
    @Published var selectedIndex: Int = 0
    @Published var hasScreenRecordingPermission: Bool = true
    @Published var hoveredIndex: Int? = nil
    @Published var scale: CGFloat = 1.0
    @Published var maxVisibleWidth: CGFloat = 1280
    @Published var triggerModifier: SwitcherModifier = .option

    var onSelectWindow: ((SwitchableWindow) -> Void)?
    var onCloseWindow: ((SwitchableWindow) -> Void)?
    var onOpenScreenRecordingSettings: (() -> Void)?

    var columnsCount: Int {
        let cardW = round(216 * scale)
        let spacing = round(12 * scale)
        let usable = max(cardW, maxVisibleWidth - 48)
        let fitCols = max(1, Int((usable + spacing) / (cardW + spacing)))
        return max(1, min(5, min(fitCols, windows.count)))
    }

    func moveSelection(by delta: Int) {
        guard !windows.isEmpty else { return }
        let count = windows.count
        selectedIndex = ((selectedIndex + delta) % count + count) % count
    }

    func removeWindow(id: CGWindowID) {
        guard let idx = windows.firstIndex(where: { $0.id == id }) else { return }
        windows.remove(at: idx)
        if windows.isEmpty {
            selectedIndex = 0
        } else if selectedIndex >= windows.count {
            selectedIndex = windows.count - 1
        }
        hoveredIndex = nil
    }

    func updateThumbnail(windowID: CGWindowID, image: NSImage) {
        if let idx = windows.firstIndex(where: { $0.id == windowID }) {
            windows[idx].thumbnail = image
        }
    }
}

private struct SwitcherOverlayView: View {
    @ObservedObject var viewModel: SwitcherViewModel

    private var cardWidth: CGFloat {
        round(216 * viewModel.scale)
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.fixed(cardWidth), spacing: round(12 * viewModel.scale)), count: viewModel.columnsCount)
    }

    var body: some View {
        VStack(spacing: 12) {
            if !viewModel.hasScreenRecordingPermission {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.dashed.badge.record")
                        .foregroundStyle(.orange)
                    Text("未开启屏幕录制权限，当前仅显示应用图标")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("前往授权") {
                        viewModel.onOpenScreenRecordingSettings?()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.orange.opacity(0.12))
                )
            }

            LazyVGrid(columns: gridColumns, spacing: round(12 * viewModel.scale)) {
                ForEach(Array(viewModel.windows.enumerated()), id: \.element.id) { index, item in
                    SwitcherCardView(
                        item: item,
                        scale: viewModel.scale,
                        isSelected: index == viewModel.selectedIndex,
                        isHovered: index == viewModel.hoveredIndex,
                        onClose: {
                            viewModel.onCloseWindow?(item)
                        }
                    )
                    .onTapGesture {
                        viewModel.onSelectWindow?(item)
                    }
                    .onHover { hovering in
                        viewModel.hoveredIndex = hovering ? index : nil
                    }
                }
            }

            HStack(spacing: 14) {
                Text("松开 \(viewModel.triggerModifier.symbol) 切换")
                Text("Tab / 方向键 选择")
                Text("W / × 关闭")
                Text("Esc 取消")
                Text("⌘, 设置")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(16)
    }
}

private struct SwitcherCardView: View {
    let item: SwitchableWindow
    let scale: CGFloat
    let isSelected: Bool
    let isHovered: Bool
    let onClose: () -> Void

    @State private var isCloseHovered = false

    private var cardWidth: CGFloat { round(216 * scale) }
    private var previewHeight: CGFloat { round(128 * scale) }
    private var iconSize: CGFloat { max(14, round(18 * scale)) }
    private var fallbackIconSize: CGFloat { round(56 * scale) }

    var body: some View {
        VStack(alignment: .leading, spacing: round(8 * scale)) {
            HStack(spacing: 6) {
                Image(nsImage: item.appIcon)
                    .resizable()
                    .frame(width: iconSize, height: iconSize)
                Text(item.appName)
                    .font(.system(size: max(11, round(12 * scale)), weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(isCloseHovered ? .white : .secondary)
                        .frame(width: 18, height: 18)
                        .background(
                            Circle()
                                .fill(isCloseHovered ? Color.red.opacity(0.88) : Color.primary.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
                .help("关闭此窗口")
                .onHover { hovering in
                    isCloseHovered = hovering
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.primary.opacity(0.06))
                if let thumb = item.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .padding(3)
                } else {
                    VStack(spacing: 6) {
                        Image(nsImage: item.appIcon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: fallbackIconSize, height: fallbackIconSize)
                            .opacity(item.isHiddenOrMinimized ? 0.65 : 0.88)
                        if item.isHiddenOrMinimized {
                            Text("已隐藏")
                                .font(.system(size: max(9.5, round(10.5 * scale)), weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(Color.primary.opacity(0.09))
                                )
                        }
                    }
                }
            }
            .frame(height: previewHeight)

            Text(item.displayTitle)
                .font(.system(size: max(10, round(11 * scale))))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(round(10 * scale))
        .frame(width: cardWidth)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : (isHovered ? Color.primary.opacity(0.07) : Color.primary.opacity(0.03)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isSelected ? Color.accentColor : Color.primary.opacity(0.10),
                    lineWidth: isSelected ? 2 : 1
                )
        )
    }
}

/// High-contrast adaptive container (.popover + 94% opaque backdrop + 1px border).
private final class HighContrastBackdropView: NSVisualEffectView {
    private let tintLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .popover
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.addSublayer(tintLayer)
        updateAppearanceColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = bounds
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearanceColors()
    }

    private func updateAppearanceColors() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let bg = isDark
            ? NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 0.94)
            : NSColor(calibratedRed: 0.97, green: 0.97, blue: 0.98, alpha: 0.95)
        let border = isDark
            ? NSColor.white.withAlphaComponent(0.16)
            : NSColor.black.withAlphaComponent(0.12)
        tintLayer.backgroundColor = bg.cgColor
        layer?.borderColor = border.cgColor
    }
}

private final class SwitcherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class SwitcherPanelController {
    private let engine: WindowSwitcherEngine
    private let viewModel = SwitcherViewModel()
    private var panel: SwitcherPanel?
    private var hostingView: NSHostingView<SwitcherOverlayView>?
    private var captureTask: Task<Void, Never>?

    private var localKeyMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalFlagsMonitor: Any?
    private var optionPollTimer: Timer?
    private var requireOptionRelease = false

    var onOpenPreferences: (() -> Void)?

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func updateScale(_ scale: Double) {
        viewModel.scale = CGFloat(min(max(scale, 0.7), 2.0))
        if isVisible {
            resizeAndCenterPanel()
        }
    }

    func updateModifier(_ modifier: SwitcherModifier) {
        viewModel.triggerModifier = modifier
    }

    init(engine: WindowSwitcherEngine) {
        self.engine = engine
        viewModel.onSelectWindow = { [weak self] item in
            self?.confirmSelection(item)
        }
        viewModel.onCloseWindow = { [weak self] item in
            self?.closeWindow(item)
        }
        viewModel.onOpenScreenRecordingSettings = { [weak self] in
            self?.cancel()
            PermissionHelper.openScreenRecordingSettings()
        }
    }

    func trigger(
        backward: Bool,
        includeHidden: Bool = false,
        modifier: SwitcherModifier? = nil,
        triggeredByKeyboard: Bool = true
    ) {
        if isVisible {
            viewModel.moveSelection(by: backward ? -1 : 1)
            return
        }

        if let modifier {
            viewModel.triggerModifier = modifier
        }

        let windows = engine.listWindows(includeHidden: includeHidden)
        guard !windows.isEmpty else { return }

        let screen = screenUnderMouse() ?? NSScreen.main ?? NSScreen.screens.first
        viewModel.maxVisibleWidth = (screen?.visibleFrame.width ?? 1280) - 80

        viewModel.windows = windows
        viewModel.hasScreenRecordingPermission = PermissionHelper.isScreenRecordingGranted
        viewModel.hoveredIndex = nil
        if windows.count == 1 {
            viewModel.selectedIndex = 0
        } else {
            viewModel.selectedIndex = backward ? windows.count - 1 : 1
        }

        requireOptionRelease = triggeredByKeyboard
        showPanel()
        installMonitors()

        captureTask?.cancel()
        captureTask = engine.captureThumbnails(for: windows) { [weak self] wid, img in
            self?.viewModel.updateThumbnail(windowID: wid, image: img)
        }
    }

    func confirmCurrentSelection() {
        guard isVisible,
              viewModel.selectedIndex >= 0,
              viewModel.selectedIndex < viewModel.windows.count else {
            cancel()
            return
        }
        let target = viewModel.windows[viewModel.selectedIndex]
        confirmSelection(target)
    }

    func confirmSelection(_ item: SwitchableWindow) {
        hidePanel()
        let engine = self.engine
        DispatchQueue.global(qos: .userInteractive).async {
            engine.focusWindow(item)
        }
    }

    func closeWindow(_ item: SwitchableWindow) {
        if engine.closeWindow(item) {
            viewModel.removeWindow(id: item.id)
            if viewModel.windows.isEmpty {
                hidePanel()
            } else {
                resizeAndCenterPanel()
            }
        }
    }

    func cancel() {
        hidePanel()
    }

    private func showPanel() {
        if panel == nil {
            let p = SwitcherPanel(
                contentRect: NSRect(x: 0, y: 0, width: 600, height: 240),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.animationBehavior = .none
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            p.hidesOnDeactivate = false

            let backdrop = HighContrastBackdropView(frame: .zero)
            let hosting = NSHostingView(rootView: SwitcherOverlayView(viewModel: viewModel))
            hosting.translatesAutoresizingMaskIntoConstraints = false
            backdrop.addSubview(hosting)
            NSLayoutConstraint.activate([
                hosting.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
                hosting.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
                hosting.topAnchor.constraint(equalTo: backdrop.topAnchor),
                hosting.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor),
            ])
            p.contentView = backdrop
            self.panel = p
            self.hostingView = hosting
        }

        resizeAndCenterPanel()
        panel?.alphaValue = 1
        panel?.makeKeyAndOrderFront(nil)
    }

    private func resizeAndCenterPanel() {
        guard let panel, let hostingView else { return }
        let screen = screenUnderMouse() ?? NSScreen.main ?? NSScreen.screens.first
        let maxW = (screen?.visibleFrame.width ?? 1280) - 80
        viewModel.maxVisibleWidth = maxW
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let maxH = (screen?.visibleFrame.height ?? 800) - 80
        let finalSize = NSSize(
            width: min(max(fitting.width, 280), maxW),
            height: min(max(fitting.height, 180), maxH)
        )

        if let vf = screen?.visibleFrame {
            let origin = NSPoint(
                x: vf.midX - finalSize.width / 2,
                y: vf.midY - finalSize.height / 2
            )
            panel.setFrame(NSRect(origin: origin, size: finalSize), display: true)
        } else {
            panel.setContentSize(finalSize)
            panel.center()
        }
    }

    private func hidePanel() {
        captureTask?.cancel()
        captureTask = nil
        removeMonitors()
        if let panel {
            panel.alphaValue = 0
            panel.orderOut(nil)
            CATransaction.flush()
        }
    }

    private func installMonitors() {
        removeMonitors()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            if flags == .command && event.keyCode == UInt16(kVK_ANSI_Comma) {
                self.cancel()
                self.onOpenPreferences?()
                return nil
            }

            switch Int(event.keyCode) {
            case kVK_Escape:
                self.cancel()
                return nil
            case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
                self.confirmCurrentSelection()
                return nil
            case kVK_RightArrow:
                self.viewModel.moveSelection(by: 1)
                return nil
            case kVK_LeftArrow:
                self.viewModel.moveSelection(by: -1)
                return nil
            case kVK_DownArrow:
                self.viewModel.moveSelection(by: self.viewModel.columnsCount)
                return nil
            case kVK_UpArrow:
                self.viewModel.moveSelection(by: -self.viewModel.columnsCount)
                return nil
            case kVK_Tab:
                self.viewModel.moveSelection(by: flags.contains(.shift) ? -1 : 1)
                return nil
            case kVK_ANSI_W:
                if self.viewModel.selectedIndex >= 0,
                   self.viewModel.selectedIndex < self.viewModel.windows.count {
                    self.closeWindow(self.viewModel.windows[self.viewModel.selectedIndex])
                }
                return nil
            default:
                return event
            }
        }

        if requireOptionRelease {
            let expectedCocoaFlag: NSEvent.ModifierFlags
            switch viewModel.triggerModifier {
            case .option: expectedCocoaFlag = .option
            case .command: expectedCocoaFlag = .command
            case .control: expectedCocoaFlag = .control
            }
            let expectedCGFlag = viewModel.triggerModifier.cgEventFlag

            localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                if !event.modifierFlags.contains(expectedCocoaFlag) {
                    self?.confirmCurrentSelection()
                }
                return event
            }
            globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                if !event.modifierFlags.contains(expectedCocoaFlag) {
                    DispatchQueue.main.async {
                        self?.confirmCurrentSelection()
                    }
                }
            }
            // Fallback poll at ~60Hz while visible in case secure-input or another app drops flagsChanged.
            optionPollTimer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { [weak self] _ in
                let flags = CGEventSource.flagsState(.combinedSessionState)
                if !flags.contains(expectedCGFlag) {
                    Task { @MainActor in
                        self?.confirmCurrentSelection()
                    }
                }
            }
        }
    }

    private func removeMonitors() {
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m); localFlagsMonitor = nil }
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m); globalFlagsMonitor = nil }
        optionPollTimer?.invalidate()
        optionPollTimer = nil
    }

    private func screenUnderMouse() -> NSScreen? {
        let loc = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(loc, $0.frame, false) }
    }
}
