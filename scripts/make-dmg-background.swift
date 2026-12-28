// Renders the background of the FoldShelf installer disk image to Support/dmg-background.png
// (and @2x, plus Retina tiff). The app icon sits at (150, 190) and Applications at (450, 190).
// Finder draws the icon labels in dark text, so the background stays light.
// Usage: swift scripts/make-dmg-background.swift  (run from the repository root)
import AppKit
import SwiftUI

struct Background: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.99), Color(white: 0.93)], startPoint: .top, endPoint: .bottom)

            VStack(spacing: 6) {
                Text("Install FoldShelf")
                    .font(.system(size: 22, weight: .bold))
                Text("Drag FoldShelf onto the Applications folder")
                    .font(.system(size: 13))
                    .foregroundStyle(.black.opacity(0.55))
            }
            .foregroundStyle(.black.opacity(0.88))
            .position(x: 300, y: 52)

            Image(systemName: "arrow.right")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.black.opacity(0.35))
                .position(x: 300, y: 190)

            VStack(alignment: .leading, spacing: 4) {
                Text("First launch")
                    .font(.system(size: 12, weight: .semibold))
                Text("Open FoldShelf from Applications. It lives in the menu bar and updates itself automatically from GitHub Releases.")
                    .font(.system(size: 11))
                    .foregroundStyle(.black.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.black.opacity(0.85))
            .padding(12)
            .frame(width: 520, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.05)))
            .position(x: 300, y: 322)
        }
        .frame(width: 600, height: 400)
    }
}

@MainActor
func write(scale: CGFloat, to path: String) throws {
    let renderer = ImageRenderer(content: Background())
    renderer.scale = scale
    guard let image = renderer.cgImage else { fatalError("render failed") }
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

try MainActor.assumeIsolated {
    try write(scale: 1, to: "Support/dmg-background.png")
    try write(scale: 2, to: "Support/dmg-background@2x.png")
    let tiffutil = Process()
    tiffutil.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
    tiffutil.arguments = ["-cathidpicheck", "Support/dmg-background.png", "Support/dmg-background@2x.png", "-out", "Support/dmg-background.tiff"]
    try tiffutil.run()
    tiffutil.waitUntilExit()
    print(tiffutil.terminationStatus == 0 ? "Wrote Support/dmg-background.{png,@2x.png,tiff}" : "tiffutil failed")
}
