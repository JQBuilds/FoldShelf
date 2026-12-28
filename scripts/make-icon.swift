// Renders the FoldShelf app icon and writes Support/AppIcon.png & Support/AppIcon.icns.
// Usage: swift scripts/make-icon.swift  (run from the repository root)
import AppKit
import SwiftUI

/// FoldShelf geometric emblem: a crisp isometric solid sheet floating above
/// a faceted shelf cradle with a solid left wall and a hollow right frame.
struct FoldShelfIconView: View {
    var body: some View {
        ZStack {
            // Body inset to Apple's icon grid: 824 pt on a 1024 pt canvas.
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.135, green: 0.145, blue: 0.17),
                            Color(red: 0.045, green: 0.05, blue: 0.068),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 185, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.065), .clear], startPoint: .top, endPoint: .center))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 185, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom),
                            lineWidth: 4
                        )
                }
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 22, y: 12)

            Canvas { context, size in
                let s = min(size.width, size.height)
                let ox = (size.width - s) / 2
                let oy = (size.height - s) / 2
                func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: ox + x * s, y: oy + y * s)
                }

                let t: CGFloat = 0.062
                let dy = t * 1.16

                // Top solid isometric diamond sheet
                var topSheet = Path()
                topSheet.move(to: pt(0.50, 0.12))
                topSheet.addLine(to: pt(0.87, 0.325))
                topSheet.addLine(to: pt(0.50, 0.53))
                topSheet.addLine(to: pt(0.13, 0.325))
                topSheet.closeSubpath()
                context.fill(topSheet, with: .color(.white))

                // Lower left solid faceted wall
                var leftWall = Path()
                leftWall.move(to: pt(0.13, 0.47))
                leftWall.addLine(to: pt(0.50, 0.675))
                leftWall.addLine(to: pt(0.50, 0.88))
                leftWall.addLine(to: pt(0.13, 0.675))
                leftWall.closeSubpath()
                context.fill(leftWall, with: .color(.white))

                // Lower right crisp hollow faceted frame (even-odd cutout)
                var rightWall = Path()
                rightWall.move(to: pt(0.50, 0.675))
                rightWall.addLine(to: pt(0.87, 0.47))
                rightWall.addLine(to: pt(0.87, 0.675))
                rightWall.addLine(to: pt(0.50, 0.88))
                rightWall.closeSubpath()

                rightWall.move(to: pt(0.50 + t * 0.85, 0.675 + dy * 0.42))
                rightWall.addLine(to: pt(0.87 - t * 0.95, 0.47 + dy * 1.12))
                rightWall.addLine(to: pt(0.87 - t * 0.95, 0.675 - dy * 0.46))
                rightWall.addLine(to: pt(0.50 + t * 0.85, 0.88 - dy * 1.08))
                rightWall.closeSubpath()
                context.fill(rightWall, with: .color(.white), style: FillStyle(eoFill: true))
            }
            .frame(width: 560, height: 560)
        }
        .frame(width: 1024, height: 1024)
    }
}

@MainActor
func render(size: Int) -> Data {
    let renderer = ImageRenderer(content: FoldShelfIconView().scaleEffect(CGFloat(size) / 1024).frame(width: CGFloat(size), height: CGFloat(size)))
    renderer.scale = 1
    renderer.isOpaque = false
    guard let image = renderer.cgImage else { fatalError("render failed") }
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])!
}

@MainActor
func main() throws {
    let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
    try? FileManager.default.removeItem(at: iconset)
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        try render(size: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
        try render(size: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
    }
    try render(size: 1024).write(to: URL(fileURLWithPath: "Support/AppIcon.png"))

    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Support/AppIcon.icns"]
    try iconutil.run()
    iconutil.waitUntilExit()
    print(iconutil.terminationStatus == 0 ? "Wrote Support/AppIcon.icns & Support/AppIcon.png" : "iconutil failed")
}

try MainActor.assumeIsolated { try main() }
