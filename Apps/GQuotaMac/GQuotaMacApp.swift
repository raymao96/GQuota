import SwiftUI
import AppKit
import Combine
import GQuotaCore
import GQuotaUI

@main
struct GQuotaMacApp: App {
    @NSApplicationDelegateAdaptor(GQuotaAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(GQuotaL10n.string(.popoverSettings)) {
                    let delegate = appDelegate
                    Task { @MainActor in
                        delegate.openSettings()
                    }
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

@MainActor
final class GQuotaAppDelegate: NSObject, NSApplicationDelegate {
    let viewModel = QuotaAppViewModel()
    private(set) var updaterController: AppUpdaterController?
    private var menuBarController: MenuBarPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let updater = updaterController ?? AppUpdaterController()
        self.updaterController = updater
        let controller = menuBarController ?? MenuBarPanelController(viewModel: viewModel, updater: updater)
        self.menuBarController = controller
        controller.start()
    }

    func openSettings() {
        if menuBarController == nil {
            let updater = updaterController ?? AppUpdaterController()
            self.updaterController = updater
            menuBarController = MenuBarPanelController(viewModel: viewModel, updater: updater)
        }
        menuBarController?.openSettings()
    }
}

private final class MenuBarPopoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class AutoSizingPopoverHostingView<Content: View>: NSHostingView<Content> {
    var onFittingSizeChanged: ((NSSize) -> Void)?
    private var lastReportedSize: NSSize = .zero

    override func layout() {
        super.layout()
        let size = fittingSize
        if abs(size.width - lastReportedSize.width) > 0.5 || abs(size.height - lastReportedSize.height) > 0.5 {
            lastReportedSize = size
            onFittingSizeChanged?(size)
        }
    }
}

private final class AutoSizingSettingsHostingView<Content: View>: NSHostingView<Content> {
    var onFittingSizeChanged: ((NSSize) -> Void)?
    private var lastReportedSize: NSSize = .zero

    override func layout() {
        super.layout()
        let size = fittingSize
        if abs(size.width - lastReportedSize.width) > 0.5 || abs(size.height - lastReportedSize.height) > 0.5 {
            lastReportedSize = size
            let callback = onFittingSizeChanged
            Task { @MainActor in
                callback?(size)
            }
        }
    }
}

private struct LiveMenuBarPopoverRoot: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    var onOpenSignIn: () -> Void
    var onSignOut: () -> Void
    var onOpenSettings: () -> Void

    var body: some View {
        MenuBarPopoverContentView(
            bundle: viewModel.bundle,
            isRefreshing: viewModel.isRefreshing,
            isRefreshingGemini: viewModel.isRefreshingGemini,
            isRefreshingAntigravity: viewModel.isRefreshingAntigravity,
            cooldownRemaining: viewModel.cooldownRemaining,
            statusMessage: viewModel.statusMessage,
            needsDirectoryAuth: viewModel.needsDirectoryAuth,
            useLiveRelativeText: false,
            onRefresh: { viewModel.requestManualRefresh() },
            onSignIn: onOpenSignIn,
            onSignOut: onSignOut,
            onAuthorizeDirectory: { viewModel.authorizeLocalGeminiDirectory() },
            onOpenSettings: onOpenSettings
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
    }
}

@MainActor
final class MenuBarPanelController: NSObject {
    private let viewModel: QuotaAppViewModel
    private let updater: AppUpdaterController
    private var statusItem: NSStatusItem?
    private var popoverPanel: MenuBarPopoverPanel?
    private var hostingView: AutoSizingPopoverHostingView<LiveMenuBarPopoverRoot>?
    private var settingsWindow: NSWindow?
    private var signInWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    nonisolated(unsafe) private var globalMouseMonitor: Any?
    nonisolated(unsafe) private var localMouseMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?

    init(viewModel: QuotaAppViewModel, updater: AppUpdaterController) {
        self.viewModel = viewModel
        self.updater = updater
        super.init()
    }

    deinit {
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
    }

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
        updateStatusItemButton()

        viewModel.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updateStatusItemButton()
                }
            }
            .store(in: &cancellables)
    }

    private func updateStatusItemButton() {
        guard let button = statusItem?.button else { return }
        if let image = viewModel.menuBarImage ?? SparkRingTemplateRenderer.makeTemplateImage(
            ratio: PaceCalculator.sparkRingRatio(
                snapshots: viewModel.bundle.allSnapshots,
                focus: viewModel.bundle.preferences.menuBarFocus,
                mode: viewModel.bundle.preferences.displayMode
            )
        ) {
            image.isTemplate = true
            button.image = image
        }

        if let percentageText = viewModel.menuBarPercentageText {
            button.imagePosition = .imageLeading
            button.title = " \(percentageText)"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.setAccessibilityLabel("GQuota \(percentageText)")
        } else {
            button.imagePosition = .imageOnly
            button.title = ""
            button.setAccessibilityLabel("GQuota")
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        if let panel = popoverPanel, panel.isVisible {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        ensurePopoverPanel()
        guard let panel = popoverPanel, let hostingView else { return }

        let size = hostingView.fittingSize
        if size.width > 0, size.height > 0 {
            positionPopover(panel: panel, size: size, preserveTopRight: false)
        }

        panel.makeKeyAndOrderFront(nil)
        installDismissMonitors()
    }

    func closePopover() {
        popoverPanel?.orderOut(nil)
        removeDismissMonitors()
    }

    private func ensurePopoverPanel() {
        guard popoverPanel == nil else { return }

        let panel = MenuBarPopoverPanel(
            contentRect: NSRect(x: 0, y: 0, width: 332, height: 420),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .popUpMenu
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true

        let root = LiveMenuBarPopoverRoot(
            viewModel: viewModel,
            onOpenSignIn: { [weak self] in self?.openSignIn() },
            onSignOut: { [weak self] in
                self?.closeSignInWindow()
                self?.viewModel.signOutGoogle()
            },
            onOpenSettings: { [weak self] in self?.openSettings() }
        )

        let hosting = AutoSizingPopoverHostingView(rootView: root)
        hosting.onFittingSizeChanged = { [weak self, weak panel] newSize in
            guard let self, let panel, panel.isVisible,
                  newSize.width > 0, newSize.height > 0 else { return }
            self.positionPopover(panel: panel, size: newSize, preserveTopRight: true)
        }

        panel.contentView = hosting
        popoverPanel = panel
        hostingView = hosting
    }

    private func positionPopover(panel: NSPanel, size: NSSize, preserveTopRight: Bool) {
        let screenFrame: NSRect
        let anchorMaxY: CGFloat
        let targetOriginX: CGFloat

        if preserveTopRight {
            let currentFrame = panel.frame
            screenFrame = (panel.screen ?? NSScreen.main)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            anchorMaxY = currentFrame.maxY
            targetOriginX = currentFrame.maxX - size.width
        } else if let button = statusItem?.button, let buttonWindow = button.window {
            let buttonRectInWindow = button.convert(button.bounds, to: nil)
            let buttonScreenRect = buttonWindow.convertToScreen(buttonRectInWindow)
            screenFrame = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            anchorMaxY = buttonScreenRect.minY - 4
            targetOriginX = buttonScreenRect.midX - (size.width / 2)
        } else {
            screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            anchorMaxY = screenFrame.maxY - 8
            targetOriginX = screenFrame.maxX - size.width - 8
        }

        let clampedX = max(screenFrame.minX + 8, min(targetOriginX, screenFrame.maxX - size.width - 8))
        let clampedY = max(screenFrame.minY + 8, anchorMaxY - size.height)
        let newFrame = NSRect(x: round(clampedX), y: round(clampedY), width: ceil(size.width), height: ceil(size.height))

        if abs(panel.frame.origin.x - newFrame.origin.x) > 0.5
            || abs(panel.frame.origin.y - newFrame.origin.y) > 0.5
            || abs(panel.frame.width - newFrame.width) > 0.5
            || abs(panel.frame.height - newFrame.height) > 0.5 {
            panel.setFrame(newFrame, display: true)
        }
    }

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover()
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let eventWindowNumber = event.windowNumber
            MainActor.assumeIsolated {
                guard let self, let panel = self.popoverPanel, panel.isVisible else { return }
                if eventWindowNumber == panel.windowNumber {
                    return
                }
                if let buttonWindow = self.statusItem?.button?.window, eventWindowNumber == buttonWindow.windowNumber {
                    return
                }
                if let settingsWindow = self.settingsWindow, settingsWindow.isVisible, eventWindowNumber == settingsWindow.windowNumber {
                    return
                }
                if let signInWindow = self.signInWindow, signInWindow.isVisible, eventWindowNumber == signInWindow.windowNumber {
                    return
                }
                self.closePopover()
            }
            return event
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let shouldConsume = MainActor.assumeIsolated {
                if keyCode == 53,
                   let panel = self?.popoverPanel,
                   panel.isVisible,
                   panel.isKeyWindow {
                    self?.closePopover()
                    return true
                }
                return false
            }
            return shouldConsume ? nil : event
        }
    }

    private func removeDismissMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    func openSettings() {
        if settingsWindow == nil {
            let rootView = SettingsView(
                viewModel: viewModel,
                updater: updater,
                onOpenSignIn: { [weak self] in self?.openSignIn() },
                onSignOut: { [weak self] in
                    self?.closeSignInWindow()
                    self?.viewModel.signOutGoogle()
                }
            )
            let hosting = AutoSizingSettingsHostingView(rootView: rootView)
            hosting.layoutSubtreeIfNeeded()
            let initialSize = hosting.fittingSize
            let initialWidth = max(520, ceil(initialSize.width))
            let initialHeight = max(260, ceil(initialSize.height > 0 ? initialSize.height : 430))

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: initialWidth, height: initialHeight),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.contentView = hosting
            window.title = GQuotaL10n.string(.settingsWindowTitle)
            window.isReleasedWhenClosed = false
            window.identifier = NSUserInterfaceItemIdentifier("settings")

            hosting.onFittingSizeChanged = { [weak window] newSize in
                guard let window, newSize.width > 0, newSize.height > 0 else { return }
                let targetContentSize = NSSize(width: 520, height: ceil(newSize.height))
                let targetFrameSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: targetContentSize)).size
                let currentFrame = window.frame
                guard abs(currentFrame.width - targetFrameSize.width) > 1
                    || abs(currentFrame.height - targetFrameSize.height) > 1 else {
                    return
                }
                var updatedFrame = currentFrame
                let currentTopY = currentFrame.maxY
                updatedFrame.size = targetFrameSize
                updatedFrame.origin.y = currentTopY - targetFrameSize.height
                if let visibleFrame = (window.screen ?? NSScreen.main)?.visibleFrame {
                    updatedFrame.origin.y = max(visibleFrame.minY + 8, min(updatedFrame.origin.y, visibleFrame.maxY - targetFrameSize.height))
                }
                window.setFrame(updatedFrame, display: true, animate: window.isVisible)
            }

            settingsWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func openSignIn() {
        if signInWindow == nil {
            let rootView = GoogleSignInWindowView(
                sessionStore: viewModel.sessionStore,
                onSessionEstablished: { [weak self] in
                    self?.viewModel.handleSignInCompleted()
                },
                onClose: { [weak self] in
                    self?.closeSignInWindow()
                }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: rootView))
            window.title = GQuotaL10n.string(.signInWindowTitle)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 560, height: 700))
            window.isReleasedWhenClosed = false
            window.identifier = NSUserInterfaceItemIdentifier("google-signin")
            signInWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        signInWindow?.makeKeyAndOrderFront(nil)
    }

    func closeSignInWindow() {
        signInWindow?.close()
    }
}
