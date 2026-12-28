import Foundation
import Testing
@testable import OpenShelf

struct AppEnvironmentTests {
    @Test func devBundleIdentityStaysIsolatedFromOfficialApp() {
        #expect(AppEnvironment.resolveBundleIdentifier(infoBundleIdentifier: "dev.jqbuilds.OpenShelfDev", environment: [:]) == "dev.jqbuilds.OpenShelfDev")
        #expect(AppEnvironment.resolveBundleIdentifier(infoBundleIdentifier: "com.apple.swiftpm.testing", environment: [:]) == AppEnvironment.officialBundleIdentifier)
        #expect(AppEnvironment.resolveBundleIdentifier(infoBundleIdentifier: nil, environment: ["OPENSHELF_BUNDLE_ID": "dev.custom.Test"]) == "dev.custom.Test")
    }

    @Test func devSupportDirectorySupportsFolderAndEnvOverride() {
        let custom = AppEnvironment.resolveSupportDirectory(
            environment: ["OPENSHELF_SUPPORT_DIR": "/tmp/openshelf-qa-store"],
            supportFolderName: "OpenShelf-Dev"
        )
        #expect(custom.path == "/tmp/openshelf-qa-store")

        let named = AppEnvironment.resolveSupportDirectory(
            environment: [:],
            supportFolderName: "OpenShelf-Dev"
        )
        #expect(named.lastPathComponent == "OpenShelf-Dev")
        #expect(named.path.contains("/Application Support/OpenShelf-Dev"))
    }

    @Test func devPlistIsIndependentOfOfficialBundleID() throws {
        let plist = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Support/Info-Dev.plist")
        let info = try #require(NSDictionary(contentsOf: plist))
        let devID = try #require(info["CFBundleIdentifier"] as? String)
        #expect(devID != AppEnvironment.officialBundleIdentifier)
        #expect(info["OpenShelfSupportFolder"] as? String == "OpenShelf-Dev")
        #expect(info["OpenShelfDisableAutoUpdate"] as? Bool == true)
    }
}
