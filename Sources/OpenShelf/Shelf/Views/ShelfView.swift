import AppKit
import SwiftUI

struct ShelfView: View {
    let shelf: Shelf
    let close: () -> Void
    var onBeginManualMove: () -> Void = {}
    @State private var isShown = false
    @Bindable private var preferences = Preferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Observe language so CN/EN switches update every shelf live.
        let _ = preferences.language
        content
            .scaleEffect(isShown || reduceMotion ? 1 : 0.96)
            .opacity(isShown ? 1 : 0)
            .onAppear {
                withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.18)) {
                    isShown = true
                }
            }
    }

    private var content: some View {
        VStack(spacing: 0) {
            ShelfHeader(shelf: shelf, close: close, onBeginManualMove: onBeginManualMove)
            if shelf.isExpanded && !shelf.items.isEmpty {
                ShelfSortBar(shelf: shelf)
            }
            // Each view is laid out once, at its own final size, and the window
            // grows or shrinks over it.
            ZStack(alignment: bodyAlignment) {
                if shelf.items.isEmpty {
                    EmptyShelfView(shelf: shelf)
                        .frame(width: bodySize(isExpanded: false).width, height: bodySize(isExpanded: false).height)
                } else if shelf.isExpanded {
                    ExpandedShelfView(shelf: shelf)
                        .frame(width: bodySize(isExpanded: true).width, height: bodySize(isExpanded: true).height)
                        .transition(.identity)
                } else {
                    CollapsedShelfView(shelf: shelf)
                        .frame(width: bodySize(isExpanded: false).width, height: bodySize(isExpanded: false).height)
                        .transition(.identity)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: bodyAlignment)
        }
        .animation(.smooth(duration: 0.25), value: shelf.items.map(\.id))
        .background {
            ShelfBackground(
                dockedEdge: shelf.dockedEdge,
                colorTag: shelf.colorTag,
                isDropTargeted: shelf.isDropTargeted
            )
        }
        .clipShape(ShelfBackground.shape(dockedEdge: shelf.dockedEdge))
    }

    /// The window's size in that state, less header (and sort bar when expanded).
    private func bodySize(isExpanded: Bool) -> CGSize {
        let size = ShelfLayout.size(itemCount: shelf.items.count, isExpanded: isExpanded, viewMode: shelf.viewMode)
        let chrome = ShelfLayout.headerHeight + (isExpanded && !shelf.items.isEmpty ? ShelfLayout.sortBarHeight : 0)
        return CGSize(width: size.width, height: max(0, size.height - chrome))
    }

    /// Pinned to the side the window doesn't move: the top, and the docked
    /// edge (or trailing when upper-right anchored, or middle when free-floating).
    private var bodyAlignment: Alignment {
        switch shelf.dockedEdge {
        case .left: .topLeading
        case .right: .topTrailing
        case nil: shelf.anchorsTopRight ? .topTrailing : .top
        }
    }
}

private struct ShelfHeader: View {
    let shelf: Shelf
    let close: () -> Void
    var onBeginManualMove: () -> Void = {}

    var body: some View {
        HStack(spacing: 4) {
            HeaderButton(
                systemImage: "xmark",
                help: L10n.tr("Close shelf (files are not touched)", "关闭暂存栏（不会改动原文件）"),
                action: close
            )

            Spacer(minLength: 2)

            HStack(spacing: 5) {
                if let tint = shelf.colorTag.tintColor {
                    Circle()
                        .fill(tint)
                        .frame(width: 6, height: 6)
                }
                if shelf.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(shelf.colorTag.tintColor ?? Color.secondary)
                }
                Text(headerTitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.82))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .allowsHitTesting(false)

            Spacer(minLength: 2)

            ShelfOptionsButton(shelf: shelf)

            if shelf.isExpanded {
                HeaderButton(
                    systemImage: shelf.viewMode == .grid ? "list.bullet" : "square.grid.2x2",
                    help: shelf.viewMode == .grid
                        ? L10n.tr("Show as list", "切换为列表视图")
                        : L10n.tr("Show as grid", "切换为网格视图")
                ) { shelf.viewMode.toggle() }
            }
            if !shelf.items.isEmpty {
                HeaderButton(
                    systemImage: shelf.isExpanded ? "chevron.up" : "chevron.down",
                    help: shelf.isExpanded
                        ? L10n.tr("Collapse", "折叠暂存栏")
                        : L10n.tr("Show all files", "展开查看全部文件")
                ) { withAnimation(.smooth(duration: 0.25)) { shelf.isExpanded.toggle() } }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: ShelfLayout.headerHeight)
        .background(WindowDragArea(onDragBegin: onBeginManualMove))
    }

    private var headerTitle: String {
        if let title = shelf.effectiveTitle {
            return shelf.items.isEmpty ? title : "\(title) · \(shelf.items.count)"
        }
        return L10n.fileCount(shelf.items.count)
    }
}

/// Restrained options menu button in the shelf header: Rename, Color Tag, Pin, Sort, Ordered Export.
private struct ShelfOptionsButton: View {
    let shelf: Shelf
    @State private var isHovered = false

    var body: some View {
        Menu {
            Button(L10n.tr("Rename Shelf…", "重命名暂存栏…")) {
                Self.promptRename(for: shelf)
            }
            Button(shelf.isPinned ? L10n.tr("Unpin Shelf", "取消固定") : L10n.tr("Pin Shelf", "固定暂存栏")) {
                shelf.isPinned.toggle()
            }

            Menu(L10n.tr("Color Tag", "颜色标签")) {
                ForEach(ShelfColorTag.allCases) { tag in
                    Button {
                        shelf.colorTag = tag
                    } label: {
                        if shelf.colorTag == tag {
                            Label(L10n.colorTagTitle(tag), systemImage: "checkmark")
                        } else {
                            Text(L10n.colorTagTitle(tag))
                        }
                    }
                }
            }

            if !shelf.items.isEmpty {
                Divider()
                Menu(L10n.tr("Sort By", "排序方式")) {
                    ForEach(ShelfSortMode.allCases, id: \.self) { mode in
                        Button {
                            shelf.setSort(mode: mode)
                        } label: {
                            if shelf.sortMode == mode {
                                Label(L10n.sortModeTitle(mode), systemImage: "checkmark")
                            } else {
                                Text(L10n.sortModeTitle(mode))
                            }
                        }
                    }
                    Divider()
                    Button(L10n.sortDirectionTitle(shelf.sortDirection == .ascending ? .descending : .ascending, for: shelf.sortMode)) {
                        shelf.toggleSortDirection()
                    }
                }

                Divider()
                Button(L10n.tr("Stage Ordered Copies (01_…) in Temp", "生成有序编号副本（01_…）并打开")) {
                    ShelfMenu.stageOrderedCopies(shelf.selectionOrAll.map(\.url), label: shelf.effectiveTitle, openInNewShelf: true)
                }
                Button(L10n.tr("Export Ordered Copies to Folder…", "导出有序编号副本到文件夹…")) {
                    ShelfMenu.exportOrderedCopiesToChosenFolder(shelf.selectionOrAll.map(\.url))
                }
                Divider()
                Button(L10n.tr("Copy All Paths", "复制全部路径")) {
                    FileActions.copyPaths(shelf.selectionOrAll.map(\.url))
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(.primary.opacity(isHovered ? 0.10 : 0)))
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.tr("Shelf options", "暂存栏选项"))
        .onHover { isHovered = $0 }
    }

    @MainActor
    private static func promptRename(for shelf: Shelf) {
        let alert = NSAlert()
        alert.messageText = L10n.tr("Rename Shelf", "重命名暂存栏")
        alert.informativeText = L10n.tr("Leave empty to use the default title.", "留空将恢复默认标题。")
        alert.addButton(withTitle: L10n.tr("Save", "保存"))
        alert.addButton(withTitle: L10n.tr("Cancel", "取消"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = shelf.customTitle ?? ""
        field.placeholderString = shelf.watchedFolderName ?? L10n.tr("e.g. Screenshots Batch", "例如：实验截图批次")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            shelf.customTitle = trimmed.isEmpty ? nil : trimmed
        }
    }
}

/// Compact, quiet sort bar shown when expanded: makes active sort mode & direction explicit.
private struct ShelfSortBar: View {
    let shelf: Shelf
    @State private var isDirectionHovered = false
    @State private var isExportHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(ShelfSortMode.allCases, id: \.self) { mode in
                    Button {
                        shelf.setSort(mode: mode)
                    } label: {
                        if shelf.sortMode == mode {
                            Label(L10n.sortModeTitle(mode), systemImage: "checkmark")
                        } else {
                            Text(L10n.sortModeTitle(mode))
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 9, weight: .medium))
                    Text(L10n.sortModeShort(shelf.sortMode))
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(.primary.opacity(0.06)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.tr("Change sort order", "切换排序方式"))

            Button {
                withAnimation(.smooth(duration: 0.2)) {
                    shelf.toggleSortDirection()
                }
            } label: {
                Image(systemName: shelf.sortDirection == .ascending ? "arrow.up" : "arrow.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(.primary.opacity(isDirectionHovered ? 0.10 : 0)))
            }
            .buttonStyle(.plain)
            .help(L10n.sortDirectionTitle(shelf.sortDirection, for: shelf.sortMode))
            .onHover { isDirectionHovered = $0 }

            Spacer(minLength: 4)

            if !shelf.selection.isEmpty {
                Text(L10n.tr("\(shelf.selection.count) selected", "已选 \(shelf.selection.count) 项"))
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button {
                ShelfMenu.stageOrderedCopies(
                    shelf.selectionOrAll.map(\.url),
                    label: shelf.effectiveTitle,
                    openInNewShelf: true
                )
            } label: {
                Image(systemName: "list.number")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.primary.opacity(isExportHovered ? 0.10 : 0)))
            }
            .buttonStyle(.plain)
            .help(L10n.tr("Create ordered numbered copies (01_…) in temp staging without touching originals", "生成临时有序编号副本（01_…），不修改原文件"))
            .onHover { isExportHovered = $0 }
        }
        .padding(.horizontal, 10)
        .frame(height: ShelfLayout.sortBarHeight)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(.primary.opacity(0.07))
                .frame(height: 0.5)
        }
    }
}

private struct HeaderButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(.primary.opacity(isHovered ? 0.10 : 0)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
        .accessibilityLabel(help)
        .onHover { isHovered = $0 }
    }
}

private struct EmptyShelfView: View {
    let shelf: Shelf

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(shelf.colorTag.tintColor ?? Color.secondary)
            Text(L10n.tr("Drop files here", "拖放文件到此处"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.bottom, 8)
    }
}

/// The stacked preview shown when a shelf is collapsed. Dragging it drags every file
/// in canonical order (oldest capture first by default).
private struct CollapsedShelfView: View {
    let shelf: Shelf
    @State private var isHovered = false

    var body: some View {
        StackPreview(
            items: shelf.collapsedPreviewItems,
            totalCount: shelf.items.count,
            badgeColor: shelf.colorTag.tintColor ?? Color.accentColor,
            isSpread: isHovered
        )
        .frame(width: ShelfLayout.collapsedPreviewSide, height: ShelfLayout.collapsedPreviewSide)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering }
        }
        .overlay {
            DragSourceArea(
                isSelected: { true },
                dragItems: { shelf.outboundDragItems() },
                onSelect: { _ in },
                onDoubleClick: { withAnimation(.smooth(duration: 0.25)) { shelf.isExpanded = true } },
                menu: { anchor in ShelfMenu.make(for: shelf.items, in: shelf, anchor: anchor) },
                onDragEnded: { dragged, operation in shelf.didDragOut(dragged, operation: operation, removeDragged: Preferences.shared.removeAfterDragOut) },
                onDragBegan: { Shelf.activeDragSource = shelf }
            )
        }
        .padding(.bottom, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.tr(
            "\(shelf.items.count) files. Drag to move them, double-click to show all.",
            "\(shelf.items.count) 个文件。拖动以全部拖出，双击展开查看。"
        ))
    }
}

private struct StackPreview: View {
    let items: [ShelfItem]
    let totalCount: Int
    var badgeColor: Color = .accentColor
    /// Fans the stack out further, e.g. while hovered.
    var isSpread = false

    var body: some View {
        ZStack {
            // Draw in reverse so items[0] (first in Grid, List, and outbound drag) sits on top.
            ForEach(Array(items.enumerated()).reversed(), id: \.element.id) { index, item in
                let depth = CGFloat(index)
                let spread: CGFloat = isSpread ? 1.8 : 1
                Thumbnail(item: item)
                    .frame(width: ShelfLayout.collapsedThumbnailSide, height: ShelfLayout.collapsedThumbnailSide)
                    .rotationEffect(.degrees(Double(depth * spread) * -6.5))
                    .offset(x: depth * spread * -5, y: depth * spread * -3)
                    .shadow(color: .black.opacity(0.18), radius: 3, y: 1.5)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if totalCount > 1 {
                Text("\(totalCount)")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6.5)
                    .frame(minWidth: 24, minHeight: 24)
                    .background(Capsule().fill(badgeColor))
                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                    .offset(x: 6, y: 4)
            }
        }
    }
}

private struct ExpandedShelfView: View {
    let shelf: Shelf
    /// Item frames in the content's coordinate space, for rubber-band hit testing.
    @State private var frames = ItemFrames()
    @State private var band: CGRect?
    @State private var selectionBeforeBand: Set<ShelfItem.ID>?

    private static let space = "shelfContent"

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    items
                        .padding(ShelfLayout.contentPadding)
                        .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
                        .background { RubberBandArea(onChange: updateBand, onClick: { shelf.selection.removeAll() }) }
                        .overlay(alignment: .topLeading) { bandOverlay }
                        .coordinateSpace(.named(Self.space))
                }
                .scrollIndicators(ShelfLayout.needsScrolling(itemCount: shelf.items.count, viewMode: shelf.viewMode) ? .automatic : .never)
                .onChange(of: shelf.scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(target, anchor: .center) }
                    shelf.scrollTarget = nil
                }
            }
        }
    }

    @ViewBuilder
    private var items: some View {
        switch shelf.viewMode {
        case .grid:
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(ShelfLayout.tileSize.width), spacing: ShelfLayout.tileSpacing), count: ShelfLayout.gridColumns),
                spacing: ShelfLayout.tileSpacing
            ) {
                ForEach(Array(shelf.items.enumerated()), id: \.element.id) { index, item in
                    ItemTile(
                        item: item,
                        orderNumber: index + 1,
                        isSelected: shelf.selection.contains(item.id),
                        reorderInsertion: shelf.reorderInsertion?.itemID == item.id ? shelf.reorderInsertion : nil
                    )
                    .overlay { ItemDragArea(shelf: shelf, item: item) }
                    .modifier(TracksFrame(id: item.id, frames: frames, shelf: shelf, space: Self.space))
                    .id(item.id)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
        case .list:
            LazyVStack(spacing: 2) {
                ForEach(Array(shelf.items.enumerated()), id: \.element.id) { index, item in
                    ItemRow(
                        item: item,
                        orderNumber: index + 1,
                        isSelected: shelf.selection.contains(item.id),
                        reorderInsertion: shelf.reorderInsertion?.itemID == item.id ? shelf.reorderInsertion : nil
                    )
                    .overlay { ItemDragArea(shelf: shelf, item: item) }
                    .modifier(TracksFrame(id: item.id, frames: frames, shelf: shelf, space: Self.space))
                    .id(item.id)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
    }

    @ViewBuilder
    private var bandOverlay: some View {
        if let band {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.accentColor.opacity(0.14))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.accentColor.opacity(0.75), lineWidth: 1))
                .frame(width: band.width, height: band.height)
                .offset(x: band.minX, y: band.minY)
                .allowsHitTesting(false)
        }
    }

    private func updateBand(_ rect: CGRect?, modifiers: NSEvent.ModifierFlags) {
        guard let rect else {
            band = nil
            selectionBeforeBand = nil
            return
        }
        let initial = selectionBeforeBand ?? shelf.selection
        selectionBeforeBand = initial
        band = rect
        let visible = frames.byID.filter { id, _ in shelf.items.contains { $0.id == id } }
        shelf.selection = RubberBand.selection(itemFrames: visible, rect: rect, initial: initial, modifiers: modifiers)
    }
}

/// Item frames kept outside SwiftUI state, so measuring doesn't trigger re-renders.
private final class ItemFrames {
    var byID: [ShelfItem.ID: CGRect] = [:]
}

private struct TracksFrame: ViewModifier {
    let id: ShelfItem.ID
    let frames: ItemFrames
    let shelf: Shelf
    let space: String

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(space))
            } action: { frame in
                frames.byID[id] = frame
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { globalFrame in
                shelf.itemWindowFrames[id] = globalFrame
            }
    }
}

private struct ItemTile: View {
    let item: ShelfItem
    let orderNumber: Int
    let isSelected: Bool
    let reorderInsertion: Shelf.ReorderInsertion?
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 4) {
            Thumbnail(item: item)
                .frame(width: 58, height: 58)
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.primary.opacity(isSelected ? 0.13 : isHovered ? 0.06 : 0))
                )
                .overlay(alignment: .topLeading) {
                    Text("\(orderNumber)")
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule().fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08))
                        )
                        .offset(x: -2, y: -2)
                }
            Text(item.name)
                .font(.system(size: 10.5))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(Capsule().fill(isSelected ? Color.accentColor : .clear))
        }
        .frame(width: ShelfLayout.tileSize.width, height: ShelfLayout.tileSize.height, alignment: .top)
        .overlay(alignment: reorderInsertion?.after == true ? .trailing : .leading) {
            if reorderInsertion != nil {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 2.5, height: 68)
                    .offset(x: reorderInsertion?.after == true ? 4 : -4)
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(orderNumber). \(item.name)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ItemRow: View {
    let item: ShelfItem
    let orderNumber: Int
    let isSelected: Bool
    let reorderInsertion: Shelf.ReorderInsertion?
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Text(String(format: "%02d", orderNumber))
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                .frame(width: 18, alignment: .trailing)

            Thumbnail(item: item)
                .frame(width: 22, height: 22)

            Text(item.name)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)

            if let time = item.formattedCaptureTime {
                Text(time)
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: ShelfLayout.rowHeight)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor : Color.primary.opacity(isHovered ? 0.05 : 0))
        )
        .overlay(alignment: reorderInsertion?.after == true ? .bottom : .top) {
            if reorderInsertion != nil {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 6)
            }
        }
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(orderNumber). \(item.name)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Click, drag and context-menu handling for one item in an expanded shelf.
private struct ItemDragArea: View {
    let shelf: Shelf
    let item: ShelfItem

    var body: some View {
        DragSourceArea(
            isSelected: { shelf.selection.contains(item.id) },
            dragItems: { shelf.outboundDragItems(for: item) },
            onSelect: { modifiers in shelf.select(item, modifiers: modifiers) },
            onDoubleClick: { FileActions.open(shelf.targets(for: item).map(\.url)) },
            menu: { anchor in ShelfMenu.make(for: shelf.targets(for: item), in: shelf, anchor: anchor) },
            onDragEnded: { dragged, operation in shelf.didDragOut(dragged, operation: operation, removeDragged: Preferences.shared.removeAfterDragOut) },
            onDragBegan: { Shelf.activeDragSource = shelf }
        )
    }
}

private struct Thumbnail: View {
    let item: ShelfItem
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Image(nsImage: item.thumbnail)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .onAppear { item.loadThumbnail(side: 160, scale: displayScale) }
    }
}

private struct ShelfBackground: View {
    let dockedEdge: ShelfEdge?
    let colorTag: ShelfColorTag
    let isDropTargeted: Bool

    var body: some View {
        let shape = Self.shape(dockedEdge: dockedEdge)
        let borderColor: Color = if isDropTargeted {
            Color.accentColor
        } else if let tint = colorTag.tintColor {
            tint.opacity(0.32)
        } else {
            Color.primary.opacity(0.11)
        }

        shape
            .fill(.regularMaterial)
            .overlay {
                if let tint = colorTag.tintColor {
                    shape.fill(tint.opacity(0.045))
                }
            }
            .overlay { shape.fill(Color.accentColor.opacity(isDropTargeted ? 0.14 : 0)) }
            .overlay {
                shape.strokeBorder(borderColor, lineWidth: isDropTargeted ? 2 : 1)
            }
            .animation(.easeOut(duration: 0.15), value: isDropTargeted)
    }

    /// Square off the corners that touch the screen edge when docked.
    static func shape(dockedEdge: ShelfEdge?) -> UnevenRoundedRectangle {
        let radius = ShelfLayout.cornerRadius
        let cornerRadii = switch dockedEdge {
        case .left: RectangleCornerRadii(topLeading: 0, bottomLeading: 0, bottomTrailing: radius, topTrailing: radius)
        case .right: RectangleCornerRadii(topLeading: radius, bottomLeading: radius, bottomTrailing: 0, topTrailing: 0)
        case nil: RectangleCornerRadii(topLeading: radius, bottomLeading: radius, bottomTrailing: radius, topTrailing: radius)
        }
        return UnevenRoundedRectangle(cornerRadii: cornerRadii, style: .continuous)
    }
}
