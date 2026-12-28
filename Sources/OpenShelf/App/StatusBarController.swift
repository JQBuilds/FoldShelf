import AppKit
import Observation
import SwiftUI

/// Native AppKit menu-bar status item with full drag-and-drop reception onto the
/// menu-bar icon, dynamic shelf/recently-closed menus, and ⌘-drag removal sync.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let shelves: ShelfManager
    private let preferences: Preferences
    private let onOpenWheel: () -> Void

    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private var dropView: MenuBarDropView?
    private var visibilityObservation: NSKeyValueObservation?
    private var isSyncingVisibility = false

    init(shelves: ShelfManager, preferences: Preferences = .shared, onOpenWheel: @escaping () -> Void) {
        self.shelves = shelves
        self.preferences = preferences
        self.onOpenWheel = onOpenWheel
        super.init()
        menu.delegate = self
        setupStatusItem()
        observeState()
    }

    func teardown() {
        visibilityObservation?.invalidate()
        visibilityObservation = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.behavior = .removalAllowed
        item.autosaveName = "\(AppEnvironment.bundleIdentifier).StatusItem"
        item.menu = menu
        item.isVisible = preferences.showsMenuBarIcon

        if let button = item.button {
            updateIcon(on: button)
            let drop = MenuBarDropView(frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.onHighlight = { [weak button] active in
                button?.highlight(active)
            }
            drop.onDropURLs = { [weak self, weak button] urls, optionHeld in
                self?.handleDrop(urls: urls, optionHeld: optionHeld, button: button)
            }
            button.addSubview(drop)
            dropView = drop
        }

        visibilityObservation = item.observe(\.isVisible, options: [.new]) { [weak self] _, change in
            guard let visible = change.newValue else { return }
            Task { @MainActor in
                guard let self, !self.isSyncingVisibility else { return }
                if self.preferences.showsMenuBarIcon != visible {
                    self.preferences.showsMenuBarIcon = visible
                }
            }
        }
        statusItem = item
    }

    private func observeState() {
        withObservationTracking {
            _ = preferences.showsMenuBarIcon
            _ = Updater.shared.availableVersion
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.syncStatusItem()
                self.observeState()
            }
        }
    }

    private func syncStatusItem() {
        guard let item = statusItem else { return }
        if item.isVisible != preferences.showsMenuBarIcon {
            isSyncingVisibility = true
            item.isVisible = preferences.showsMenuBarIcon
            isSyncingVisibility = false
        }
        if let button = item.button {
            updateIcon(on: button)
        }
    }

    private func updateIcon(on button: NSStatusBarButton) {
        let hasUpdate = AppEnvironment.isAutoUpdateEnabled && Updater.shared.availableVersion != nil
        button.image = hasUpdate ? MenuBarIcon.updateAvailableImage : MenuBarIcon.image
        button.imagePosition = .imageOnly
        button.toolTip = AppEnvironment.displayName
    }

    private func handleDrop(urls: [URL], optionHeld: Bool, button: NSStatusBarButton?) {
        guard !urls.isEmpty else { return }
        let anchor = dropAnchorPoint(for: button)
        let action = MenuBarDropRouter.action(
            hasOpenShelves: shelves.hasShelves,
            behavior: preferences.menuBarDropBehavior,
            optionHeld: optionHeld
        )
        switch action {
        case .createNewShelf:
            shelves.newShelf(with: urls, near: anchor)
            ToastController.shared.show(
                Toast(
                    systemImage: "tray.and.arrow.down",
                    title: L10n.tr("Created shelf", "已新建暂存栏"),
                    subtitle: L10n.fileCount(urls.count)
                ),
                near: anchor
            )
        case .addToRecentShelf:
            shelves.addToRecentShelf(urls, near: anchor)
            ToastController.shared.show(
                Toast(
                    systemImage: "tray.full",
                    title: L10n.tr("Added to shelf", "已加入暂存栏"),
                    subtitle: L10n.fileCount(urls.count)
                ),
                near: anchor
            )
        }
    }

    private func dropAnchorPoint(for button: NSStatusBarButton?) -> NSPoint {
        if let frame = button?.window?.frame {
            return NSPoint(x: frame.midX, y: frame.minY - 96)
        }
        return NSEvent.mouseLocation
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        if AppEnvironment.isAutoUpdateEnabled, let version = Updater.shared.availableVersion {
            let item = ClosureMenuItem(L10n.tr("Update to Version \(version)…", "更新到版本 \(version)…")) {
                Updater.shared.checkForUpdates()
            }
            item.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
            menu.addItem(item)
            menu.addItem(.separator())
        }

        let newShelfItem = ClosureMenuItem(L10n.tr("New Shelf", "新建暂存栏")) { [weak self] in
            self?.shelves.newShelf()
        }
        newShelfItem.keyEquivalent = "n"
        newShelfItem.keyEquivalentModifierMask = [.command]
        menu.addItem(newShelfItem)

        let hideTitle = shelves.areHidden
            ? L10n.tr("Show Shelves", "显示暂存栏")
            : L10n.tr("Hide Shelves", "隐藏暂存栏")
        let hideItem = ClosureMenuItem(hideTitle) { [weak self] in
            self?.shelves.toggleHidden()
        }
        hideItem.isEnabled = shelves.hasShelves
        menu.addItem(hideItem)

        let hasPinned = shelves.openShelves.contains(where: \.isPinned)
        let closeTitle = hasPinned
            ? L10n.tr("Close Unpinned Shelves", "关闭未固定的暂存栏")
            : L10n.tr("Close All Shelves", "关闭所有暂存栏")
        let closeAllItem = ClosureMenuItem(closeTitle) { [weak self] in
            self?.shelves.closeAll(includingPinned: !hasPinned)
        }
        closeAllItem.isEnabled = shelves.hasShelves
        menu.addItem(closeAllItem)

        if hasPinned {
            let closeEverything = ClosureMenuItem(L10n.tr("Close All Shelves (Including Pinned)", "关闭全部暂存栏（含已固定）")) { [weak self] in
                self?.shelves.closeAll(includingPinned: true)
            }
            menu.addItem(closeEverything)
        }

        if shelves.hasShelves {
            menu.addItem(.separator())
            let header = NSMenuItem(title: L10n.tr("Open Shelves", "已打开的暂存栏"), action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for shelf in shelves.openShelves {
                let prefix = shelf.isPinned ? "📌 " : ""
                let title = prefix + shelf.summary
                let item = ClosureMenuItem(title) { [weak self] in
                    self?.shelves.show(shelf)
                }
                if let dot = Self.colorDotImage(for: shelf.colorTag) {
                    item.image = dot
                }
                menu.addItem(item)
            }
        }

        if !shelves.recentlyClosed.isEmpty {
            menu.addItem(.separator())
            let recentRoot = NSMenuItem(title: L10n.tr("Recently Closed", "最近关闭"), action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            let reopenLast = ClosureMenuItem(L10n.tr("Reopen Last Closed Shelf", "重新打开上次关闭的暂存栏")) { [weak self] in
                self?.shelves.reopenLastClosed()
            }
            reopenLast.keyEquivalent = "t"
            reopenLast.keyEquivalentModifierMask = [.command, .shift]
            submenu.addItem(reopenLast)
            submenu.addItem(.separator())
            for entry in shelves.recentlyClosed {
                let item = ClosureMenuItem(entry.snapshot.displayTitle) { [weak self] in
                    self?.shelves.reopenRecentlyClosed(entry.id)
                }
                if let dot = Self.colorDotImage(for: entry.snapshot.colorTag) {
                    item.image = dot
                }
                submenu.addItem(item)
            }
            submenu.addItem(.separator())
            submenu.addItem(ClosureMenuItem(L10n.tr("Clear Recently Closed", "清空最近关闭记录")) { [weak self] in
                self?.shelves.clearRecentlyClosed()
            })
            recentRoot.submenu = submenu
            menu.addItem(recentRoot)
        }

        menu.addItem(.separator())

        let wheelItem = ClosureMenuItem(L10n.tr("Open Wheel for Selection", "为选中文件打开轮盘")) { [weak self] in
            self?.onOpenWheel()
        }
        if let combo = preferences.openWheelShortcut, let key = Self.menuKeyEquivalent(for: combo) {
            wheelItem.keyEquivalent = key
            wheelItem.keyEquivalentModifierMask = combo.modifiers
        }
        menu.addItem(wheelItem)

        menu.addItem(ClosureMenuItem(L10n.tr("Take the Tour…", "新手引导…")) {
            TourWindowController.present()
        })

        let settingsItem = ClosureMenuItem(L10n.tr("Settings…", "设置…")) {
            SettingsWindowController.shared.show()
        }
        settingsItem.keyEquivalent = ","
        settingsItem.keyEquivalentModifierMask = [.command]
        menu.addItem(settingsItem)

        if AppEnvironment.isAutoUpdateEnabled {
            menu.addItem(ClosureMenuItem(L10n.tr("Check for Updates…", "检查更新…")) {
                Updater.shared.checkForUpdates()
            })
        }

        menu.addItem(ClosureMenuItem(L10n.tr("About \(AppEnvironment.displayName)", "关于 \(AppEnvironment.displayName)")) {
            AboutPanel.show()
        })

        menu.addItem(.separator())

        let quitItem = ClosureMenuItem(L10n.tr("Quit \(AppEnvironment.displayName)", "退出 \(AppEnvironment.displayName)")) {
            NSApp.terminate(nil)
        }
        quitItem.keyEquivalent = "q"
        quitItem.keyEquivalentModifierMask = [.command]
        menu.addItem(quitItem)
    }

    private static func menuKeyEquivalent(for combo: KeyCombo) -> String? {
        guard let equiv = combo.keyEquivalent else { return nil }
        return String(equiv.character)
    }

    private static func colorDotImage(for tag: ShelfColorTag) -> NSImage? {
        guard tag != .none, let color = tag.tintColor else { return nil }
        let nsColor = NSColor(color)
        let size = NSSize(width: 10, height: 10)
        return NSImage(size: size, flipped: false) { rect in
            nsColor.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5)).fill()
            return true
        }
    }
}

/// Transparent drag-destination overlay mounted inside `NSStatusBarButton` so dragging
/// files (or promised files) directly onto the menu-bar icon creates or appends to a shelf,
/// while normal clicks pass straight through to the button and its menu.
final class MenuBarDropView: NSView {
    var onHighlight: ((Bool) -> Void)?
    var onDropURLs: (([URL], Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL] + PromisedFiles.promiseTypes)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        superview?.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        superview?.rightMouseDown(with: event)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let urls = PromisedFiles.draggedFiles(on: sender.draggingPasteboard)
        guard !urls.isEmpty else { return [] }
        onHighlight?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let urls = PromisedFiles.draggedFiles(on: sender.draggingPasteboard)
        return urls.isEmpty ? [] : .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onHighlight?(false)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onHighlight?(false)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onHighlight?(false)
        let urls = PromisedFiles.draggedFiles(on: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        let optionHeld = NSEvent.modifierFlags.contains(.option)

        guard PromisedFiles.arePlaceholders(urls) else {
            onDropURLs?(urls, optionHeld)
            return true
        }

        PromisedFiles.shared.receive(from: sender.draggingPasteboard)
        PromisedFiles.shared.deliver(urls, near: NSEvent.mouseLocation) { [weak self] received in
            let kept = PromisedFiles.shared.keep(received)
            self?.onDropURLs?(kept, optionHeld)
        }
        return true
    }
}
