import AppKit
import ApplicationServices
import IOKit.ps

/// Look up the original status items on demand. Some apps expose several extras.
struct MenuExtra {
    let title: String
    let element: AXUIElement
    let pid: pid_t

    static func discover(in apps: [(pid_t, String)]) async -> [MenuExtra] {
        await withTaskGroup(of: [MenuExtra].self) { group in
            for (pid, name) in apps {
                group.addTask { Self.items(for: pid, name: name) }
            }
            var items: [MenuExtra] = []
            for await result in group { items += result }
            return items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
    }

    private static func items(for pid: pid_t, name: String) -> [MenuExtra] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let bar = attribute(app, kAXExtrasMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let children = attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement]
        else { return [] }
        return children.map { child in
            let label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].lazy
                .compactMap { attribute(child, $0) as? String }.first { !$0.isEmpty }
            return MenuExtra(title: label ?? name, element: child, pid: pid)
        }
    }

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    static var battery: String? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let charge = details[kIOPSCurrentCapacityKey] as? Int,
                  let capacity = details[kIOPSMaxCapacityKey] as? Int, capacity > 0 else { continue }
            return "Battery \(100 * charge / capacity)%"
        }
        return nil
    }
}
