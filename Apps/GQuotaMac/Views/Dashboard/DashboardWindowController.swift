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
        enforceMinimumSize(on: window)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // AppKit / SwiftUI NavigationSplitView resets window.minSize to (0, 0) during makeKeyAndOrderFront.
        enforceMinimumSize(on: window)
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
        enforceMinimumSize(on: win)

        self.window = win
    }

    private func enforceMinimumSize(on window: NSWindow) {
        let target = Self.minimumSize
        guard window.minSize != target else { return }

        window.minSize = target
        let actual = window.minSize
        // AppKit adds the legacy titlebar height offset (+24 pt on macOS 15) when setting `minSize`
        // on a `.fullSizeContentView` + unified toolbar window hosting `NavigationSplitView`.
        // Compensate dynamically from the observed delta instead of hardcoding a constant.
        if actual != target {
            let deltaWidth = actual.width - target.width
            let deltaHeight = actual.height - target.height
            if deltaWidth >= 0, deltaHeight >= 0 {
                window.minSize = NSSize(
                    width: max(0, target.width - deltaWidth),
                    height: max(0, target.height - deltaHeight)
                )
                // If AppKit applies any remaining non-linear offset, windowWillResize clamps interactive resizing.
            }
        }
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(
            width: max(Self.minimumSize.width, frameSize.width),
            height: max(Self.minimumSize.height, frameSize.height)
        )
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Hide rather than terminate the LSUIElement menu bar app
        sender.orderOut(nil)
        return false
    }
}
