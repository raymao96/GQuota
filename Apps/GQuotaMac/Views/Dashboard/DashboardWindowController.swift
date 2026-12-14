import AppKit
import Combine
import SwiftUI
import GQuotaCore
import GQuotaUI

@MainActor
final class DashboardNavigationState: ObservableObject {
    @Published var selection: DashboardNavItem = .overview
}

/// Owns and manages the independent Dashboard `NSWindow` (minimum `1020x680`, frame memory, hide-on-close).
@MainActor
final class DashboardWindowController: NSObject, NSWindowDelegate {
    static let defaultSize = NSSize(width: 1180, height: 790)
    static let minimumSize = NSSize(width: 1020, height: 680)
    static let frameAutosaveName = "GQuotaDashboardWindow"

    private let viewModel: QuotaAppViewModel
    private let updater: AppUpdaterController
    private let launchAtLogin: LaunchAtLoginController
    private let onOpenSettings: () -> Void
    private let onOpenSignIn: () -> Void
    private let onSignOut: () -> Void
    let navigationState = DashboardNavigationState()
    private(set) var window: NSWindow?

    init(
        viewModel: QuotaAppViewModel,
        updater: AppUpdaterController = .unsupportedStub(),
        launchAtLogin: LaunchAtLoginController = .shared,
        onOpenSettings: @escaping () -> Void,
        onOpenSignIn: @escaping () -> Void,
        onSignOut: @escaping () -> Void = {}
    ) {
        self.viewModel = viewModel
        self.updater = updater
        self.launchAtLogin = launchAtLogin
        self.onOpenSettings = onOpenSettings
        self.onOpenSignIn = onOpenSignIn
        self.onSignOut = onSignOut
        super.init()
    }

    var isWindowVisible: Bool {
        window?.isVisible == true
    }

    func showAndActivate(initialTab: DashboardNavItem? = nil) {
        if let initialTab {
            navigationState.selection = initialTab
        }
        ensureWindow()
        guard let window else { return }
        window.minSize = Self.minimumSize
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func closeForTesting() {
        window?.orderOut(nil)
        window?.close()
        window = nil
    }

    private func ensureWindow() {
        guard window == nil else { return }

        let rootView = DashboardRootView(
            viewModel: viewModel,
            updater: updater,
            launchAtLogin: launchAtLogin,
            navigationState: navigationState,
            onOpenSettings: onOpenSettings,
            onOpenSignIn: onOpenSignIn,
            onSignOut: onSignOut
        )
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = []

        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.contentViewController = hostingController
        win.title = GQuotaL10n.string(.dashboardWindowTitle)
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.toolbarStyle = .unified
        win.minSize = Self.minimumSize
        win.isReleasedWhenClosed = false
        win.identifier = NSUserInterfaceItemIdentifier("gquota-dashboard")
        win.delegate = self

        let restored = win.setFrameUsingName(Self.frameAutosaveName)
        if !restored {
            win.setContentSize(Self.defaultSize)
            win.center()
        } else {
            // Ensure restored frame respects minimum dimensions
            var frame = win.frame
            frame.size.width = max(Self.minimumSize.width, frame.size.width)
            frame.size.height = max(Self.minimumSize.height, frame.size.height)
            win.setFrame(frame, display: false)
        }
        win.setFrameAutosaveName(Self.frameAutosaveName)

        self.window = win
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Hide rather than terminate the LSUIElement menu bar app
        sender.orderOut(nil)
        return false
    }
}
