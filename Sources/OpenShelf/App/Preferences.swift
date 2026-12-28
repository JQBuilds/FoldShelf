import AppKit
import Observation

/// User settings, persisted in `UserDefaults`.
@MainActor
@Observable
final class Preferences {
    static let shared = Preferences()

    private enum Key {
        static let removeAfterDragOut = "removeAfterDragOut"
        static let restoresShelves = "restoresShelves"
        static let copiesLatestScreenshot = "copiesLatestScreenshot"
        static let hidesDockedShelves = "hidesDockedShelves"
        static let addsConversionResultsToShelf = "addsConversionResultsToShelf"
        static let openWheelShortcut = "openWheelShortcut"
        static let newShelfShortcut = "newShelfShortcut"
        static let output = "outputSettings"
        static let showsMenuBarIcon = "showsMenuBarIcon"
        static let hiddenWheelFormats = "hiddenConvertWheelFormats"
        static let shakeToShelfEnabled = "shakeToShelfEnabled"
        static let shakeSensitivity = "shakeSensitivity"
        static let shakeExcludedBundleIDs = "shakeExcludedBundleIDs"
        static let menuBarDropBehavior = "menuBarDropBehavior"
        static let appLanguage = "appLanguage"
        static let favoriteDestinations = "favoriteDestinations"

        static func trigger(_ kind: WheelKind) -> String {
            switch kind {
            case .convert: "convertWheelTrigger"
            case .tools: "toolsWheelTrigger"
            case .actions: "actionsWheelTrigger"
            }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// Modifier keys that open each wheel during a file drag.
    private(set) var triggers: [WheelKind: NSEvent.ModifierFlags]

    /// Remove files from a shelf once they have been dragged out of it.
    var removeAfterDragOut: Bool {
        didSet { defaults.set(removeAfterDragOut, forKey: Key.removeAfterDragOut) }
    }

    /// Copy only the newest completed system screenshot, not ordinary files.
    var copiesLatestScreenshot: Bool {
        didSet { defaults.set(copiesLatestScreenshot, forKey: Key.copiesLatestScreenshot) }
    }

    /// Reopen the shelves that were open when OpenShelf last quit.
    var restoresShelves: Bool {
        didSet { defaults.set(restoresShelves, forKey: Key.restoresShelves) }
    }

    /// Slide shelves docked to a screen edge out of the way, leaving a tab.
    var hidesDockedShelves: Bool {
        didSet { defaults.set(hidesDockedShelves, forKey: Key.hidesDockedShelves) }
    }

    /// Add a conversion's or tool's output back to the shelf it was started
    /// from.
    var addsConversionResultsToShelf: Bool {
        didSet { defaults.set(addsConversionResultsToShelf, forKey: Key.addsConversionResultsToShelf) }
    }

    /// The global shortcut that opens a wheel for Finder's selection; nil is off.
    var openWheelShortcut: KeyCombo? {
        didSet { defaults.set(Self.encode(openWheelShortcut), forKey: Key.openWheelShortcut) }
    }

    /// Optional global shortcut that creates a new empty shelf; nil is off (⌘N in menu always works).
    var newShelfShortcut: KeyCombo? {
        didSet { defaults.set(Self.encodeOptional(newShelfShortcut), forKey: Key.newShelfShortcut) }
    }

    /// Show OpenShelf's icon in the menu bar. With it hidden, Settings is
    /// reached by opening OpenShelf again from Finder or Spotlight.
    var showsMenuBarIcon: Bool {
        didSet { defaults.set(showsMenuBarIcon, forKey: Key.showsMenuBarIcon) }
    }

    /// Whether shaking the cursor while dragging files opens a drop-ready shelf.
    var shakeToShelfEnabled: Bool {
        didSet { defaults.set(shakeToShelfEnabled, forKey: Key.shakeToShelfEnabled) }
    }

    /// Sensitivity preset for shake-while-dragging detection.
    var shakeSensitivity: ShakeSensitivity {
        didSet { defaults.set(shakeSensitivity.rawValue, forKey: Key.shakeSensitivity) }
    }

    /// Bundle identifiers of apps where shake-while-dragging is suppressed.
    var shakeExcludedBundleIDs: [String] {
        didSet { defaults.set(shakeExcludedBundleIDs, forKey: Key.shakeExcludedBundleIDs) }
    }

    /// Default action when files are dragged onto the menu-bar icon.
    var menuBarDropBehavior: MenuBarDropBehavior {
        didSet { defaults.set(menuBarDropBehavior.rawValue, forKey: Key.menuBarDropBehavior) }
    }

    /// UI language override (System / Simplified Chinese / English).
    var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Key.appLanguage) }
    }

    /// User-configured favorite destination folders for quick Copy/Move from shelves.
    var favoriteDestinations: [FavoriteDestination] {
        didSet {
            if let data = try? JSONEncoder().encode(favoriteDestinations) {
                defaults.set(data, forKey: Key.favoriteDestinations)
            }
        }
    }

    /// How the Convert wheel encodes what it writes (Settings → Output).
    var output: OutputSettings {
        didSet { defaults.set(output.stored, forKey: Key.output) }
    }

    /// Formats left off the Convert wheel, by kind of file (Settings → Wheels).
    var hiddenWheelFormats: HiddenWheelFormats {
        didSet { defaults.set(hiddenWheelFormats.stored, forKey: Key.hiddenWheelFormats) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var triggers: [WheelKind: NSEvent.ModifierFlags] = [:]
        for kind in WheelKind.allCases {
            let stored = NSEvent.ModifierFlags(rawValue: UInt(defaults.integer(forKey: Key.trigger(kind))))
                .intersection(TriggerKey.relevantFlags)
            triggers[kind] = stored.isEmpty ? Self.defaultTrigger(for: kind) : stored
        }
        self.triggers = triggers
        removeAfterDragOut = defaults.bool(forKey: Key.removeAfterDragOut)
        copiesLatestScreenshot = defaults.object(forKey: Key.copiesLatestScreenshot) as? Bool ?? true
        restoresShelves = defaults.object(forKey: Key.restoresShelves) as? Bool ?? true
        hidesDockedShelves = defaults.object(forKey: Key.hidesDockedShelves) as? Bool ?? true
        addsConversionResultsToShelf = defaults.object(forKey: Key.addsConversionResultsToShelf) as? Bool ?? true
        openWheelShortcut = Self.decode(defaults.string(forKey: Key.openWheelShortcut))
        newShelfShortcut = Self.decodeOptional(defaults.string(forKey: Key.newShelfShortcut))
        output = OutputSettings.decode(defaults.string(forKey: Key.output))
        hiddenWheelFormats = HiddenWheelFormats.decode(defaults.string(forKey: Key.hiddenWheelFormats))
        showsMenuBarIcon = defaults.object(forKey: Key.showsMenuBarIcon) as? Bool ?? true
        shakeToShelfEnabled = defaults.object(forKey: Key.shakeToShelfEnabled) as? Bool ?? true
        shakeSensitivity = defaults.string(forKey: Key.shakeSensitivity).flatMap(ShakeSensitivity.init(rawValue:)) ?? .medium
        shakeExcludedBundleIDs = defaults.stringArray(forKey: Key.shakeExcludedBundleIDs) ?? []
        menuBarDropBehavior = defaults.string(forKey: Key.menuBarDropBehavior).flatMap(MenuBarDropBehavior.init(rawValue:)) ?? .addToRecentOrNew
        language = defaults.string(forKey: Key.appLanguage).flatMap(AppLanguage.init(rawValue:)) ?? .system
        if let data = defaults.data(forKey: Key.favoriteDestinations),
           let decoded = try? JSONDecoder().decode([FavoriteDestination].self, from: data) {
            favoriteDestinations = decoded
        } else {
            favoriteDestinations = []
        }
    }

    /// Stored as JSON, or "off" when an optional shortcut is turned off.
    nonisolated static func encodeOptional(_ combo: KeyCombo?) -> String {
        encode(combo)
    }

    /// Optional shortcut defaults to off (`nil`) when unset or unreadable.
    nonisolated static func decodeOptional(_ stored: String?) -> KeyCombo? {
        guard let stored, stored != "off",
              let combo = try? JSONDecoder().decode(KeyCombo.self, from: Data(stored.utf8)),
              combo.isValid
        else { return nil }
        return combo
    }

    func addShakeExcludedBundleID(_ bundleID: String) {
        let cleaned = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              !ShakeExclusionMatcher.isExcluded(frontmostBundleID: cleaned, excludedBundleIDs: shakeExcludedBundleIDs)
        else { return }
        shakeExcludedBundleIDs.append(cleaned)
    }

    func removeShakeExcludedBundleID(_ bundleID: String) {
        shakeExcludedBundleIDs.removeAll { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    func addFavoriteDestination(_ url: URL) {
        let standardized = url.standardizedFileURL.path
        guard !favoriteDestinations.contains(where: { $0.path == standardized }) else { return }
        favoriteDestinations.append(FavoriteDestination(url: url))
    }

    func removeFavoriteDestination(_ id: FavoriteDestination.ID) {
        favoriteDestinations.removeAll { $0.id == id }
    }

    /// Stored as JSON, or "off" when the shortcut is turned off.
    nonisolated static func encode(_ combo: KeyCombo?) -> String {
        guard let combo, let data = try? JSONEncoder().encode(combo) else { return "off" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Nothing stored (or something unreadable) means the default shortcut.
    nonisolated static func decode(_ stored: String?) -> KeyCombo? {
        guard let stored else { return .defaultOpenWheel }
        guard stored != "off" else { return nil }
        guard let combo = try? JSONDecoder().decode(KeyCombo.self, from: Data(stored.utf8)), combo.isValid else {
            return .defaultOpenWheel
        }
        return combo
    }

    static func defaultTrigger(for kind: WheelKind) -> NSEvent.ModifierFlags {
        switch kind {
        case .convert: .shift
        case .tools: [.shift, .option]
        case .actions: .control
        }
    }

    func trigger(for kind: WheelKind) -> NSEvent.ModifierFlags {
        triggers[kind] ?? Self.defaultTrigger(for: kind)
    }

    func setTrigger(_ flags: NSEvent.ModifierFlags, for kind: WheelKind) {
        triggers[kind] = flags
        defaults.set(Int(flags.rawValue), forKey: Key.trigger(kind))
    }

    /// Wheels whose trigger is also used by another wheel; only one of them can open.
    var conflictingWheels: Set<WheelKind> {
        var conflicts: Set<WheelKind> = []
        for kind in WheelKind.allCases {
            for other in WheelKind.allCases where other != kind && trigger(for: other) == trigger(for: kind) {
                conflicts.insert(kind)
            }
        }
        return conflicts
    }
}

/// A modifier key that can take part in a wheel trigger.
enum TriggerKey: CaseIterable, Identifiable {
    case control, option, shift, command

    static let relevantFlags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    var id: Self { self }

    var flag: NSEvent.ModifierFlags {
        switch self {
        case .control: .control
        case .option: .option
        case .shift: .shift
        case .command: .command
        }
    }

    var symbol: String {
        switch self {
        case .control: "⌃"
        case .option: "⌥"
        case .shift: "⇧"
        case .command: "⌘"
        }
    }

    var name: String {
        switch self {
        case .control: "Control"
        case .option: "Option"
        case .shift: "Shift"
        case .command: "Command"
        }
    }

    static func describe(_ flags: NSEvent.ModifierFlags) -> String {
        allCases.filter { flags.contains($0.flag) }.map(\.symbol).joined()
    }
}
