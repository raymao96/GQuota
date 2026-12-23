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
            CommandGroup(replacing: .appInfo) {
                Button(GQuotaL10n.string(.menuAboutGQuota)) {
                    let delegate = appDelegate
                    Task { @MainActor in
                        delegate.openAboutPanel()
                    }
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button(GQuotaL10n.string(.popoverSettings)) {
                    let delegate = appDelegate
                    Task { @MainActor in
                        delegate.openSettings()
                    }
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(after: .appSettings) {
                Button(GQuotaL10n.string(.popoverOpenDashboard)) {
                    let delegate = appDelegate
                    Task { @MainActor in
                        delegate.openDashboard()
                    }
                }
                .keyboardShortcut("d", modifiers: .command)
            }
        }
    }
}

@MainActor
final class GQuotaAppDelegate: NSObject, NSApplicationDelegate {
    let viewModel: QuotaAppViewModel
    private(set) var updaterController: AppUpdaterController?
    private(set) var launchAtLoginController: LaunchAtLoginController
    private var menuBarController: MenuBarPanelController?
    private var dockObservation: AnyCancellable?
    private var dockIconObservation: AnyCancellable?
    private var lastAppliedActivationPolicy: NSApplication.ActivationPolicy?
    private var lastAppliedDockIconStyle: DockIconStyle?
    private let applyActivationPolicy: (NSApplication.ActivationPolicy) -> Void
    private let applyDockIcon: (DockIconStyle) -> Void

    override convenience init() {
        self.init(
            viewModel: Self.makeDefaultViewModel(),
            applyActivationPolicy: { policy in
                NSApp.setActivationPolicy(policy)
            },
            applyDockIcon: { style in
                Self.applySystemDockIcon(style)
            }
        )
    }

    static func dockIconImage(for style: DockIconStyle) -> NSImage? {
        NSImage(named: NSImage.Name(style.assetName))
            ?? NSImage(named: NSImage.applicationIconName)
    }

    static func applySystemDockIcon(_ style: DockIconStyle) {
        if style == .classic {
            NSApplication.shared.applicationIconImage = nil
        } else if let image = NSImage(named: NSImage.Name(style.assetName)) {
            NSApplication.shared.applicationIconImage = image
        } else {
            NSApplication.shared.applicationIconImage = nil
        }
    }

    private static func makeDefaultViewModel() -> QuotaAppViewModel {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            let testDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("GQuotaTestHost-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
            let sessionStore = GoogleSessionStore(websiteDataStore: .nonPersistent())
            return QuotaAppViewModel(
                sessionStore: sessionStore,
                snapshotStore: AppGroupSnapshotStore(overrideDirectoryURL: testDir),
                historyStore: UsageHistoryStore(baseDirectoryURL: testDir.appendingPathComponent("History", isDirectory: true)),
                geminiAdapter: GeminiWebAdapterV1(sessionStore: sessionStore),
                antigravityAdapter: AntigravityWebAdapterV1(sessionStore: sessionStore),
                startSideEffects: false
            )
        }
        return QuotaAppViewModel()
    }

    init(
        viewModel: QuotaAppViewModel,
        updaterController: AppUpdaterController? = nil,
        launchAtLoginController: LaunchAtLoginController = .shared,
        applyActivationPolicy: @escaping (NSApplication.ActivationPolicy) -> Void = { policy in
            NSApp.setActivationPolicy(policy)
        },
        applyDockIcon: @escaping (DockIconStyle) -> Void = { style in
            GQuotaAppDelegate.applySystemDockIcon(style)
        }
    ) {
        self.viewModel = viewModel
        self.updaterController = updaterController
        self.launchAtLoginController = launchAtLoginController
        self.applyActivationPolicy = applyActivationPolicy
        self.applyDockIcon = applyDockIcon
        super.init()
    }

    var isDashboardWindowVisible: Bool {
        menuBarController?.isDashboardWindowVisible ?? false
    }

    var dashboardWindow: NSWindow? {
        menuBarController?.dashboardWindow
    }

    var dashboardSelection: DashboardNavItem? {
        menuBarController?.dashboardSelection
    }

    nonisolated static func isDashboardDeepLink(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "gquota" else { return false }
        let host = url.host?.lowercased() ?? ""
        let path = url.path.lowercased()
        return host == "dashboard" || (host.isEmpty && (path == "/dashboard" || path == "dashboard"))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let updater = updaterController ?? AppUpdaterController()
        self.updaterController = updater
        let controller = menuBarController ?? MenuBarPanelController(
            viewModel: viewModel,
            updater: updater,
            launchAtLogin: launchAtLoginController
        )
        self.menuBarController = controller
        controller.start()

        syncActivationPolicy(showInDock: viewModel.bundle.preferences.showInDock)
        syncDockIcon(style: viewModel.bundle.preferences.dockIconStyle)
        observeDockPreference()

        if viewModel.bundle.preferences.showInDock {
            openDashboard()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag || !(menuBarController?.isDashboardWindowVisible ?? false) {
            openDashboard()
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        _ = handleOpenURLs(urls)
    }

    @discardableResult
    func handleOpenURLs(_ urls: [URL]) -> Bool {
        guard urls.contains(where: Self.isDashboardDeepLink) else {
            return false
        }
        openDashboard()
        return true
    }

    func openAboutPanel() {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
        if let icon = Self.dockIconImage(for: viewModel.bundle.preferences.dockIconStyle) {
            options[.applicationIcon] = icon
        }
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    func openSettings() {
        ensureMenuBarController()
        menuBarController?.openSettings()
    }

    func openDashboard() {
        ensureMenuBarController()
        menuBarController?.openDashboard()
    }

    func tearDownForTesting() {
        dockObservation?.cancel()
        dockObservation = nil
        dockIconObservation?.cancel()
        dockIconObservation = nil
        menuBarController?.tearDownForTesting()
        menuBarController = nil
    }

    private func observeDockPreference() {
        dockObservation?.cancel()
        dockObservation = viewModel.$bundle
            .map(\.preferences.showInDock)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] showInDock in
                self?.syncActivationPolicy(showInDock: showInDock)
            }

        dockIconObservation?.cancel()
        dockIconObservation = viewModel.$bundle
            .map(\.preferences.dockIconStyle)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] style in
                self?.syncDockIcon(style: style)
            }
    }

    private func syncActivationPolicy(showInDock: Bool) {
        let targetPolicy: NSApplication.ActivationPolicy = showInDock ? .regular : .accessory
        guard lastAppliedActivationPolicy != targetPolicy else { return }
        lastAppliedActivationPolicy = targetPolicy
        applyActivationPolicy(targetPolicy)
        if showInDock, lastAppliedDockIconStyle != nil {
            syncDockIcon(style: viewModel.bundle.preferences.dockIconStyle, force: true)
        }
    }

    private func syncDockIcon(style: DockIconStyle, force: Bool = false) {
        guard force || lastAppliedDockIconStyle != style else { return }
        lastAppliedDockIconStyle = style
        applyDockIcon(style)
    }

    private func ensureMenuBarController() {
        if menuBarController == nil {
            let updater = updaterController ?? AppUpdaterController()
            self.updaterController = updater
            menuBarController = MenuBarPanelController(
                viewModel: viewModel,
                updater: updater,
                launchAtLogin: launchAtLoginController
            )
        }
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


private struct LiveMenuBarPopoverRoot: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    var onOpenSignIn: () -> Void
    var onSignOut: () -> Void
    var onOpenSettings: () -> Void
    var onOpenDashboard: () -> Void

    var body: some View {
        let isLocalModeRefresh = !viewModel.bundle.preferences.syncCloudQuotas
            || (!viewModel.bundle.isSignedIn
                && (viewModel.isLocalOnlyMode
                    || (viewModel.bundle.gemini.dataSource == .authRequired
                        && viewModel.bundle.antigravity.dataSource == .authRequired)))
        MenuBarPopoverContentView(
            bundle: viewModel.bundle,
            isRefreshing: isLocalModeRefresh ? viewModel.isRescanningLocalArchive : viewModel.isRefreshing,
            isRefreshingGemini: viewModel.isRefreshingGemini,
            isRefreshingAntigravity: viewModel.isRefreshingAntigravity,
            cooldownRemaining: isLocalModeRefresh ? 0 : viewModel.cooldownRemaining,
            statusMessage: viewModel.statusMessage,
            needsDirectoryAuth: viewModel.needsDirectoryAuth,
            useLiveRelativeText: false,
            isLocalOnlyMode: viewModel.isLocalOnlyMode,
            localSummary: viewModel.localPopoverSummary,
            onRefresh: {
                if isLocalModeRefresh {
                    viewModel.rescanLocalArchive(force: true)
                } else {
                    viewModel.requestManualRefresh()
                }
            },
            onSignIn: onOpenSignIn,
            onSignOut: onSignOut,
            onAuthorizeDirectory: { viewModel.authorizeLocalGeminiDirectory() },
            onOpenSettings: onOpenSettings,
            onOpenDashboard: onOpenDashboard,
            onEnterLocalOnlyMode: { viewModel.enterLocalOnlyMode() }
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
    private let launchAtLogin: LaunchAtLoginController
    private var statusItem: NSStatusItem?
    private var popoverPanel: MenuBarPopoverPanel?
    private var hostingView: AutoSizingPopoverHostingView<LiveMenuBarPopoverRoot>?
    private var signInWindow: NSWindow?
    private var isOpeningSignIn = false
    private var dashboardController: DashboardWindowController?
    private var cancellables = Set<AnyCancellable>()
    nonisolated(unsafe) private var globalMouseMonitor: Any?
    nonisolated(unsafe) private var localMouseMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?

    init(
        viewModel: QuotaAppViewModel,
        updater: AppUpdaterController,
        launchAtLogin: LaunchAtLoginController = .shared
    ) {
        self.viewModel = viewModel
        self.updater = updater
        self.launchAtLogin = launchAtLogin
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
            onOpenSettings: { [weak self] in self?.openSettings() },
            onOpenDashboard: { [weak self] in self?.openDashboard() }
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
                if let signInWindow = self.signInWindow, signInWindow.isVisible, eventWindowNumber == signInWindow.windowNumber {
                    return
                }
                self.closePopover()
            }
            return event
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let hasCmd = event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
            let shouldConsume = MainActor.assumeIsolated {
                guard let panel = self?.popoverPanel, panel.isVisible, panel.isKeyWindow else {
                    return false
                }
                if keyCode == 53 {
                    self?.closePopover()
                    return true
                }
                // ⌘D opens Dashboard from popover
                if hasCmd && keyCode == 2 {
                    self?.openDashboard()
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

    var isDashboardWindowVisible: Bool {
        dashboardController?.isWindowVisible ?? false
    }

    var dashboardWindow: NSWindow? {
        dashboardController?.window
    }

    var dashboardSelection: DashboardNavItem? {
        dashboardController?.navigationState.selection
    }

    func openDashboard(initialTab: DashboardNavItem? = nil) {
        closePopover()
        if dashboardController == nil {
            dashboardController = DashboardWindowController(
                viewModel: viewModel,
                updater: updater,
                launchAtLogin: launchAtLogin,
                onOpenSettings: { [weak self] in self?.openSettings() },
                onOpenSignIn: { [weak self] in self?.openSignIn() },
                onSignOut: { [weak self] in
                    self?.closeSignInWindow()
                    self?.viewModel.signOutGoogle()
                }
            )
        }
        dashboardController?.showAndActivate(initialTab: initialTab)
    }

    func tearDownForTesting() {
        removeDismissMonitors()
        cancellables.removeAll()
        popoverPanel?.orderOut(nil)
        popoverPanel?.close()
        popoverPanel = nil
        hostingView = nil
        signInWindow?.orderOut(nil)
        signInWindow?.close()
        signInWindow = nil
        dashboardController?.closeForTesting()
        dashboardController = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    func openSettings() {
        openDashboard(initialTab: .settings)
    }

    func openSignIn() {
        if let existingWindow = signInWindow, existingWindow.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            existingWindow.makeKeyAndOrderFront(nil)
            return
        }
        guard !isOpeningSignIn else { return }
        isOpeningSignIn = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isOpeningSignIn = false }
            await self.viewModel.waitForPendingSignOut()
            self.presentFreshSignInWindow()
        }
    }

    private func presentFreshSignInWindow() {
        closeSignInWindow()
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
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 560, height: 700))
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("google-signin")
        signInWindow = window

        window.title = GQuotaL10n.string(.signInWindowTitle)

        // When opened from Dashboard / Settings (not from the Menu Bar popover),
        // center the Sign-In window over the Dashboard window (or screen center).
        let isPopoverVisible = popoverPanel?.isVisible == true
        if !isPopoverVisible {
            if let dashWin = dashboardController?.window, dashWin.isVisible {
                let dashFrame = dashWin.frame
                let winSize = window.frame.size
                let screenFrame = (dashWin.screen ?? NSScreen.main)?.visibleFrame
                    ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
                let rawX = dashFrame.midX - winSize.width / 2
                let rawY = dashFrame.midY - winSize.height / 2
                let clampedX = max(screenFrame.minX + 8, min(rawX, screenFrame.maxX - winSize.width - 8))
                let clampedY = max(screenFrame.minY + 8, min(rawY, screenFrame.maxY - winSize.height - 8))
                window.setFrameOrigin(NSPoint(x: round(clampedX), y: round(clampedY)))
            } else {
                window.center()
            }
        }

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func closeSignInWindow() {
        guard let window = signInWindow else { return }
        window.contentViewController = nil
        window.orderOut(nil)
        window.close()
        signInWindow = nil
    }
}
