import AppKit
import ApplicationServices

/// Fits other apps' windows inside the working area through the Accessibility API.
final class WindowGather: @unchecked Sendable {
    // Accessed exclusively on the crop's serial operation queue.
    private struct MaximizedWindow {
        let window: AXUIElement
        let fitted: CGRect
    }
    private let emacs = EmacsFrames()
    private var maximized: [MaximizedWindow] = []

    /// Asks for Accessibility permission the first time; returns false until it is granted.
    static func isTrusted(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func fitWindows(pids: [pid_t], emacsClients: [pid_t: URL], screen: CGRect, working: CGRect, target: CGRect,
                    available: CGRect, cancelled: () -> Bool) {
        for pid in pids {
            guard !cancelled() else { return }
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.25)
            var value: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value)
            let windows = value as? [AXUIElement] ?? []
            if let client = emacsClients[pid] {
                let axFrames = windows.compactMap { frame(of: $0) }
                if axFrames.isEmpty || axFrames.contains(where: { Self.fittedFrame($0, screen: screen, working: working, target: target) != nil }) {
                    guard !cancelled() else { return }
                    let frames = EmacsFrames.visibleFrames(pid: pid)
                    emacs.fit(pid: pid, client: client, frames: frames, screen: screen, working: working, target: target)
                }
            }
            for window in windows {
                guard !cancelled() else { return }
                guard let frame = frame(of: window) else { continue }
                guard let desired = Self.fittedFrame(frame, screen: screen, working: working, target: target),
                      !flag(window, kAXMinimizedAttribute), !flag(window, "AXFullScreen")
                else { continue }

                let wasMaximized = Self.matches(frame, available)
                guard !cancelled() else { return }
                if !wasMaximized { maximized.removeAll { CFEqual($0.window, window) } }
                if desired.size != frame.size { set(window, size: desired.size) }
                if desired.origin != frame.origin { set(window, position: desired.origin) }
                if wasMaximized, let fitted = self.frame(of: window), !Self.matches(fitted, frame) {
                    maximized.removeAll { CFEqual($0.window, window) }
                    maximized.append(MaximizedWindow(window: window, fitted: fitted))
                }
            }
        }
    }

    func restore(on displays: [CGRect]) {
        emacs.restore()
        defer { maximized.removeAll() }
        for record in maximized {
            let window = record.window
            guard let current = frame(of: window), !flag(window, "AXFullScreen"),
                  let destination = Self.restoreFrame(current: current, fitted: record.fitted, displays: displays)
            else { continue }
            set(window, position: destination.origin)
            set(window, size: destination.size)
        }
    }

    static func restoreFrame(current: CGRect, fitted: CGRect, displays: [CGRect]) -> CGRect? {
        // macOS can translate a window when displays are rearranged. A manual resize supersedes the crop.
        guard abs(current.width - fitted.width) <= 2, abs(current.height - fitted.height) <= 2 else { return nil }
        return displays.max { overlap(current, $0) < overlap(current, $1) }
    }

    private static func overlap(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        return intersection.isEmpty ? 0 : intersection.width * intersection.height
    }

    private static func matches(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 2 && abs(lhs.minY - rhs.minY) <= 2 &&
            abs(lhs.maxX - rhs.maxX) <= 2 && abs(lhs.maxY - rhs.maxY) <= 2
    }

    static func fittedFrame(_ frame: CGRect, screen: CGRect, working: CGRect, target: CGRect) -> CGRect? {
        let onScreen = frame.intersection(screen)
        guard !onScreen.isEmpty, !working.contains(onScreen) else { return nil }
        let width = min(frame.width, target.width)
        let height = min(frame.height, target.height)
        return CGRect(x: min(max(frame.minX, target.minX), target.maxX - width),
                      y: min(max(frame.minY, target.minY), target.maxY - height),
                      width: width, height: height)
    }

    private func flag(_ window: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, attribute as CFString, &value) == .success else { return false }
        return (value as? Bool) ?? false
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size
        else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &extent)
        else { return nil }
        return CGRect(origin: point, size: extent)
    }

    private func set(_ window: AXUIElement, size: CGSize) {
        var value = size
        guard let axValue = AXValueCreate(.cgSize, &value) else { return }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, axValue)
    }

    private func set(_ window: AXUIElement, position: CGPoint) {
        var value = position
        guard let axValue = AXValueCreate(.cgPoint, &value) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, axValue)
    }
}
