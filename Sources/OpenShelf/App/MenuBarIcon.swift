import AppKit
import SwiftUI

/// FoldShelf's geometric faceted-shelf menu-bar emblem:
/// a solid isometric sheet floating above a solid-left / hollow-right folded cradle.
enum MenuBarIcon {
    /// A template image, which adapts to light and dark menu bars automatically.
    static let image = emblem(color: nil)

    /// Rendered in system blue while an in-app update is ready to install.
    static let updateAvailableImage = emblem(color: .systemBlue)

    private static func emblem(color: NSColor?) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let s = min(rect.width, rect.height)
            let ox = rect.minX + (rect.width - s) / 2
            let oy = rect.minY + (rect.height - s) / 2
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + x * s, y: oy + y * s)
            }

            let ink = (color ?? .black).cgColor
            context.setFillColor(ink)

            let t: CGFloat = 0.082
            let dy = t * 1.16

            // Top solid isometric diamond sheet
            let top = CGMutablePath()
            top.move(to: pt(0.50, 0.10))
            top.addLine(to: pt(0.89, 0.315))
            top.addLine(to: pt(0.50, 0.53))
            top.addLine(to: pt(0.11, 0.315))
            top.closeSubpath()
            context.addPath(top)
            context.fillPath()

            // Lower left solid faceted wall
            let left = CGMutablePath()
            left.move(to: pt(0.11, 0.465))
            left.addLine(to: pt(0.50, 0.68))
            left.addLine(to: pt(0.50, 0.90))
            left.addLine(to: pt(0.11, 0.685))
            left.closeSubpath()
            context.addPath(left)
            context.fillPath()

            // Lower right hollow faceted frame (even-odd fill)
            let right = CGMutablePath()
            right.move(to: pt(0.50, 0.68))
            right.addLine(to: pt(0.89, 0.465))
            right.addLine(to: pt(0.89, 0.685))
            right.addLine(to: pt(0.50, 0.90))
            right.closeSubpath()

            right.move(to: pt(0.50 + t * 0.85, 0.68 + dy * 0.42))
            right.addLine(to: pt(0.89 - t * 0.95, 0.465 + dy * 1.14))
            right.addLine(to: pt(0.89 - t * 0.95, 0.685 - dy * 0.48))
            right.addLine(to: pt(0.50 + t * 0.85, 0.90 - dy * 1.08))
            right.closeSubpath()
            context.addPath(right)
            context.fillPath(using: .evenOdd)

            return true
        }
        image.isTemplate = color == nil
        image.accessibilityDescription = color == nil ? AppEnvironment.displayName : "\(AppEnvironment.displayName), update available"
        return image
    }
}
