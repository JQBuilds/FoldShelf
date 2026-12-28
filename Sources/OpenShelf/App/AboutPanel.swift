import AppKit

/// The standard About panel (icon, name, version, copyright) with links to
/// FoldShelf's GitHub repository and upstream OpenShelf attribution (MIT).
@MainActor
enum AboutPanel {
    static let website = URL(string: "https://github.com/JQBuilds/FoldShelf")!
    static let source = URL(string: "https://github.com/JQBuilds/FoldShelf")!
    static let upstream = URL(string: "https://github.com/Manan-Santoki/OpenShelf")!

    static func show() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    static var credits: NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ]
        func link(_ title: String, _ url: URL) -> NSAttributedString {
            NSAttributedString(string: title, attributes: base.merging([.link: url]) { $1 })
        }
        let text = NSMutableAttributedString()
        text.append(link("FoldShelf on GitHub", source))
        text.append(NSAttributedString(string: "  ·  ", attributes: base))
        text.append(link("Based on OpenShelf (MIT)", upstream))
        return text
    }
}
