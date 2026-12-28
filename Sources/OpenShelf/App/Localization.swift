import Foundation

/// Lightweight, live-switching Simplified Chinese / English localization helper.
/// Retains English product names (`OpenShelf`, `Quick Look`, `Finder`, `Convert`,
/// `Tools`, `Actions`, `AirDrop`, `EXIF`, `Shortcuts`) and technical terms.
@MainActor
enum L10n {
    static var isChinese: Bool {
        Preferences.shared.language.resolved() == .zhHans
    }

    /// Selects the Simplified Chinese or English string based on the active language preference.
    static func tr(_ en: String, _ zh: String) -> String {
        isChinese ? zh : en
    }

    static func sortModeTitle(_ mode: ShelfSortMode) -> String {
        switch mode {
        case .captureTime: tr("Capture Time", "拍摄时间")
        case .addedTime: tr("Added Time", "添加时间")
        case .name: tr("Name", "名称")
        case .manual: tr("Manual Order", "手动排序")
        }
    }

    static func sortModeShort(_ mode: ShelfSortMode) -> String {
        switch mode {
        case .captureTime: tr("Capture", "拍摄")
        case .addedTime: tr("Added", "添加")
        case .name: tr("Name", "名称")
        case .manual: tr("Manual", "手动")
        }
    }

    static func sortDirectionTitle(_ direction: ShelfSortDirection, for mode: ShelfSortMode) -> String {
        switch (mode, direction) {
        case (.captureTime, .ascending): tr("Oldest First (S1 → Sn)", "最早优先 (S1 → Sn)")
        case (.captureTime, .descending): tr("Newest First (Sn → S1)", "最新优先 (Sn → S1)")
        case (.addedTime, .ascending): tr("First Added First", "先添加优先")
        case (.addedTime, .descending): tr("Last Added First", "后添加优先")
        case (.name, .ascending): tr("A → Z (Natural)", "A → Z（自然序）")
        case (.name, .descending): tr("Z → A (Natural)", "Z → A（自然序）")
        case (.manual, _): tr("Reverse Current Order", "反转当前顺序")
        }
    }

    static func colorTagTitle(_ color: ShelfColorTag) -> String {
        switch color {
        case .none: tr("None", "无颜色")
        case .slate: tr("Slate", "石板灰")
        case .blue: tr("Blue", "蓝色")
        case .teal: tr("Teal", "青色")
        case .green: tr("Green", "绿色")
        case .amber: tr("Amber", "琥珀黄")
        case .rose: tr("Rose", "玫瑰红")
        case .violet: tr("Violet", "紫罗兰")
        }
    }

    static func shakeSensitivityTitle(_ sensitivity: ShakeSensitivity) -> String {
        switch sensitivity {
        case .low: tr("Low (Firm Shake)", "低（大幅摇晃）")
        case .medium: tr("Medium (Balanced)", "中（均衡）")
        case .high: tr("High (Light Shake)", "高（轻摇触发）")
        }
    }

    static func menuBarDropBehaviorTitle(_ behavior: MenuBarDropBehavior) -> String {
        switch behavior {
        case .addToRecentOrNew: tr("Add to Recent Shelf (or Create New)", "加入最近暂存栏（无则新建）")
        case .newShelf: tr("Always Create New Shelf", "始终新建暂存栏")
        }
    }

    static func languageTitle(_ language: AppLanguage) -> String {
        switch language {
        case .system: tr("Follow System", "跟随系统")
        case .zhHans: "简体中文"
        case .en: "English"
        }
    }

    static func fileCount(_ count: Int) -> String {
        if isChinese {
            return count == 0 ? "空暂存栏" : "\(count) 个文件"
        }
        switch count {
        case 0: return "Shelf"
        case 1: return "1 file"
        default: return "\(count) files"
        }
    }
}
