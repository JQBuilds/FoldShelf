import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// Settings → General: opening at login, the menu bar icon, the guided tour,
/// and what OpenShelf keeps on disk.
struct GeneralSettingsPane: View {
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @Bindable private var preferences = Preferences.shared

    var body: some View {
        Form {
            Section {
                Toggle(L10n.tr("Open at login", "登录时自动打开"), isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, enabled in
                        setOpensAtLogin(enabled)
                    }
                Toggle(L10n.tr("Show in menu bar", "在菜单栏显示图标"), isOn: $preferences.showsMenuBarIcon)
                Picker(L10n.tr("Language", "界面语言"), selection: $preferences.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(L10n.languageTitle(lang)).tag(lang)
                    }
                }
            } footer: {
                Text(L10n.tr(
                    "Menu bar icon hidden or out of sight, behind the notch or in the menu bar's overflow? Open FoldShelf again from Finder or Spotlight to come back here, or press the wheel shortcut twice with no files selected.",
                    "如果菜单栏图标被隐藏或被刘海遮挡，可从 Finder 或 Spotlight 重新打开 FoldShelf，或在未选中文件时连按两次轮盘快捷键打开设置。"
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent(L10n.tr("Learn FoldShelf", "了解 FoldShelf")) {
                    HStack {
                        Button("Start Over") { TourWindowController.present(startingOver: true) }
                        Button("Take the Tour") { TourWindowController.present() }
                    }
                }
            } footer: {
                Text("A hands-on tour with practice files: converting, the Tools wheel, PDFs, video, shelves and the keyboard shortcut. Pick up where you left off, or start over.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            StorageSection(storage: .shared)
        }
        .settingsPane()
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Registration fails outside an app bundle; reflect the real state.
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

/// Settings → Wheels: the keys that open each wheel during a drag, and the
/// shortcut that opens one for selected files.
struct WheelsSettingsPane: View {
    @Bindable private var preferences = Preferences.shared

    var body: some View {
        Form {
            Section {
                ForEach(WheelKind.allCases, id: \.self) { kind in
                    TriggerRow(kind: kind, preferences: preferences)
                }
            } header: {
                Text("While dragging")
            } footer: {
                Text("Start dragging any file, then tap the keys to open a wheel. Drop on a wedge to run it, or press Esc to cancel.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(L10n.tr("Open a wheel for selected files", "为选中文件打开轮盘")) {
                    ShortcutRecorder(combo: $preferences.openWheelShortcut, slot: .openWheel, defaultCombo: .defaultOpenWheel)
                }
                LabeledContent(L10n.tr("New empty shelf", "新建空暂存栏")) {
                    ShortcutRecorder(combo: $preferences.newShelfShortcut, slot: .newShelf, defaultCombo: nil)
                }
            } header: {
                Text(L10n.tr("Without dragging", "非拖拽快捷入口"))
            } footer: {
                Text(L10n.tr(
                    "Select files in Finder or on a shelf and press the shortcut. Arrows choose, Return runs, Tab switches wheels, Esc closes. Hold Command to see number shortcuts.",
                    "在 Finder 或暂存栏中选中文件后按快捷键即可打开轮盘；方向键选择，Return 执行，Tab 切换轮盘，Esc 关闭。"
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ConvertWheelFormatsSection(preferences: preferences)
        }
        .settingsPane()
    }
}

/// The formats each kind of file's Convert wheel offers, as checkboxes for
/// one kind at a time. Unticking one hides its wedge (`HiddenWheelFormats`).
private struct ConvertWheelFormatsSection: View {
    @Bindable var preferences: Preferences
    @State private var kind = FileKind.image

    /// The most choices a kind has, in rows of `columns`: the grid keeps this
    /// height for every kind, so the pane doesn't jump while choosing.
    private static let columns = 4
    private static let rows = ((HiddenWheelFormats.kinds.map { HiddenWheelFormats.choices(for: $0).count }.max() ?? 0) + columns - 1) / columns

    var body: some View {
        Section {
            Picker("Formats for", selection: $kind) {
                ForEach(HiddenWheelFormats.kinds, id: \.self) { kind in
                    Text(kind.pluralTitle).tag(kind)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: Self.columns), alignment: .leading, spacing: 8) {
                ForEach(HiddenWheelFormats.choices(for: kind), id: \.self) { format in
                    Toggle(format.title, isOn: shown(format))
                        .toggleStyle(.checkbox)
                        .disabled(!preferences.hiddenWheelFormats.isHidden(format, for: kind) && !preferences.hiddenWheelFormats.canHide(format, for: kind))
                }
            }
            .frame(height: CGFloat(Self.rows) * 24 - 8, alignment: .top)
            .accessibilityLabel("Formats on the Convert wheel for \(kind.pluralTitle.lowercased())")
        } header: {
            Text("Convert wheel")
        } footer: {
            HStack(alignment: .firstTextBaseline) {
                Text("Untick formats you never use to shorten the wheel. ZIP always stays, and Shortcuts and Watched Folders still offer every format.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Show All") { preferences.hiddenWheelFormats = HiddenWheelFormats() }
                    .disabled(preferences.hiddenWheelFormats.count == 0)
            }
            .padding(.top, 4)
        }
    }

    private func shown(_ format: OutputFormat) -> Binding<Bool> {
        Binding(
            get: { !preferences.hiddenWheelFormats.isHidden(format, for: kind) },
            set: { preferences.hiddenWheelFormats.setHidden(!$0, format, for: kind) }
        )
    }
}

/// One wheel's trigger keys, with a warning when another wheel has the same.
private struct TriggerRow: View {
    let kind: WheelKind
    let preferences: Preferences

    var body: some View {
        LabeledContent {
            TriggerPicker(flags: Binding(
                get: { preferences.trigger(for: kind) },
                set: { preferences.setTrigger($0, for: kind) }
            ))
        } label: {
            Text(kind.title)
            if preferences.conflictingWheels.contains(kind) {
                Text("Same keys as another wheel")
                    .foregroundStyle(.red)
            }
        }
    }
}

/// Settings → Shelves.
struct ShelvesSettingsPane: View {
    @Bindable private var preferences = Preferences.shared

    var body: some View {
        let _ = preferences.language
        Form {
            Section {
                Toggle(L10n.tr("Remove files from a shelf after dragging them out", "文件拖出暂存栏后自动移除"), isOn: $preferences.removeAfterDragOut)
                Toggle(L10n.tr("Copy latest screenshot to clipboard", "截图后自动复制最新一张到剪贴板"), isOn: $preferences.copiesLatestScreenshot)
                Toggle(L10n.tr("Restore shelves when FoldShelf opens", "启动时恢复上次打开的暂存栏"), isOn: $preferences.restoresShelves)
                Toggle(L10n.tr("Hide docked shelves to the screen edge", "停靠边缘的暂存栏自动收起为标签"), isOn: $preferences.hidesDockedShelves)
                Toggle(L10n.tr("Add conversion and tool results back to the shelf", "将 Convert / Tools 处理结果自动加回原暂存栏"), isOn: $preferences.addsConversionResultsToShelf)
            }

            Section {
                Toggle(L10n.tr("Shake cursor while dragging to open a shelf", "拖拽文件时摇晃指针唤出暂存栏"), isOn: $preferences.shakeToShelfEnabled)
                if preferences.shakeToShelfEnabled {
                    Picker(L10n.tr("Shake sensitivity", "摇晃灵敏度"), selection: $preferences.shakeSensitivity) {
                        ForEach(ShakeSensitivity.allCases, id: \.self) { level in
                            Text(L10n.shakeSensitivityTitle(level)).tag(level)
                        }
                    }
                    ShakeExcludedAppsRow(preferences: preferences)
                }
                Picker(L10n.tr("Drop onto menu bar icon", "拖放文件到菜单栏图标"), selection: $preferences.menuBarDropBehavior) {
                    ForEach(MenuBarDropBehavior.allCases, id: \.self) { behavior in
                        Text(L10n.menuBarDropBehaviorTitle(behavior)).tag(behavior)
                    }
                }
            } header: {
                Text(L10n.tr("Quick Capture", "高效暂存入口"))
            } footer: {
                Text(L10n.tr(
                    "Hold Option while dropping onto the menu bar icon to switch between adding to the recent shelf and creating a new shelf. Existing modifier-key wheels remain unchanged.",
                    "拖放到菜单栏图标时按住 Option 可临时切换「加入最近栏 / 新建栏」；原有修饰键轮盘完全保留。"
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            FavoriteDestinationsSection(preferences: preferences)
            WatchedFoldersSection(watched: .shared)
        }
        .settingsPane()
    }
}

/// Manages apps excluded from shake-while-dragging.
private struct ShakeExcludedAppsRow: View {
    @Bindable var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.tr("Excluded apps", "排除应用"))
                Spacer()
                Button(L10n.tr("Add App…", "添加应用…"), action: chooseApp)
            }
            if !preferences.shakeExcludedBundleIDs.isEmpty {
                ForEach(preferences.shakeExcludedBundleIDs, id: \.self) { bundleID in
                    HStack {
                        Text(displayName(for: bundleID))
                            .font(.caption)
                            .lineLimit(1)
                        Text(bundleID)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            preferences.removeShakeExcludedBundleID(bundleID)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help(L10n.tr("Remove", "移除"))
                    }
                }
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = L10n.tr("Exclude", "排除")
        panel.message = L10n.tr("Choose apps where shaking while dragging should not open a shelf.", "选择不触发「拖拽摇晃唤出暂存栏」的应用。")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let bundleID = Bundle(url: url)?.bundleIdentifier {
                preferences.addShakeExcludedBundleID(bundleID)
            }
        }
    }

    private func displayName(for bundleID: String) -> String {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: appURL.path)
        }
        return bundleID
    }
}

/// Favorite destination folders shown in shelf right-click Copy to… / Move to… menus.
private struct FavoriteDestinationsSection: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            ForEach(preferences.favoriteDestinations) { fav in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fav.name)
                        Text(fav.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button {
                        preferences.removeFavoriteDestination(fav.id)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("Remove", "移除"))
                }
            }
            Button(L10n.tr("Add Destination Folder…", "添加常用目录…"), action: chooseFolder)
                .help(L10n.tr(
                    "Available in any shelf item's Copy to… and Move to… context menus.",
                    "添加后会出现在暂存栏右键菜单的「复制到…」与「移动到…」中。"
                ))
        } header: {
            Text(L10n.tr("Favorite Destinations", "常用目标目录"))
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L10n.tr("Add", "添加")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            preferences.addFavoriteDestination(url)
        }
    }
}

/// Settings → Shelves → Watched Folders: folders whose new files are put on
/// a shelf, each with an optional conversion or tool to run on them.
private struct WatchedFoldersSection: View {
    let watched: WatchedFolders

    var body: some View {
        Section {
            ForEach(watched.folders) { folder in
                WatchedFolderRow(folder: folder, watched: watched)
            }
            HStack {
                Button("Add Folder…", action: chooseFolders)
                Button("Watch Screenshots") { watched.addScreenshots() }
                    .disabled(watched.isWatchingScreenshots)
                    .help("Watches the folder screenshots are saved to (\(ScreenshotLocation.current().path))")
            }
        } header: {
            Text("Watched Folders")
        } footer: {
            Text("New files that appear in these folders are put on a shelf of their own. Files already there, hidden files and unfinished downloads are left alone; subfolders aren't watched. A conversion or tool only runs on files it applies to.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func chooseFolders() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Watch"
        panel.message = L10n.tr("Choose folders whose new files FoldShelf puts on a shelf.", "选择自动监控新文件并放入暂存栏的文件夹。")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { watched.add(url) }
    }
}

/// One watched folder: on/off, where it is, what to do with new files, and
/// a button to stop watching it.
private struct WatchedFolderRow: View {
    let folder: WatchedFolder
    let watched: WatchedFolders

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Toggle(isOn: Binding(
                    get: { folder.isEnabled },
                    set: { watched.setEnabled($0, for: folder.id) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(folder.name)
                        if watched.unavailable.contains(folder.id) {
                            Text("Folder not found")
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else {
                            Text(folder.isScreenshots ? ScreenshotLocation.current().path : folder.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                Button {
                    watched.remove(folder.id)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help("Stop Watching")
                .accessibilityLabel("Stop watching \(folder.name)")
            }
            Picker("New files", selection: Binding(
                get: { folder.action },
                set: { watched.setAction($0, for: folder.id) }
            )) {
                Text(WatchedFolderAction.addOnly.title).tag(WatchedFolderAction.addOnly)
                Section("Convert") {
                    ForEach(WatchedFolderAction.conversions, id: \.self) { action in
                        Text(action.title).tag(action)
                    }
                }
                Section("Tools") {
                    ForEach(WatchedFolderAction.tools, id: \.self) { action in
                        Text(action.title).tag(action)
                    }
                }
            }
            .disabled(!folder.isEnabled)
        }
    }
}

/// Settings → Updates: Sparkle's automatic checks and installs.
struct UpdatesSettingsPane: View {
    @State private var checksForUpdates = Updater.shared.updater.automaticallyChecksForUpdates
    @State private var installsUpdates = Updater.shared.updater.automaticallyDownloadsUpdates

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        Form {
            Section {
                Toggle("Check for updates automatically", isOn: $checksForUpdates)
                    .onChange(of: checksForUpdates) { _, enabled in
                        Updater.shared.updater.automaticallyChecksForUpdates = enabled
                    }
                Toggle("Download and install updates automatically", isOn: $installsUpdates)
                    .disabled(!checksForUpdates)
                    .onChange(of: installsUpdates) { _, enabled in
                        Updater.shared.updater.automaticallyDownloadsUpdates = enabled
                    }
            }
            Section {
                LabeledContent("Version \(version)") {
                    Button("Check Now") { Updater.shared.checkForUpdates() }
                }
            }
        }
        .settingsPane()
    }
}

/// Settings → About: the app's icon, name and version, where to find out
/// more, and its license. The menu's About OpenShelf shows the same.
struct AboutSettingsPane: View {
    static let license = AboutPanel.source.appendingPathComponent("blob/main/LICENSE")

    /// "Version 1.10.0", with the build when it differs; nil outside the app bundle.
    private var version: String? {
        let info = Bundle.main.infoDictionary
        guard let short = info?["CFBundleShortVersionString"] as? String, !short.isEmpty else { return nil }
        let build = info?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty || build == short ? "Version \(short)" : "Version \(short) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 96, height: 96)
                        .accessibilityHidden(true)
                    Text(AppEnvironment.displayName)
                        .font(.title2.weight(.semibold))
                    if let version {
                        Text(version)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section {
                LabeledContent(L10n.tr("GitHub", "GitHub 仓库")) {
                    Link("JQBuilds/FoldShelf", destination: AboutPanel.source)
                }
                LabeledContent(L10n.tr("Upstream", "上游致谢")) {
                    Link("OpenShelf (MIT)", destination: AboutPanel.upstream)
                }
                LabeledContent(L10n.tr("License", "开源协议")) {
                    Link("MIT License", destination: Self.license)
                }
            } footer: {
                Text(L10n.tr(
                    "FoldShelf is free and open source (MIT), built on OpenShelf with chronological screenshot staging, quick capture, and in-app GitHub updates.",
                    "FoldShelf 为开源软件（MIT），基于 OpenShelf 深度增强，提供严格时序截图暂存、高效唤出与 GitHub 应用内自动更新。"
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .settingsPane()
    }
}

/// Toggle buttons for each modifier key. At least one key always stays selected.
private struct TriggerPicker: View {
    @Binding var flags: NSEvent.ModifierFlags

    var body: some View {
        HStack(spacing: 4) {
            ForEach(TriggerKey.allCases) { key in
                Toggle(key.symbol, isOn: binding(for: key))
                    .toggleStyle(.button)
                    .help(key.name)
                    .accessibilityLabel(key.name)
            }
        }
    }

    private func binding(for key: TriggerKey) -> Binding<Bool> {
        Binding {
            flags.contains(key.flag)
        } set: { isOn in
            var updated = flags
            if isOn {
                updated.insert(key.flag)
            } else {
                updated.remove(key.flag)
            }
            if !updated.isEmpty {
                flags = updated
            }
        }
    }
}

/// Records a global shortcut: click, then press a key with ⌃, ⌥ or ⌘.
private struct ShortcutRecorder: View {
    @Binding var combo: KeyCombo?
    var slot: GlobalHotKey.Slot = .openWheel
    var defaultCombo: KeyCombo? = .defaultOpenWheel
    @State private var isRecording = false
    @State private var monitor: Any?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Button(isRecording ? L10n.tr("Type a shortcut…", "请按下快捷键…") : (combo?.displayString ?? L10n.tr("Off", "关闭"))) {
                    isRecording ? stopRecording() : startRecording()
                }
                .help(L10n.tr("Click, then press a key together with ⌃, ⌥ or ⌘. Esc cancels.", "点击后按下 ⌃、⌥ 或 ⌘ 组合键，按 Esc 取消。"))
                .accessibilityLabel(isRecording ? "Recording shortcut" : "Shortcut \(combo?.displayString ?? "off")")
                if let defaultCombo, combo != defaultCombo {
                    Button(L10n.tr("Default", "恢复默认")) { apply(defaultCombo) }
                }
                if combo != nil {
                    Button(L10n.tr("Turn Off", "关闭")) { apply(nil) }
                }
            }
            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .onDisappear { if isRecording { stopRecording() } }
    }

    private func startRecording() {
        problem = nil
        isRecording = true
        // Pause the live shortcut so pressing it here records it instead.
        GlobalHotKey.shared.register(nil, for: slot)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                if Int(event.keyCode) == kVK_Escape {
                    stopRecording()
                    return
                }
                let candidate = KeyCombo(event: event)
                if candidate.isValid {
                    apply(candidate)
                    stopRecording()
                } else {
                    problem = L10n.tr("Include ⌃, ⌥ or ⌘ in the shortcut.", "快捷键需包含 ⌃、⌥ 或 ⌘。")
                }
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        isRecording = false
        if !GlobalHotKey.shared.register(combo, for: slot) {
            problem = L10n.tr("Another app already uses that shortcut.", "该快捷键已被其他应用占用。")
        }
    }

    private func apply(_ newCombo: KeyCombo?) {
        combo = newCombo
        problem = GlobalHotKey.shared.register(newCombo, for: slot) ? nil : L10n.tr("Another app already uses that shortcut.", "该快捷键已被其他应用占用。")
    }
}
