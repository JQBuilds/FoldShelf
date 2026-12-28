import AppKit

/// Context menu for shelf items, including favorite destinations, safe ordered export,
/// and manual reordering.
@MainActor
enum ShelfMenu {
    static func make(for items: [ShelfItem], in shelf: Shelf, anchor: NSView) -> NSMenu {
        let urls = items.map(\.url)
        let ids = Set(items.map(\.id))
        let isPlural = items.count > 1
        let menu = NSMenu()

        menu.addItem(ClosureMenuItem(L10n.tr("Open", "打开")) { FileActions.open(urls) })
        menu.addItem(ClosureMenuItem("Quick Look") { QuickLookCoordinator.shared.toggle(urls) })
        menu.addItem(ClosureMenuItem(L10n.tr("Show in Finder", "在 Finder 中显示")) { FileActions.reveal(urls) })
        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem(L10n.tr("Copy", "复制")) { FileActions.copyFiles(urls) })
        menu.addItem(ClosureMenuItem(isPlural ? L10n.tr("Copy Paths", "复制路径") : L10n.tr("Copy Path", "复制路径")) {
            FileActions.copyPaths(urls)
        })

        // Copy to favorite destinations or chosen folder (non-destructive).
        let copyToRoot = NSMenuItem(title: L10n.tr("Copy to…", "复制到…"), action: nil, keyEquivalent: "")
        copyToRoot.submenu = destinationSubmenu(urls: urls, isMove: false)
        menu.addItem(copyToRoot)

        // Move to favorite destinations or chosen folder (follows OpenShelf conflict handling & shelf relocation).
        let moveToRoot = NSMenuItem(title: L10n.tr("Move to…", "移动到…"), action: nil, keyEquivalent: "")
        moveToRoot.submenu = destinationSubmenu(urls: urls, isMove: true)
        menu.addItem(moveToRoot)

        menu.addItem(ClosureMenuItem(L10n.tr("Share…", "共享…")) { [weak anchor] in
            guard let anchor else { return }
            NSSharingServicePicker(items: urls).show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        })

        // Safe optional ordered export (numbered copies in staging/chosen folder; originals untouched).
        menu.addItem(.separator())
        let orderedRoot = NSMenuItem(title: L10n.tr("Ordered Export (Keep Originals)", "有序导出（不改原件）"), action: nil, keyEquivalent: "")
        let orderedMenu = NSMenu()
        orderedMenu.addItem(ClosureMenuItem(L10n.tr("Stage Numbered Copies in Temp & Open Shelf", "生成临时编号副本（01_…）并打开新暂存栏")) {
            Self.stageOrderedCopies(urls, label: shelf.effectiveTitle, openInNewShelf: true)
        })
        orderedMenu.addItem(ClosureMenuItem(L10n.tr("Stage Numbered Copies in Temp & Show in Finder", "生成临时编号副本（01_…）并在 Finder 显示")) {
            Self.stageOrderedCopies(urls, label: shelf.effectiveTitle, openInNewShelf: false)
        })
        orderedMenu.addItem(ClosureMenuItem(L10n.tr("Export Numbered Copies to Folder…", "导出编号副本到指定文件夹…")) {
            Self.exportOrderedCopiesToChosenFolder(urls)
        })
        orderedRoot.submenu = orderedMenu
        menu.addItem(orderedRoot)

        // Manual reordering shortcuts when shelf has multiple items.
        if shelf.items.count > 1 {
            menu.addItem(.separator())
            let reorderRoot = NSMenuItem(title: L10n.tr("Reorder", "调整顺序"), action: nil, keyEquivalent: "")
            let reorderMenu = NSMenu()
            reorderMenu.addItem(ClosureMenuItem(L10n.tr("Move Earlier (⌥↑)", "前移一位 (⌥↑)")) {
                shelf.stepItems(ids, delta: -1)
            })
            reorderMenu.addItem(ClosureMenuItem(L10n.tr("Move Later (⌥↓)", "后移一位 (⌥↓)")) {
                shelf.stepItems(ids, delta: 1)
            })
            reorderMenu.addItem(.separator())
            reorderMenu.addItem(ClosureMenuItem(L10n.tr("Move to Front", "移至最前")) {
                shelf.moveItemsToFront(ids)
            })
            reorderMenu.addItem(ClosureMenuItem(L10n.tr("Move to End", "移至最后")) {
                shelf.moveItemsToEnd(ids)
            })
            reorderRoot.submenu = reorderMenu
            menu.addItem(reorderRoot)
        }

        menu.addItem(.separator())
        let removeTitle = isPlural
            ? L10n.tr("Remove \(items.count) Files from Shelf", "从暂存栏移除 \(items.count) 个文件")
            : L10n.tr("Remove from Shelf", "从暂存栏移除")
        menu.addItem(ClosureMenuItem(removeTitle) {
            shelf.remove(ids)
        })
        return menu
    }

    static func stageOrderedCopies(_ urls: [URL], label: String?, openInNewShelf: Bool) {
        do {
            let result = try OrderedExporter.exportToTemporaryStaging(urls, label: label)
            if openInNewShelf, let manager = ShelfManager.active {
                let stagedTitle = (label.map { "\($0) (01–\(String(format: "%02d", result.sourceCount)))" })
                    ?? L10n.tr("Ordered Copies", "有序副本")
                let newShelf = manager.newShelf(with: result.exportedURLs, title: stagedTitle)
                newShelf.setSort(mode: .name, direction: .ascending)
                newShelf.isExpanded = true
            } else {
                FileActions.reveal(result.exportedURLs)
            }
            ToastController.shared.show(
                Toast(
                    systemImage: "list.number",
                    title: L10n.tr("Created \(result.sourceCount) ordered copies", "已生成 \(result.sourceCount) 个有序副本"),
                    subtitle: L10n.tr("Originals untouched", "原文件未做任何修改")
                )
            )
        } catch {
            ToastController.shared.show(
                Toast(
                    systemImage: "exclamationmark.triangle",
                    title: L10n.tr("Ordered export failed", "有序导出失败"),
                    subtitle: error.localizedDescription
                ),
                for: .seconds(3.5)
            )
        }
    }

    static func exportOrderedCopiesToChosenFolder(_ urls: [URL]) {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("Export Ordered Copies (01_…) to…", "导出有序编号副本（01_…）到…")
        panel.prompt = L10n.tr("Export Copies", "导出副本")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = FileActions.startingFolder(for: urls)
        NSApp.activate()
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        do {
            let result = try OrderedExporter.exportCopies(urls, into: destination)
            FileActions.reveal(result.exportedURLs)
            ToastController.shared.show(
                Toast(
                    systemImage: "list.number",
                    title: L10n.tr("Exported \(result.sourceCount) ordered copies", "已导出 \(result.sourceCount) 个有序副本"),
                    subtitle: destination.lastPathComponent
                )
            )
        } catch {
            ToastController.shared.show(
                Toast(
                    systemImage: "exclamationmark.triangle",
                    title: L10n.tr("Ordered export failed", "有序导出失败"),
                    subtitle: error.localizedDescription
                ),
                for: .seconds(3.5)
            )
        }
    }

    private static func destinationSubmenu(urls: [URL], isMove: Bool) -> NSMenu {
        let submenu = NSMenu()
        let favorites = Preferences.shared.favoriteDestinations
        for fav in favorites {
            let item = ClosureMenuItem(fav.name) {
                guard let folder = fav.resolve() else {
                    ToastController.shared.show(
                        Toast(
                            systemImage: "exclamationmark.triangle",
                            title: L10n.tr("Folder not found", "未找到目标文件夹"),
                            subtitle: fav.path
                        ),
                        for: .seconds(3)
                    )
                    return
                }
                if isMove {
                    let result = FileActions.moveDirectly(urls, into: folder)
                    if result.movedCount > 0 {
                        ShelfManager.active?.relocate(result.moves)
                        ToastController.shared.show(
                            Toast(
                                systemImage: "folder",
                                title: L10n.tr("Moved \(result.movedCount) files", "已移动 \(result.movedCount) 个文件"),
                                subtitle: folder.lastPathComponent
                            )
                        )
                    }
                } else {
                    let result = FileActions.copy(urls, into: folder)
                    if !result.copied.isEmpty {
                        ToastController.shared.show(
                            Toast(
                                systemImage: "doc.on.doc",
                                title: L10n.tr("Copied \(result.copied.count) files", "已复制 \(result.copied.count) 个文件"),
                                subtitle: folder.lastPathComponent
                            )
                        )
                    }
                }
            }
            item.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            submenu.addItem(item)
        }

        if !favorites.isEmpty {
            submenu.addItem(.separator())
        }

        submenu.addItem(ClosureMenuItem(L10n.tr("Choose Folder…", "选择文件夹…")) {
            if isMove {
                if let result = FileActions.moveWithPrompt(urls), result.movedCount > 0 {
                    ShelfManager.active?.relocate(result.moves)
                    ToastController.shared.show(
                        Toast(
                            systemImage: "folder",
                            title: L10n.tr("Moved \(result.movedCount) files", "已移动 \(result.movedCount) 个文件"),
                            subtitle: result.destination.lastPathComponent
                        )
                    )
                }
            } else if let result = FileActions.copyWithPrompt(urls), result.copiedCount > 0 {
                ToastController.shared.show(
                    Toast(
                        systemImage: "doc.on.doc",
                        title: L10n.tr("Copied \(result.copiedCount) files", "已复制 \(result.copiedCount) 个文件"),
                        subtitle: result.destination.lastPathComponent
                    )
                )
            }
        })
        return submenu
    }
}

/// An `NSMenuItem` that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func run() {
        handler()
    }
}
