import AppKit

/// Local coordinates start at the top left. A drawn rectangle scales with the panel's resolution.
enum HealthyArea {
    static func configured(in defaults: UserDefaults = .standard) -> Bool {
        saved(in: defaults) != nil || defaults.integer(forKey: "width") > 0 || defaults.integer(forKey: "height") > 0
    }

    private static func saved(in defaults: UserDefaults) -> CGRect? {
        guard let values = defaults.array(forKey: "healthyArea") as? [Double], values.count == 4,
              values.allSatisfy({ $0.isFinite }) else { return nil }
        let rect = CGRect(x: values[0], y: values[1], width: values[2] - values[0], height: values[3] - values[1])
        guard values.allSatisfy({ (0...1).contains($0) }), values[2] > values[0], values[3] > values[1] else { return nil }
        return rect
    }

    static func rect(in size: CGSize, defaults: UserDefaults = .standard) -> CGRect {
        let bounds = CGRect(origin: .zero, size: size)
        if let rect = saved(in: defaults) {
            let x = (rect.minX * size.width).rounded()
            let y = (rect.minY * size.height).rounded()
            return CGRect(x: x, y: y, width: (rect.maxX * size.width).rounded() - x,
                          height: (rect.maxY * size.height).rounded() - y).intersection(bounds)
        }
        let width = defaults.integer(forKey: "width")
        let height = defaults.integer(forKey: "height")
        return bounds.intersection(CGRect(x: 0, y: 0, width: width > 0 ? width : 1300, height: height > 0 ? height : 982))
    }

    static func save(_ rect: CGRect, in size: CGSize, defaults: UserDefaults = .standard) {
        defaults.set([rect.minX / size.width, rect.minY / size.height,
                      rect.maxX / size.width, rect.maxY / size.height], forKey: "healthyArea")
    }
}

@MainActor
final class AreaPicker: NSWindow {
    override var canBecomeKey: Bool { true }

    init(screen: NSScreen, initial: CGRect?, completion: @escaping (CGRect?) -> Void) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.selection = initial
        view.completion = completion
        contentView = view
        setFrame(screen.frame, display: false)
        makeFirstResponder(view)
    }
}

private final class SelectionView: NSView {
    var selection: CGRect?
    var completion: ((CGRect?) -> Void)?
    private var start: CGPoint?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.48).setFill()
        bounds.fill()
        if let selection {
            NSColor.black.withAlphaComponent(0.02).setFill()
            selection.fill(using: .copy)
            NSColor.white.setStroke()
            let path = NSBezierPath(rect: selection.insetBy(dx: 1, dy: 1))
            path.lineWidth = 2
            path.stroke()
        }
        let message = (selection == nil ? "Drag around the healthy area  ·  Esc to cancel"
                       : "Drag to redraw  ·  Return to save  ·  Esc to cancel") as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .medium),
                                                        .foregroundColor: NSColor.white]
        let textSize = message.size(withAttributes: attributes)
        let area = selection ?? bounds
        let point = CGPoint(x: max(12, min(area.midX - textSize.width / 2, bounds.width - textSize.width - 12)),
                            y: max(12, min(area.midY - textSize.height / 2, bounds.height - textSize.height - 12)))
        NSColor.black.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: CGRect(origin: point, size: textSize).insetBy(dx: -10, dy: -6),
                     xRadius: 6, yRadius: 6).fill()
        message.draw(at: point, withAttributes: attributes)
    }

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        func snap(_ v: CGFloat, to limit: CGFloat) -> CGFloat {
            if v <= 3 { return 0 }
            if v >= limit - 3 { return limit }
            return v.rounded()
        }
        return CGPoint(x: snap(p.x, to: bounds.width), y: snap(p.y, to: bounds.height))
    }

    override func mouseDown(with event: NSEvent) { start = point(event) }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = point(event)
        selection = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                           width: abs(end.x - start.x), height: abs(end.y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let start, point(event) != start { mouseDragged(with: event) }
        start = nil
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: completion?(nil)
        case 36, 76:
            guard let selection, selection.width > 3, selection.height > 3 else { NSSound.beep(); return }
            completion?(selection)
        default: super.keyDown(with: event)
        }
    }
}
