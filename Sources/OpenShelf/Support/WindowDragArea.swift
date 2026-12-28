import AppKit
import SwiftUI

/// Lets the user move a borderless window by dragging this area. Used behind
/// title bars, since SwiftUI content inside a container view doesn't count as
/// draggable window background.
///
/// The window follows the pointer exactly rather than being handed to the
/// window server's drag (`performDrag`), whose edge tiling re-centred a shelf
/// vertically when it was dropped against the side of the screen.
struct WindowDragArea: NSViewRepresentable {
    var onDragBegin: (() -> Void)? = nil

    func makeNSView(context: Context) -> DragView {
        let view = DragView()
        view.onDragBegin = onDragBegin
        return view
    }

    func updateNSView(_ nsView: DragView, context: Context) {
        nsView.onDragBegin = onDragBegin
    }

    final class DragView: NSView {
        var onDragBegin: (() -> Void)?
        /// The pointer and the window's origin when the drag started, in screen coordinates.
        private var start: (pointer: NSPoint, origin: NSPoint)?
        private var didNotifyDragBegin = false

        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            start = (NSEvent.mouseLocation, window.frame.origin)
            didNotifyDragBegin = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window, let start else { return }
            if !didNotifyDragBegin {
                didNotifyDragBegin = true
                onDragBegin?()
            }
            let pointer = NSEvent.mouseLocation
            window.setFrameOrigin(NSPoint(
                x: start.origin.x + pointer.x - start.pointer.x,
                y: start.origin.y + pointer.y - start.pointer.y
            ))
        }

        override func mouseUp(with event: NSEvent) {
            start = nil
            didNotifyDragBegin = false
        }
    }
}
