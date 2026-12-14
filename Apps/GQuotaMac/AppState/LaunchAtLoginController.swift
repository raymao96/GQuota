import AppKit
import Foundation
import ServiceManagement

/// Normalized registration status of `SMAppService.mainApp` for Launch at Login.
public enum LaunchAtLoginStatus: Equatable, Sendable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound

    public init(serviceStatus: SMAppService.Status) {
        switch serviceStatus {
        case .enabled:
            self = .enabled
        case .requiresApproval:
            self = .requiresApproval
        case .notRegistered:
            self = .notRegistered
        case .notFound:
            self = .notFound
        @unknown default:
            self = .notRegistered
        }
    }

    public var isOn: Bool {
        self == .enabled || self == .requiresApproval
    }
}

/// Protocol abstracting `SMAppService.mainApp` so Launch at Login behavior can be unit-tested deterministically.
public protocol LaunchAtLoginManaging: Sendable {
    var currentStatus: LaunchAtLoginStatus { get }
    func register() throws
    func unregister() throws
    func openSystemSettingsLoginItems()
}

/// Live `ServiceManagement` adapter backed by `SMAppService.mainApp` (macOS 14+, App Sandbox & App Store compatible).
public struct SystemLaunchAtLoginManager: LaunchAtLoginManaging {
    public init() {}

    public var currentStatus: LaunchAtLoginStatus {
        LaunchAtLoginStatus(serviceStatus: SMAppService.mainApp.status)
    }

    public func register() throws {
        try SMAppService.mainApp.register()
    }

    public func unregister() throws {
        try SMAppService.mainApp.unregister()
    }

    public func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

/// Observable Launch at Login controller whose source of truth is `SMAppService.mainApp.status`.
@MainActor
public final class LaunchAtLoginController: ObservableObject {
    public static let shared = LaunchAtLoginController()

    @Published public private(set) var status: LaunchAtLoginStatus
    @Published public private(set) var errorMessage: String?

    private let manager: any LaunchAtLoginManaging
    nonisolated(unsafe) private var activeObserver: NSObjectProtocol?

    public init(
        manager: any LaunchAtLoginManaging = SystemLaunchAtLoginManager(),
        observeAppActivation: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    ) {
        self.manager = manager
        self.status = manager.currentStatus
        if observeAppActivation {
            activeObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshStatus()
                }
            }
        }
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    public var isEnabled: Bool {
        status.isOn
    }

    public func refreshStatus() {
        status = manager.currentStatus
    }

    public func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled {
                try manager.register()
            } else {
                try manager.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        status = manager.currentStatus
    }

    public func openSystemSettings() {
        manager.openSystemSettingsLoginItems()
    }
}
