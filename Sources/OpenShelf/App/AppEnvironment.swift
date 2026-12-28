import Foundation

/// Centralizes app bundle identity, support storage paths, and dev-build switches
/// so FoldShelf (`dev.jqbuilds.FoldShelf`) and FoldShelf Dev (`dev.jqbuilds.FoldShelfDev`)
/// stay cleanly isolated from upstream OpenShelf and from each other.
enum AppEnvironment: Sendable {
    static let officialBundleIdentifier = "dev.jqbuilds.FoldShelf"
    static let officialSupportFolderName = "FoldShelf"

    /// Active bundle identifier for preferences, caches, and logging.
    /// Falls back to the official identifier inside test runners (`swift test`).
    static var bundleIdentifier: String {
        resolveBundleIdentifier(
            infoBundleIdentifier: Bundle.main.bundleIdentifier,
            environment: ProcessInfo.processInfo.environment
        )
    }

    /// Folder name under `~/Library/Application Support` (e.g. `FoldShelf` or `FoldShelf-Dev`).
    static var supportFolderName: String {
        if let configured = Bundle.main.object(forInfoDictionaryKey: "OpenShelfSupportFolder") as? String,
           !configured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return configured
        }
        return officialSupportFolderName
    }

    /// Root Application Support directory for this app instance.
    /// Set `OPENSHELF_SUPPORT_DIR` to isolate QA runs into a custom directory.
    static var supportDirectory: URL {
        resolveSupportDirectory(
            environment: ProcessInfo.processInfo.environment,
            supportFolderName: supportFolderName
        )
    }

    /// Display name of the running app bundle (`FoldShelf` or `FoldShelf Dev`).
    static var displayName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? "FoldShelf"
    }

    /// Whether this instance is an isolated development/testing build.
    static var isDevBuild: Bool {
        bundleIdentifier != officialBundleIdentifier
    }

    /// Whether Sparkle automatic updates should start (enabled in FoldShelf release builds; disabled in dev builds).
    static var isAutoUpdateEnabled: Bool {
        if let disabled = Bundle.main.object(forInfoDictionaryKey: "OpenShelfDisableAutoUpdate") as? Bool, disabled {
            return false
        }
        return !isDevBuild
    }

    /// Whether the guided tour may auto-open on first launch.
    static var allowsFirstLaunchTour: Bool {
        if ProcessInfo.processInfo.environment["OPENSHELF_SKIP_TOUR"] == "1" {
            return false
        }
        if let disabled = Bundle.main.object(forInfoDictionaryKey: "OpenShelfDisableFirstLaunchTour") as? Bool, disabled {
            return false
        }
        return true
    }

    static func resolveBundleIdentifier(
        infoBundleIdentifier: String?,
        environment: [String: String]
    ) -> String {
        if let override = environment["OPENSHELF_BUNDLE_ID"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            return override
        }
        guard let id = infoBundleIdentifier,
              !id.isEmpty,
              !id.hasPrefix("com.apple.dt."),
              !id.hasPrefix("com.apple.swiftpm")
        else {
            return officialBundleIdentifier
        }
        return id
    }

    static func resolveSupportDirectory(
        environment: [String: String],
        supportFolderName: String,
        fileManager: FileManager = .default
    ) -> URL {
        if let override = environment["OPENSHELF_SUPPORT_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true).standardizedFileURL
        }
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent(supportFolderName, isDirectory: true)
    }
}
