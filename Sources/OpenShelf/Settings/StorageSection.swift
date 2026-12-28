import AppKit
import SwiftUI

/// Settings → General → Storage: what OpenShelf keeps on this Mac, how much
/// room it takes, and removing it, a piece at a time or all at once.
struct StorageSection: View {
    let storage: StorageModel
    @State private var isConfirmingRemoveAll = false

    var body: some View {
        Section {
            ForEach(storage.items) { item in
                StorageRow(item: item, storage: storage)
            }
            LabeledContent {
                HStack(spacing: 10) {
                    SizeText(bytes: storage.total)
                    Button("Remove All…") { isConfirmingRemoveAll = true }
                }
            } label: {
                Text(L10n.tr("All FoldShelf data", "全部 FoldShelf 数据"))
                if let failure = storage.failure {
                    Text(failure)
                        .foregroundStyle(.red)
                }
            }
            .confirmationDialog(L10n.tr("Remove all of FoldShelf’s data?", "移除全部 FoldShelf 数据？"), isPresented: $isConfirmingRemoveAll) {
                Button(L10n.tr("Move to Trash and Quit", "移至废纸篓并退出"), role: .destructive) { storage.removeAll() }
            } message: {
                Text(L10n.tr(
                    "The tools FoldShelf installed, speech models, practice files, files from Shortcuts, saved shelves, watched folders and caches go to the Trash, and its settings are reset. Then FoldShelf quits. Files you converted or edited stay where they are.",
                    "FoldShelf 安装的扩展工具、语音模型、练习文件、快捷指令保留文件、暂存栏记录、监控文件夹与缓存将被移至废纸篓并重置设置，随后退出应用。原文件不受影响。"
                ))
            }
        } header: {
            Text(L10n.tr("Storage", "存储空间"))
        } footer: {
            Text(L10n.tr(
                "What FoldShelf keeps in ~/Library/Application Support/\(AppEnvironment.supportFolderName) and its caches. Removing moves it to the Trash. To uninstall, choose Remove All, then drag FoldShelf from Applications to the Trash.",
                "展示 FoldShelf 保存在 ~/Library/Application Support/\(AppEnvironment.supportFolderName) 与缓存中的数据。卸载时可先点「Remove All」，再将 FoldShelf 移至废纸篓。"
            ))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear { storage.refresh() }
    }
}

/// One thing OpenShelf keeps, its size, and Remove or Clear.
private struct StorageRow: View {
    let item: StorageItem
    let storage: StorageModel
    @State private var isConfirming = false

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                SizeText(bytes: storage.sizes[item])
                if let reveal {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([reveal])
                    } label: {
                        Image(systemName: "magnifyingglass.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Show in Finder")
                    .accessibilityLabel("Show \(item.title) in Finder")
                }
                if let action = item.action {
                    Button(action) { isConfirming = true }
                }
            }
        } label: {
            Text(item.title)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(item.caption)
        }
        .confirmationDialog(item.confirmationTitle, isPresented: $isConfirming) {
            Button(item == .caches ? "Clear" : "Move to Trash", role: .destructive) { storage.remove(item) }
        } message: {
            Text(item.confirmationMessage)
        }
    }

    /// What Show in Finder selects.
    private var reveal: URL? {
        let locations = storage.locations
        return switch item {
        case .settings: StorageLocations.exists(locations.preferences) ? locations.preferences : nil
        default: locations.urls(of: item, installed: storage.installer.installed).first
        }
    }
}

/// A size, or a dash while it's being measured.
private struct SizeText: View {
    let bytes: Int64?

    var body: some View {
        Text(bytes.map(StorageSize.formatted) ?? "—")
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }
}
