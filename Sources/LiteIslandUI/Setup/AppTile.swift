import AppKit
import SwiftUI

/// An app to drag into a file dialog. Its place stays empty while it is being dragged.
///
/// SwiftUI's own dragging does not tell when it ends or whether the app was accepted.
struct AppTile: View {
    let app: URL
    let onDrop: () -> Void
    @State private var isDragging = false

    var body: some View {
        let icon = NSWorkspace.shared.icon(forFile: app.path(percentEncoded: false))
        HStack(spacing: 8) {
            Image(nsImage: icon).resizable().frame(width: 26, height: 26)
            Text(app.deletingPathExtension().lastPathComponent).font(.system(size: 13, weight: .medium))
            Spacer()
        }
        .opacity(isDragging ? 0 : 1)
        .padding(8)
        .background(.background.opacity(0.7), in: .rect(cornerRadius: 8, style: .continuous))
        .overlay {
            DragSource(app: app, icon: icon, isDragging: $isDragging, onDrop: onDrop)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DragSource: NSViewRepresentable {
    let app: URL
    let icon: NSImage
    @Binding var isDragging: Bool
    let onDrop: () -> Void

    func makeNSView(context: Context) -> DragSourceView { DragSourceView() }

    func updateNSView(_ view: DragSourceView, context: Context) { view.source = self }
}

private final class DragSourceView: NSView, NSDraggingSource {
    var source: DragSource?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {}
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDragged(with event: NSEvent) {
        guard let source, !source.isDragging else { return }
        let item = NSDraggingItem(pasteboardWriter: source.app as NSURL)
        let pointer = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(CGRect(x: pointer.x - 24, y: pointer.y - 24, width: 48, height: 48), contents: source.icon)
        beginDraggingSession(with: [item], event: event, source: self)
        source.isDragging = true
    }

    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        // Never moves the app, not even within the same volume.
        [.copy, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
        source?.isDragging = false
        if operation != [] { source?.onDrop() }
    }
}
