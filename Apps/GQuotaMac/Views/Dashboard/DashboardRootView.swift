import SwiftUI
import AppKit
import UniformTypeIdentifiers
import GQuotaCore
import GQuotaUI

/// Live macOS Dashboard root view wiring `QuotaAppViewModel`, `AppUpdaterController`,
/// and `NSSavePanel` exports into `GQuotaUI.DashboardShellView`.
struct DashboardRootView: View {
    @ObservedObject var viewModel: QuotaAppViewModel
    @ObservedObject var updater: AppUpdaterController
    @ObservedObject var launchAtLogin: LaunchAtLoginController
    @ObservedObject var navigationState: DashboardNavigationState
    var onOpenSettings: () -> Void
    var onOpenSignIn: () -> Void
    var onSignOut: () -> Void

    init(
        viewModel: QuotaAppViewModel,
        updater: AppUpdaterController,
        launchAtLogin: LaunchAtLoginController = .shared,
        navigationState: DashboardNavigationState,
        onOpenSettings: @escaping () -> Void,
        onOpenSignIn: @escaping () -> Void,
        onSignOut: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.updater = updater
        self.launchAtLogin = launchAtLogin
        self.navigationState = navigationState
        self.onOpenSettings = onOpenSettings
        self.onOpenSignIn = onOpenSignIn
        self.onSignOut = onSignOut
    }

    var body: some View {
        let rangeBinding = Binding<UsageDateRangeFilter>(
            get: { viewModel.selectedDateRange },
            set: { viewModel.setDateRange($0) }
        )
        let sourceBinding = Binding<UsageSourceFilter>(
            get: { viewModel.selectedSourceFilter },
            set: { viewModel.setSourceFilter($0) }
        )

        DashboardShellView(
            data: viewModel.dashboardPresentationData(),
            selection: $navigationState.selection,
            selectedRange: rangeBinding,
            selectedSource: sourceBinding,
            isLocalOnlyMode: viewModel.isLocalOnlyMode,
            onRescan: { viewModel.rescanLocalArchive(force: true) },
            onRefreshQuota: { viewModel.requestManualRefresh() },
            onExportJSON: { exportJSON() },
            onExportCSV: { exportCSV() },
            onExportScreenshot: { exportScreenshot() },
            onOpenSettings: onOpenSettings,
            onOpenSignIn: onOpenSignIn,
            onAuthorizeDirectory: { viewModel.authorizeLocalGeminiDirectory() },
            onOpenQuotasResets: { navigationState.selection = .quotasResets },
            onEnterLocalOnlyMode: { viewModel.enterLocalOnlyMode() }
        ) {
            DashboardSettingsView(
                viewModel: viewModel,
                updater: updater,
                launchAtLogin: launchAtLogin,
                onOpenSignIn: onOpenSignIn,
                onSignOut: onSignOut
            )
        }
        .frame(minWidth: DashboardWindowController.minimumSize.width, minHeight: DashboardWindowController.minimumSize.height)
    }

    private func exportJSON() {
        guard let data = viewModel.exportUsageJSONData() else { return }
        presentSavePanel(
            defaultFilename: "gquota-usage-\(dateStamp()).json",
            contentType: .json,
            data: data
        )
    }

    private func exportCSV() {
        let csv = viewModel.exportUsageCSVString()
        guard let data = csv.data(using: .utf8) else { return }
        presentSavePanel(
            defaultFilename: "gquota-usage-\(dateStamp()).csv",
            contentType: .commaSeparatedText,
            data: data
        )
    }

    private func exportScreenshot() {
        let pageSlug = navigationState.selection.rawValue
        // Brief delay lets the toolbar Export menu dismiss cleanly before capturing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeKey }),
                  let targetView = window.contentView,
                  let rep = targetView.bitmapImageRepForCachingDisplay(in: targetView.bounds) else {
                return
            }
            targetView.cacheDisplay(in: targetView.bounds, to: rep)
            guard let pngData = rep.representation(using: .png, properties: [:]) else { return }
            presentSavePanel(
                defaultFilename: "gquota-\(pageSlug)-\(dateStamp()).png",
                contentType: .png,
                data: pngData
            )
        }
    }

    private func presentSavePanel(defaultFilename: String, contentType: UTType, data: Data) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [contentType]
        panel.nameFieldStringValue = defaultFilename
        panel.canCreateDirectories = true

        let writeData: (URL) -> Void = { url in
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }

        if let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeKey }) {
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else { return }
                writeData(url)
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            writeData(url)
        }
    }

    private func dateStamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
