import AppKit

enum CropError: LocalizedError {
    case noBuiltinDisplay
    case noAccessibilityPermission

    var errorDescription: String? {
        switch self {
        case .noBuiltinDisplay: "The built-in display is not online."
        case .noAccessibilityPermission:
            "ScreenCrop needs Accessibility permission to move windows. Grant it in System Settings > Privacy & Security, then toggle again."
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}

func onlineDisplays() -> [CGDirectDisplayID] {
    var count: UInt32 = 0
    CGGetOnlineDisplayList(0, nil, &count)
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetOnlineDisplayList(count, &ids, &count)
    return Array(ids.prefix(Int(count)))
}

func builtinDisplayID() -> CGDirectDisplayID? {
    onlineDisplays().first { CGDisplayIsBuiltin($0) != 0 }
}

/// Usable area of the built-in panel, in points, anchored at the top-left corner.
struct CropSize {
    let width: Int
    let height: Int

    static func fromDefaults() -> CropSize {
        let defaults = UserDefaults.standard
        let width = defaults.integer(forKey: "width")
        let height = defaults.integer(forKey: "height")
        return CropSize(width: width > 0 ? width : 1300, height: height > 0 ? height : 982)
    }
}

@MainActor
final class Crop {
    private var timer: Timer?
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        return queue
    }()
    private let windows = WindowGather()
    private var scan: BlockOperation?
    private var restoration: Operation?

    var isOn: Bool { timer != nil }

    func enable() throws {
        guard !isOn else { return }
        guard builtinDisplayID() != nil else { throw CropError.noBuiltinDisplay }
        guard WindowGather.isTrusted(prompt: true) else { throw CropError.noAccessibilityPermission }

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.gatherWindows() }
        }
        timer.tolerance = 0.4
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        gatherWindows()
    }

    func disable() {
        guard isOn else { return }
        timer?.invalidate()
        timer = nil
        scan?.cancel()
        let displays = NSScreen.screens.compactMap { screen -> CGRect? in
            guard let id = screen.displayID else { return nil }
            return Self.available(on: screen, bounds: CGDisplayBounds(id))
        }
        let restore = BlockOperation { [windows] in windows.restore(on: displays) }
        if let scan { restore.addDependency(scan) }
        if let restoration { restore.addDependency(restoration) }
        scan = nil
        restoration = restore
        queue.addOperation(restore)
    }

    func finish() {
        disable()
        queue.waitUntilAllOperationsAreFinished()
    }

    func gatherWindows() {
        guard isOn, scan?.isFinished != false, NSEvent.pressedMouseButtons == 0,
              let id = builtinDisplayID(),
              let screen = NSScreen.screens.first(where: { $0.displayID == id })
        else { return }
        let bounds = CGDisplayBounds(id)
        let size = CropSize.fromDefaults()
        let working = bounds.intersection(CGRect(origin: bounds.origin,
            size: CGSize(width: size.width, height: size.height)))
        let available = Self.available(on: screen, bounds: bounds)
        let target = working.intersection(available)
        guard !target.isEmpty, working != bounds else { return }

        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden }
        var emacsClients: [pid_t: URL] = [:]
        for app in apps where app.bundleIdentifier == "org.gnu.Emacs" {
            if let client = app.bundleURL?.appendingPathComponent("Contents/MacOS/bin/emacsclient"),
               FileManager.default.isExecutableFile(atPath: client.path) {
                emacsClients[app.processIdentifier] = client
            }
        }
        let pids = apps.map(\.processIdentifier)
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak operation, windows, emacsClients] in
            windows.fitWindows(pids: pids, emacsClients: emacsClients, screen: bounds, working: working, target: target,
                               available: available, cancelled: { operation?.isCancelled != false })
        }
        if let restoration {
            operation.addDependency(restoration)
            self.restoration = nil
        }
        scan = operation
        queue.addOperation(operation)
    }

    private static func available(on screen: NSScreen, bounds: CGRect) -> CGRect {
        // AppKit measures y up from the bottom. Accessibility measures down from the top.
        let visible = screen.visibleFrame
        return CGRect(x: bounds.minX + visible.minX - screen.frame.minX,
                      y: bounds.minY + screen.frame.maxY - visible.maxY,
                      width: visible.width, height: visible.height)
    }
}
