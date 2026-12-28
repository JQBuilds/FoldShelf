import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import OpenShelf

struct ShakeDetectorTests {
    private let start = ContinuousClock.now

    /// Feeds `(milliseconds, x, y)` samples and returns trigger timestamps (ms).
    private func run(sensitivity: ShakeSensitivity = .medium, _ points: [(Int, CGFloat, CGFloat)]) -> [Int] {
        var detector = ShakeDetector(sensitivity: sensitivity)
        var triggers: [Int] = []
        for (ms, x, y) in points {
            if detector.update(point: CGPoint(x: x, y: y), at: start + .milliseconds(ms)) {
                triggers.append(ms)
            }
        }
        return triggers
    }

    @Test func deliberateHorizontalShakeTriggers() {
        let samples: [(Int, CGFloat, CGFloat)] = [
            (0, 200, 200),
            (40, 260, 200),
            (90, 190, 202),
            (140, 265, 198),
            (190, 185, 200),
            (240, 270, 201),
            (290, 190, 200),
        ]
        #expect(!run(sensitivity: .medium, samples).isEmpty)
        #expect(!run(sensitivity: .high, samples).isEmpty)
    }

    @Test func deliberateVerticalShakeTriggers() {
        let samples: [(Int, CGFloat, CGFloat)] = [
            (0, 300, 200),
            (45, 300, 265),
            (95, 302, 190),
            (145, 298, 270),
            (195, 300, 185),
            (245, 301, 275),
            (295, 300, 190),
        ]
        #expect(!run(sensitivity: .medium, samples).isEmpty)
    }

    @Test func straightDragNeverTriggers() {
        let samples: [(Int, CGFloat, CGFloat)] = (0...20).map { (i: Int) -> (Int, CGFloat, CGFloat) in
            let x = CGFloat(100 + i * 35)
            let y = CGFloat(100 + i * 10)
            return (i * 25, x, y)
        }
        #expect(run(sensitivity: .high, samples).isEmpty)
        #expect(run(sensitivity: .medium, samples).isEmpty)
    }

    @Test func slowHesitationDragNeverTriggers() {
        // Left-right-left-right over 3.5 seconds (~90 pt/s, well below shake speed threshold).
        let samples: [(Int, CGFloat, CGFloat)] = [
            (0, 200, 200),
            (500, 250, 200),
            (1100, 195, 200),
            (1700, 255, 200),
            (2300, 190, 200),
            (2900, 260, 200),
            (3500, 190, 200),
        ]
        #expect(run(sensitivity: .high, samples).isEmpty)
        #expect(run(sensitivity: .medium, samples).isEmpty)
    }

    @Test func smallTrackpadTremorNeverTriggers() {
        let samples: [(Int, CGFloat, CGFloat)] = [
            (0, 200, 200),
            (30, 206, 200),
            (60, 198, 200),
            (90, 207, 200),
            (120, 199, 200),
            (150, 206, 200),
            (180, 199, 200),
        ]
        #expect(run(sensitivity: .high, samples).isEmpty)
    }

    @Test func lightShakeTriggersHighSensitivityButNotLow() {
        // 3 compact strokes of ~30pt: enough for .high, too gentle for .low.
        let lightShake: [(Int, CGFloat, CGFloat)] = [
            (0, 200, 200),
            (55, 232, 200),
            (110, 198, 200),
            (165, 234, 200),
            (220, 196, 200),
            (275, 232, 200),
        ]
        #expect(!run(sensitivity: .high, lightShake).isEmpty)
        #expect(run(sensitivity: .low, lightShake).isEmpty)
    }

    @Test func cooldownPreventsImmediateRepeatTrigger() {
        let doubleShake: [(Int, CGFloat, CGFloat)] = [
            (0, 200, 200), (40, 270, 200), (80, 180, 200), (120, 270, 200), (160, 180, 200), (200, 270, 200),
            // Continuing to shake immediately inside the 1.2s cooldown must not re-fire.
            (300, 180, 200), (340, 270, 200), (380, 180, 200), (420, 270, 200), (460, 180, 200), (500, 270, 200),
        ]
        #expect(run(sensitivity: .medium, doubleShake).count == 1)
    }
}

struct ShakeExclusionAndMenuBarDropTests {
    @Test func excludedBundleIDMatchingIsCaseInsensitive() {
        let excluded = ["com.figma.Desktop", "com.adobe.Photoshop"]
        #expect(ShakeExclusionMatcher.isExcluded(frontmostBundleID: "com.figma.Desktop", excludedBundleIDs: excluded))
        #expect(ShakeExclusionMatcher.isExcluded(frontmostBundleID: "COM.FIGMA.DESKTOP", excludedBundleIDs: excluded))
        #expect(!ShakeExclusionMatcher.isExcluded(frontmostBundleID: "com.apple.finder", excludedBundleIDs: excluded))
        #expect(!ShakeExclusionMatcher.isExcluded(frontmostBundleID: nil, excludedBundleIDs: excluded))
    }

    @Test func menuBarDropRouterRespectsBehaviorAndOptionOverride() {
        #expect(MenuBarDropRouter.action(hasOpenShelves: false, behavior: .addToRecentOrNew, optionHeld: false) == .createNewShelf)
        #expect(MenuBarDropRouter.action(hasOpenShelves: true, behavior: .addToRecentOrNew, optionHeld: false) == .addToRecentShelf)
        #expect(MenuBarDropRouter.action(hasOpenShelves: true, behavior: .addToRecentOrNew, optionHeld: true) == .createNewShelf)
        #expect(MenuBarDropRouter.action(hasOpenShelves: true, behavior: .newShelf, optionHeld: false) == .createNewShelf)
        #expect(MenuBarDropRouter.action(hasOpenShelves: true, behavior: .newShelf, optionHeld: true) == .addToRecentShelf)
    }

    @MainActor
    @Test func transientShakeShelfDismissesWhenEmptyButStaysWhenDroppedOn() throws {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("openshelf-shake-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("sample.txt")
        try Data("ok".utf8).write(to: file)

        let manager = ShelfManager(storeURL: dir.appendingPathComponent("shelves.json"))
        defer { manager.closeAll() }

        let emptyShake = manager.newShelf(with: [], near: NSPoint(x: 320, y: 320), isTransientShake: true)
        #expect(manager.openShelves.count == 1 && emptyShake.isTransientShakeShelf)
        manager.dismissEmptyTransientShakeShelves()
        #expect(manager.openShelves.isEmpty)

        let usedShake = manager.newShelf(with: [], near: NSPoint(x: 320, y: 320), isTransientShake: true)
        usedShake.add([file])
        manager.dismissEmptyTransientShakeShelves()
        #expect(manager.openShelves.count == 1 && usedShake.items.count == 1)
    }

    @MainActor
    @Test func preferencesPersistCaptureAndLanguageSettingsInIsolatedSuite() throws {
        let suiteName = "dev.jqbuilds.OpenShelfTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = Preferences(defaults: defaults)
        #expect(prefs.shakeToShelfEnabled == true)
        #expect(prefs.shakeSensitivity == .medium)
        #expect(prefs.menuBarDropBehavior == .addToRecentOrNew)
        #expect(prefs.newShelfShortcut == nil)

        prefs.shakeToShelfEnabled = false
        prefs.shakeSensitivity = .high
        prefs.addShakeExcludedBundleID("com.apple.Preview")
        prefs.addShakeExcludedBundleID("COM.APPLE.PREVIEW") // deduplicated
        prefs.menuBarDropBehavior = .newShelf
        prefs.language = .zhHans
        let shortcut = KeyCombo(keyCode: UInt32(kVK_ANSI_N), modifiers: [.control, .option], keyName: "N")
        prefs.newShelfShortcut = shortcut

        let reloaded = Preferences(defaults: defaults)
        #expect(reloaded.shakeToShelfEnabled == false)
        #expect(reloaded.shakeSensitivity == .high)
        #expect(reloaded.shakeExcludedBundleIDs == ["com.apple.Preview"])
        #expect(reloaded.menuBarDropBehavior == .newShelf)
        #expect(reloaded.language == .zhHans)
        #expect(reloaded.newShelfShortcut == shortcut)
    }
}
