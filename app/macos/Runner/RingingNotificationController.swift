import ApplicationServices
import Cocoa

/// Presses a button on the Notification Center banner a fired timer or
/// alarm is ringing from. The Stop / Repeat / Snooze buttons live on that
/// banner, not in Clock's window, so ClockUIController can't reach them.
///
/// Banner buttons are exposed to Accessibility as custom actions on the
/// banner element, named like "Name:Snooze\nTarget:0x0\nSelector:(null)",
/// so this matches on the "Name:" part (case-insensitive, localized names
/// may differ — a miss just returns false).
enum RingingNotificationController {
  private static let notificationCenterBundleIdentifier = "com.apple.notificationcenterui"

  /// Keywords that count as each logical action. "stop" also accepts the
  /// generic dismissal names notification banners use.
  private static func keywords(for action: String) -> [String] {
    switch action {
    case "stop": return ["stop", "close", "dismiss", "clear"]
    case "repeat": return ["repeat"]
    case "snooze": return ["snooze"]
    default: return []
    }
  }

  static func perform(action: String, completion: @escaping (Bool) -> Void) {
    guard AXIsProcessTrusted() else { completion(false); return }
    DispatchQueue.global(qos: .userInitiated).async {
      let pressed = press(action: action)
      DispatchQueue.main.async { completion(pressed) }
    }
  }

  private static func press(action: String) -> Bool {
    let wanted = keywords(for: action)
    guard !wanted.isEmpty,
      let app = NSRunningApplication.runningApplications(withBundleIdentifier: notificationCenterBundleIdentifier).first
    else { return false }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    return search(root, wanted: wanted, depth: 0)
  }

  private static func search(_ element: AXUIElement, wanted: [String], depth: Int) -> Bool {
    guard depth <= 12 else { return false }

    var namesRef: CFArray?
    if AXUIElementCopyActionNames(element, &namesRef) == .success, let names = namesRef as? [String] {
      for name in names {
        let display = displayName(of: name).lowercased()
        if wanted.contains(where: { display == $0 || display.hasPrefix($0) }) {
          return AXUIElementPerformAction(element, name as CFString) == .success
        }
      }
    }

    var childrenRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
      let children = childrenRef as? [AXUIElement]
    else { return false }
    for child in children where search(child, wanted: wanted, depth: depth + 1) { return true }
    return false
  }

  /// "Name:Snooze\nTarget:0x0\nSelector:(null)" -> "Snooze"; plain action
  /// names pass through.
  private static func displayName(of actionName: String) -> String {
    guard actionName.hasPrefix("Name:") else { return actionName }
    let rest = actionName.dropFirst("Name:".count)
    return String(rest.prefix { $0 != "\n" })
  }
}
