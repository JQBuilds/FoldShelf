import Foundation
import Testing
@testable import OpenShelf

struct AppEnvironmentTests {
    @Test func devBundleIdentityStaysIsolatedFromOfficialApp() {
        #expect(AppEnvironment.resolveBundleIdentifier(infoBundleIdentifier: "dev.jqbuilds.FoldShelfDev", environment: [:]) == "dev.jqbuilds.FoldShelfDev")
        #expect(AppEnvironment.resolveBundleIdentifier(infoBundleIdentifier: "com.apple.swiftpm.testing", environment: [:]) == AppEnvironment.officialBundleIdentifier)
        #expect(AppEnvironment.resolveBundleIdentifier(infoBundleIdentifier: nil, environment: ["OPENSHELF_BUNDLE_ID": "dev.custom.Test"]) == "dev.custom.Test")
    }

    @Test func devSupportDirectorySupportsFolderAndEnvOverride() {
        let custom = AppEnvironment.resolveSupportDirectory(
            environment: ["OPENSHELF_SUPPORT_DIR": "/tmp/foldshelf-qa-store"],
            supportFolderName: "FoldShelf-Dev"
        )
        #expect(custom.path == "/tmp/foldshelf-qa-store")

        let named = AppEnvironment.resolveSupportDirectory(
            environment: [:],
            supportFolderName: "FoldShelf-Dev"
        )
        #expect(named.lastPathComponent == "FoldShelf-Dev")
        #expect(named.path.contains("/Application Support/FoldShelf-Dev"))
    }

    @Test func releaseAndDevPlistsAreProperlyConfigured() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

        let releaseInfo = try #require(NSDictionary(contentsOf: root.appendingPathComponent("Support/Info.plist")))
        #expect(releaseInfo["CFBundleIdentifier"] as? String == "dev.jqbuilds.FoldShelf")
        #expect(releaseInfo["CFBundleDisplayName"] as? String == "FoldShelf")
        #expect(releaseInfo["SUFeedURL"] as? String == "https://raw.githubusercontent.com/JQBuilds/FoldShelf/appcast/appcast.xml")
        #expect((releaseInfo["SUPublicEDKey"] as? String)?.isEmpty == false)

        let devInfo = try #require(NSDictionary(contentsOf: root.appendingPathComponent("Support/Info-Dev.plist")))
        let devID = try #require(devInfo["CFBundleIdentifier"] as? String)
        #expect(devID != AppEnvironment.officialBundleIdentifier)
        #expect(devInfo["OpenShelfSupportFolder"] as? String == "FoldShelf-Dev")
        #expect(devInfo["OpenShelfDisableAutoUpdate"] as? Bool == true)
    }
}
