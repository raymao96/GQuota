import AppKit
import Combine
import Foundation
import GQuotaCore

#if ENABLE_SPARKLE
import Sparkle
#endif

@MainActor
final class AppUpdaterController: NSObject, ObservableObject {
    let isSupported: Bool

    @Published private(set) var canCheckForUpdates: Bool = false

    var currentShortVersion: String {
        Self.trimmedNonEmptyInfoValue(forKey: "CFBundleShortVersionString", fallback: "1.0.0")
    }

    var currentBuildVersion: String {
        Self.trimmedNonEmptyInfoValue(forKey: "CFBundleVersion", fallback: "1")
    }

    var currentVersionDisplay: String {
        "v\(currentShortVersion) (Build \(currentBuildVersion))"
    }

    private static var isRunningUnderXCTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private static func trimmedNonEmptyInfoValue(forKey key: String, fallback: String) -> String {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            return fallback
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

#if ENABLE_SPARKLE
    private var updaterController: SPUStandardUpdaterController?
    private var canCheckCancellable: AnyCancellable?
    private var autoCheckCancellable: AnyCancellable?

    var automaticallyChecksForUpdates: Bool {
        get {
            updaterController?.updater.automaticallyChecksForUpdates ?? false
        }
        set {
            guard let updater = updaterController?.updater else { return }
            updater.automaticallyChecksForUpdates = newValue
            objectWillChange.send()
        }
    }

    init(
        startUpdater: Bool = !AppUpdaterController.isRunningUnderXCTest,
        isSupportedOverride: Bool? = nil,
        previewCanCheckForUpdates: Bool? = nil
    ) {
        let supported = isSupportedOverride ?? true
        self.isSupported = supported
        super.init()

        guard supported else {
            self.canCheckForUpdates = false
            return
        }

        let controller = SPUStandardUpdaterController(
            startingUpdater: startUpdater,
            updaterDelegate: self,
            userDriverDelegate: self
        )
        self.updaterController = controller
        self.canCheckForUpdates = previewCanCheckForUpdates ?? controller.updater.canCheckForUpdates

        if previewCanCheckForUpdates == nil {
            canCheckCancellable = controller.updater
                .publisher(for: \.canCheckForUpdates)
                .receive(on: RunLoop.main)
                .sink { [weak self] canCheck in
                    self?.canCheckForUpdates = canCheck
                }
        }

        autoCheckCancellable = controller.updater
            .publisher(for: \.automaticallyChecksForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
    }

    static func unsupportedStub() -> AppUpdaterController {
        AppUpdaterController(startUpdater: false, isSupportedOverride: false)
    }

    func checkForUpdates() {
        guard isSupported, let controller = updaterController else { return }
        activateForUpdaterUI()
        controller.checkForUpdates(nil)
    }

    private func activateForUpdaterUI() {
        NSApp.activate(ignoringOtherApps: true)
    }
#else
    var automaticallyChecksForUpdates: Bool {
        get { false }
        set {}
    }

    init(
        startUpdater: Bool = false,
        isSupportedOverride: Bool? = nil,
        previewCanCheckForUpdates: Bool? = nil
    ) {
        self.isSupported = false
        super.init()
    }

    static func unsupportedStub() -> AppUpdaterController {
        AppUpdaterController(startUpdater: false, isSupportedOverride: false)
    }

    func checkForUpdates() {}
#endif
}

#if ENABLE_SPARKLE
extension AppUpdaterController: SPUUpdaterDelegate {
    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        let isUserInitiated = (error as NSError).userInfo[SPUNoUpdateFoundUserInitiatedKey] as? Bool ?? false
        if isUserInitiated {
            activateForUpdaterUI()
        }
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        activateForUpdaterUI()
    }
}

extension AppUpdaterController: SPUStandardUserDriverDelegate {
    nonisolated func standardUserDriverWillShowModalAlert() {
        Task { @MainActor [weak self] in
            self?.activateForUpdaterUI()
        }
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        if handleShowingUpdate || state.userInitiated {
            Task { @MainActor [weak self] in
                self?.activateForUpdaterUI()
            }
        }
    }
}
#endif
