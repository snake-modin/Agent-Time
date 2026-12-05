import AppKit
import Combine
import SwiftUI

private final class TimerWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class TimerApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let tracker = ActivityTracker()
    private let state = PanelState()
    private var panel: TimerWindow!
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem!
    private var compactVisibilityItem: NSMenuItem!
    private var pinItem: NSMenuItem!
    private var compactDisplayEnabled = true
    private var compactSizeObservation: AnyCancellable?
    private var trackingObservation: AnyCancellable?
    private var themeObservation: AnyCancellable?
    private let detailsSize = TimerPanelView.detailsSize
    private let compactIdleAlpha: CGFloat = 0.70
    private let positionKey = "panelTopRight"
    private var compactAnchor: NSPoint?
    private var expandedAnchor: NSPoint?

    func applicationDidFinishLaunching(_ notification: Notification) {
        createPanel()
        createMenu()
        observeCompactSize()
        trackingObservation = tracker.$status
            .map(\.isTracking)
            .removeDuplicates()
            .sink { [weak self] isTracking in self?.updatePanelVisibility(isTracking: isTracking) }
        themeObservation = state.$theme.removeDuplicates().sink { [weak self] theme in
            guard let self else { return }
            let appearance = theme.appearance
            self.panel.appearance = appearance
            self.settingsWindow?.appearance = appearance
            self.panel.invalidateShadow()
        }
        tracker.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        tracker.stop()
        rememberPosition()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        let preferredAnchor = savedAnchor
        placePanel(topRight: panelAnchor, size: panel.frame.size)
        if state.expanded {
            compactAnchor = preferredAnchor
            expandedAnchor = panelAnchor
        }
        rememberPosition()
        updatePanelOpacity()
    }

    func windowDidMove(_ notification: Notification) {
        rememberPosition()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if state.expanded {
            toggleDetails()
        } else if compactDisplayEnabled {
            toggleCompactDisplay()
        }
        return false
    }

    private func createPanel() {
        panel = TimerWindow(
            contentRect: NSRect(origin: .zero, size: compactSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = "AI 使用计时器"
        panel.level = state.pinned ? .floating : .normal
        panel.appearance = state.theme.appearance
        let view = NSHostingView(rootView: TimerPanelView(
            tracker: tracker, state: state,
            toggleDetails: { [weak self] in self?.toggleDetails() },
            togglePin: { [weak self] in self?.togglePin() },
            openAutomationSettings: { [weak self] in self?.openAutomationSettings() },
            openSettings: { [weak self] in self?.openSettings() },
            onCompactHover: { [weak self] hovered in self?.updatePanelOpacity(hovered: hovered, animated: true) }
        ))
        view.sizingOptions = []
        panel.contentView = view
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let topRight = UserDefaults.standard.string(forKey: positionKey).map(NSPointFromString)
            ?? NSPoint(x: visible.maxX - 22, y: visible.maxY - 20)
        placePanel(topRight: topRight, size: compactSize)
        panel.delegate = self
        updatePanelOpacity()
    }

    private func createMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(systemSymbolName: "timer", accessibilityDescription: "AI 使用计时器")
        icon?.isTemplate = true
        statusItem.button?.image = icon
        statusItem.button?.toolTip = "AI 使用计时器"

        let menu = NSMenu(title: "AI 使用计时器")
        menu.delegate = self
        compactVisibilityItem = NSMenuItem(
            title: "计时时显示小窗", action: #selector(toggleCompactDisplay), keyEquivalent: ""
        )
        pinItem = NSMenuItem(title: "置顶显示", action: #selector(togglePin), keyEquivalent: "")
        for item in [
            compactVisibilityItem!,
            NSMenuItem(title: "查看每日明细", action: #selector(showDetails), keyEquivalent: ""),
            pinItem!,
            .separator(),
            NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ""),
            NSMenuItem(title: "浏览器自动化设置", action: #selector(openAutomationSettings), keyEquivalent: ""),
            .separator(),
            NSMenuItem(title: "退出 AI 使用计时器", action: #selector(quit), keyEquivalent: "q")
        ] {
            item.target = self
            menu.addItem(item)
        }
        statusItem.menu = menu
    }

    @objc private func toggleCompactDisplay() {
        compactDisplayEnabled.toggle()
        updatePanelVisibility(isTracking: tracker.status.isTracking)
    }

    @objc private func showDetails() {
        if state.expanded {
            panel.orderFrontRegardless()
        } else {
            toggleDetails()
        }
    }

    private func updatePanelVisibility(isTracking: Bool) {
        let shouldShow = state.expanded || (compactDisplayEnabled && isTracking)
        guard panel.isVisible != shouldShow else { return }
        if shouldShow {
            updatePanelOpacity()
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    private func toggleDetails() {
        if state.expanded {
            let anchor = savedAnchor
            state.expanded = false
            state.selectedDayKey = nil
            state.showsDates = false
            placePanel(topRight: anchor, size: compactSize)
        } else {
            let anchor = panelAnchor
            compactAnchor = anchor
            state.expanded = true
            placePanel(topRight: anchor, size: detailsSize)
            expandedAnchor = panelAnchor
        }
        panel.invalidateShadow()
        rememberPosition()
        updatePanelOpacity()
        updatePanelVisibility(isTracking: tracker.status.isTracking)
    }

    @objc private func togglePin() {
        state.pinned.toggle()
        panel.level = state.pinned ? .floating : .normal
        UserDefaults.standard.set(state.pinned, forKey: "pinned")
        if state.pinned && panel.isVisible { panel.orderFrontRegardless() }
    }

    @objc private func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 540),
                styleMask: [.titled, .closable], backing: .buffered, defer: false
            )
            window.title = "计时器设置"
            window.isReleasedWhenClosed = false
            window.appearance = state.theme.appearance
            window.contentView = NSHostingView(rootView: TimerSettingsView(tracker: tracker, state: state))
            window.center()
            settingsWindow = window
        }
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private var compactSize: CGSize {
        TimerPanelView.compactSize(for: tracker.history.total(on: tracker.today))
    }

    private func observeCompactSize() {
        compactSizeObservation = tracker.$history.combineLatest(tracker.$today)
            .map { history, day in TimerPanelView.compactSize(for: history.total(on: day)) }
            .removeDuplicates()
            .sink { [weak self] size in
                guard let self, !self.state.expanded, self.panel.frame.size != size else { return }
                self.placePanel(topRight: self.panelAnchor, size: size)
                self.panel.invalidateShadow()
                self.updatePanelOpacity()
            }
    }

    private func updatePanelOpacity(hovered: Bool? = nil, animated: Bool = false) {
        let pointerInside = hovered ?? panel.frame.contains(NSEvent.mouseLocation)
        let alpha: CGFloat = state.expanded || pointerInside ? 1 : compactIdleAlpha
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                panel.animator().alphaValue = alpha
            }
        } else {
            panel.alphaValue = alpha
        }
    }

    private func placePanel(topRight: NSPoint, size: NSSize) {
        let anchor = NSPoint(x: topRight.x - 1, y: topRight.y - 1)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) ?? NSScreen.main else {
            return
        }
        let visible = screen.visibleFrame.insetBy(dx: 6, dy: 6)
        let x = min(max(topRight.x - size.width, visible.minX), visible.maxX - size.width)
        let y = min(max(topRight.y - size.height, visible.minY), visible.maxY - size.height)
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
    }

    private var panelAnchor: NSPoint {
        let frame = panel.frame
        return NSPoint(x: frame.maxX, y: frame.maxY)
    }

    private var savedAnchor: NSPoint {
        let anchor = panelAnchor
        if state.expanded && anchor == expandedAnchor { return compactAnchor ?? anchor }
        return anchor
    }

    private func rememberPosition() {
        UserDefaults.standard.set(NSStringFromPoint(savedAnchor), forKey: positionKey)
    }
}

extension TimerApp: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        compactVisibilityItem.state = compactDisplayEnabled ? .on : .off
        pinItem.state = state.pinned ? .on : .off
    }
}

@main
struct AITimerMain {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = TimerApp()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}
