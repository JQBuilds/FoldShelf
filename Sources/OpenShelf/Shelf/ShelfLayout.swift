import CoreGraphics

/// Window sizes for each shelf state.
enum ShelfLayout {
    static let headerHeight: CGFloat = 38
    /// Compact sort & quick-action sub-bar shown only when expanded and non-empty.
    static let sortBarHeight: CGFloat = 26
    static let cornerRadius: CGFloat = 18
    static let gridColumns = 3
    static let tileSize = CGSize(width: 88, height: 100)
    static let tileSpacing: CGFloat = 8
    static let rowHeight: CGFloat = 36
    static let contentPadding: CGFloat = 10
    static let maxHeight: CGFloat = 480

    static let emptySize = CGSize(width: 196, height: 138)
    static let collapsedSize = CGSize(width: 210, height: 224)
    static let collapsedPreviewSide: CGFloat = 150
    static let collapsedThumbnailSide: CGFloat = 122

    static var expandedWidth: CGFloat {
        CGFloat(gridColumns) * tileSize.width + CGFloat(gridColumns - 1) * tileSpacing + contentPadding * 2
    }

    static func size(itemCount: Int, isExpanded: Bool, viewMode: ShelfViewMode) -> CGSize {
        guard itemCount > 0 else { return emptySize }
        guard isExpanded else { return collapsedSize }
        return CGSize(width: expandedWidth, height: min(expandedHeight(itemCount: itemCount, viewMode: viewMode), maxHeight))
    }

    /// Whether an expanded shelf is too tall to show every file at once.
    static func needsScrolling(itemCount: Int, viewMode: ShelfViewMode) -> Bool {
        expandedHeight(itemCount: itemCount, viewMode: viewMode) > maxHeight
    }

    /// The height that fits every file, before `maxHeight` caps it.
    private static func expandedHeight(itemCount: Int, viewMode: ShelfViewMode) -> CGFloat {
        let contentHeight: CGFloat
        switch viewMode {
        case .grid:
            let rows = (itemCount + gridColumns - 1) / gridColumns
            contentHeight = CGFloat(rows) * tileSize.height + CGFloat(rows - 1) * tileSpacing
        case .list:
            contentHeight = CGFloat(itemCount) * rowHeight
        }
        return headerHeight + sortBarHeight + contentHeight + contentPadding * 2
    }
}
