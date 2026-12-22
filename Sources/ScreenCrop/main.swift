import AppKit
import Carbon.HIToolbox

private var hotKeyAction: ((UInt32) -> Void)?

private func registerHotKeys(_ action: @escaping (UInt32) -> Void) {
    hotKeyAction = action
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
        var key = EventHotKeyID()
        guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                nil, MemoryLayout.size(ofValue: key), nil, &key) == noErr,
              key.signature == 0x5343_5250 else { return OSStatus(eventNotHandledErr) }
        hotKeyAction?(key.id)
        return noErr
    }, 1, &spec, nil, nil)
    for (index, key) in [kVK_ANSI_C, kVK_ANSI_M].enumerated() {
        var ref: EventHotKeyRef?
        RegisterEventHotKey(UInt32(key), UInt32(cmdKey | optionKey | controlKey),
                            EventHotKeyID(signature: 0x5343_5250, id: UInt32(index + 1)),
                            GetApplicationEventTarget(), 0, &ref)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let crop = Crop()
    private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var divider: NSStatusItem?
    private var expanded = false
    private var revealingApp = false
    private var pendingMenu: Task<Void, Never>?
    private var wanted = true
    private var lastError: String?
    private var picker: AreaPicker?
    private var openMenu: NSMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            "NSStatusItem Preferred Position ScreenCrop": 0,
            "NSStatusItem Preferred Position ScreenCrop Divider": 1
        ])
        item.autosaveName = "ScreenCrop"
        item.button?.title = "◧"
        item.button?.alignment = .left
        item.button?.target = self
        item.button?.action = #selector(showMenu)
        item.button?.setAccessibilityLabel("ScreenCrop")
        registerHotKeys { [weak self] id in
            DispatchQueue.main.async {
                guard self?.picker == nil else { return }
                if id == 1 { self?.toggle() } else { self?.showMenu() }
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        if let window = item.button?.window {
            NotificationCenter.default.addObserver(self, selector: #selector(updateWidth),
                name: NSWindow.didMoveNotification, object: window)
        }

        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--for"), index + 1 < args.count, let seconds = Double(args[index + 1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { NSApp.terminate(nil) }
        }
        apply()
    }

    func applicationWillTerminate(_ notification: Notification) {
        crop.finish()
    }

    @objc private func toggle() {
        wanted.toggle()
        apply()
    }

    @objc private func gatherWindows() { crop.gatherWindows() }
    @objc private func quit() { NSApp.terminate(nil) }

    private var externalConnected: Bool { onlineDisplays().contains { CGDisplayIsBuiltin($0) == 0 } }
    private var builtin: NSScreen? {
        NSScreen.screens.first { $0.displayID == builtinDisplayID() }
    }

    @objc private func displaysChanged() {
        if let picker, externalConnected || builtin?.frame != picker.frame {
            picker.orderOut(nil)
            self.picker = nil
        }
        apply()
    }

    @objc private func adjustArea() {
        guard picker == nil, !externalConnected, let screen = builtin else { return }
        let size = screen.frame.size
        let initial = HealthyArea.configured() ? HealthyArea.rect(in: size) : nil
        let panel = AreaPicker(screen: screen, initial: initial) { [weak self] selection in
            guard let self else { return }
            self.picker?.orderOut(nil)
            self.picker = nil
            if let selection {
                HealthyArea.save(selection, in: size)
                self.crop.disable()
            } else if !HealthyArea.configured() {
                self.wanted = false
            }
            self.apply()
        }
        picker = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func apply() {
        lastError = nil
        if wanted && !externalConnected {
            if HealthyArea.configured() {
                do { try crop.enable() } catch { lastError = error.localizedDescription }
            } else {
                adjustArea()
            }
        } else {
            crop.disable()
        }
        if crop.isOn {
            if divider == nil {
                divider = NSStatusBar.system.statusItem(withLength: 12)
                divider?.autosaveName = "ScreenCrop Divider"
                divider?.button?.title = "│"
                divider?.button?.toolTip = "Command-drag app icons left of this divider to tuck them away."
            }
            updateDivider()
        } else if let divider {
            NSStatusBar.system.removeStatusItem(divider)
            self.divider = nil
            expanded = false
            revealingApp = false
        }
        updateWidth()
        pendingMenu?.cancel()
        pendingMenu = nil
        openMenu?.cancelTracking()
    }

    private func updateDivider() {
        guard let divider, let screen = builtin else { return }
        divider.length = expanded || revealingApp ? 12 : min(10000, screen.frame.width * 2)
        divider.button?.title = expanded || revealingApp ? "│" : ""
    }

    @objc private func updateWidth() {
        let base = NSStatusBar.system.thickness
        var width = base
        if crop.isOn, let screen = builtin, let frame = item.button?.window?.frame,
           screen.frame.intersects(frame) {
            let edge = screen.frame.minX + HealthyArea.rect(in: screen.frame.size).maxX
            width += max(0, frame.maxX - edge)
        }
        if abs(item.length - width) > 0.5 { item.length = width }
    }

    @objc private func toggleIcons() {
        expanded.toggle()
        updateDivider()
    }

    @objc private func settings(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    @objc private func useExtra(_ sender: NSMenuItem) {
        guard let extra = sender.representedObject as? MenuExtra else { return }
        // Reveal the native anchor before asking its owner to show the menu or custom popover.
        revealingApp = true
        updateDivider()
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.2) {
            let result = AXUIElementPerformAction(extra.element, kAXPressAction as CFString)
            if result != .success && result != .cannotComplete {
                DispatchQueue.main.async { [weak self] in
                    self?.lastError = "Click the revealed icon for \(extra.title) in the menu bar."
                }
            }
        }
    }

    @objc private func showMenu() {
        if let openMenu { openMenu.cancelTracking(); return }
        if let pendingMenu { pendingMenu.cancel(); self.pendingMenu = nil; return }
        if revealingApp {
            revealingApp = false
            updateDivider()
        }
        presentMenu()
    }

    @objc private func showAppItems() {
        // Let AppKit finish tracking the first menu before presenting the picker at the same anchor.
        let apps = NSWorkspace.shared.runningApplications.compactMap { app -> (pid_t, String)? in
            guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  app.bundleIdentifier != "com.apple.controlcenter",
                  app.bundleIdentifier != "com.apple.systemuiserver",
                  app.activationPolicy != .prohibited, let name = app.localizedName else { return nil }
            return (app.processIdentifier, name)
        }
        pendingMenu = Task { [weak self] in
            let extras = await MenuExtra.discover(in: apps)
            guard !Task.isCancelled, let self else { return }
            self.pendingMenu = nil
            self.presentMenu(extras: extras)
        }
    }

    @objc private func backToMenu() {
        DispatchQueue.main.async { [weak self] in self?.showMenu() }
    }

    private func presentMenu(extras: [MenuExtra]? = nil) {
        let screen = (crop.isOn ? builtin : item.button?.window?.screen) ?? NSScreen.main
        guard let screen else { return }
        let area = HealthyArea.configured() && screen.displayID == builtinDisplayID() && !externalConnected
            ? HealthyArea.rect(in: screen.frame.size) : CGRect(origin: .zero, size: screen.frame.size)
        let left = screen.frame.minX + area.minX
        let edge = screen.frame.minX + area.maxX
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector? = nil) -> NSMenuItem {
            let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            row.target = self
            row.isEnabled = action != nil
            return row
        }

        if let extras {
            _ = add("Back to ScreenCrop", #selector(backToMenu))
            menu.addItem(.separator())
            if extras.isEmpty { _ = add("No accessible app menu bar items") }
            for extra in extras {
                let row = add(String(extra.title.prefix(32)), #selector(useExtra(_:)))
                row.representedObject = extra
                row.image = NSRunningApplication(processIdentifier: extra.pid)?.icon?.copy() as? NSImage
                row.image?.size = NSSize(width: 16, height: 16)
            }
        } else {
            let now = Date.now.formatted(date: .abbreviated, time: .shortened)
            let header = NSMenuItem.sectionHeader(title: [now, MenuExtra.battery].compactMap { $0 }.joined(separator: "  ·  "))
            menu.addItem(header)
            _ = add(wanted ? "End ScreenCrop" : "Start ScreenCrop", #selector(toggle))
            add("Adjust Healthy Area…", #selector(adjustArea)).isEnabled = !externalConnected && builtin != nil
            if crop.isOn {
                add("Gather Windows", #selector(gatherWindows)).toolTip =
                    "Check now and move windows into the healthy area, shrinking them only if needed."
                menu.addItem(.separator())
                _ = add("Open an App’s Menu Bar Item…", #selector(showAppItems))
                _ = add(expanded ? "Tuck Away App Icons" : "Show Original Icons in Menu Bar", #selector(toggleIcons))
            }
            menu.addItem(.separator())
            for (label, pane) in [("Wi-Fi Settings…", "wifi-settings-extension"),
                                  ("Bluetooth Settings…", "BluetoothSettings"), ("Sound Settings…", "Sound-Settings.extension")] {
                add(label, #selector(settings(_:))).representedObject =
                    URL(string: "x-apple.systempreferences:com.apple.\(pane)")
            }
            menu.addItem(.separator())
            if let lastError { _ = add(lastError) }
            if wanted && externalConnected { _ = add("Paused while an external display is connected") }
            _ = add("Quit", #selector(quit))
        }

        // Anchor the entire menu inside the usable width, including when invoked by keyboard.
        menu.minimumWidth = min(340, area.width)
        let right = min(edge, max(left + menu.size.width,
                                  (item.button?.window?.frame.minX ?? edge) + NSStatusBar.system.thickness))
        let origin = NSPoint(x: max(left, right - menu.size.width - 6),
                             y: screen.frame.maxY - max(area.minY, NSStatusBar.system.thickness))
        openMenu = menu
        menu.popUp(positioning: nil, at: origin, in: nil)
        openMenu = nil
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
