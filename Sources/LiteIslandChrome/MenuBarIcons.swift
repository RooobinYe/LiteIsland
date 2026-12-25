import AppKit

/// Locates menu bar icons so the island can stay clear of them.
///
/// Since macOS 27 the icons are no longer separate windows, which leaves Accessibility as the
/// only source for their positions. Without that permission the island simply does not avoid
/// them; nothing here ever prompts for it.
enum MenuBarIcons {
    /// Frames of all icons, in global coordinates with a top-left origin.
    ///
    /// Asks each app in turn, so it runs off the main actor.
    @concurrent
    static func frames(ownedBy processes: [pid_t]) async -> [CGRect] {
        guard AXIsProcessTrusted() else { return [] }
        return processes.flatMap { process -> [CGRect] in
            guard !Task.isCancelled else { return [] }
            let element = AXUIElementCreateApplication(process)
            // An unresponsive app must not hold up the others.
            AXUIElementSetMessagingTimeout(element, 0.1)
            guard let menuBar: AXUIElement = element.value("AXExtrasMenuBar", typeID: AXUIElementGetTypeID()),
                  let icons = menuBar.children
            else { return [] }
            return icons.compactMap(\.frame)
        }
    }

    /// Horizontal extents, in AppKit coordinates, of the icons in one display's menu bar.
    static func ranges(
        of frames: [CGRect],
        on display: DisplayGeometry,
        primaryDisplayHeight: CGFloat
    ) -> [ClosedRange<CGFloat>] {
        let top = primaryDisplayHeight - display.frame.maxY
        let bar = CGRect(x: display.frame.minX, y: top, width: display.frame.width, height: display.barHeight)
        return frames
            .filter { $0.width > 0 && bar.contains(CGPoint(x: $0.midX, y: $0.midY)) }
            .map { $0.minX...$0.maxX }
    }
}

private extension AXUIElement {
    func value<Value>(_ attribute: String, typeID: CFTypeID) -> Value? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == typeID
        else { return nil }
        return value as? Value
    }

    var children: [AXUIElement]? {
        value(kAXChildrenAttribute, typeID: CFArrayGetTypeID())
    }

    var frame: CGRect? {
        guard let position: AXValue = value(kAXPositionAttribute, typeID: AXValueGetTypeID()),
              let size: AXValue = value(kAXSizeAttribute, typeID: AXValueGetTypeID())
        else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(position, .cgPoint, &frame.origin),
              AXValueGetValue(size, .cgSize, &frame.size)
        else { return nil }
        return frame
    }
}
