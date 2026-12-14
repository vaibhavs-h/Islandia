import Cocoa

/// The small Islandia icon in the macOS menu bar. For now it has one job: quit the app, which
/// otherwise has no Dock icon and no window to quit from.
final class StatusItemController: NSObject {
  static let shared = StatusItemController()

  private var statusItem: NSStatusItem?

  func install() {
    guard statusItem == nil else { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let button = item.button {
      button.image = Self.makeIcon()
      button.toolTip = "Islandia"
      button.setAccessibilityLabel("Islandia")
    }
    let menu = NSMenu()
    menu.autoenablesItems = false
    let quit = NSMenuItem(title: "Quit Islandia", action: #selector(quit), keyEquivalent: "q")
    quit.target = self
    menu.addItem(quit)
    item.menu = menu
    statusItem = item
    NSLog("StatusItem: installed, visible=\(item.isVisible)")
    #if DEBUG
      // ISLANDIA_STATUS_DEBUG_QUIT=<seconds> chooses "Quit Islandia" by itself, to test quitting.
      if let raw = ProcessInfo.processInfo.environment["ISLANDIA_STATUS_DEBUG_QUIT"], let seconds = Double(raw) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.quit() }
      }
    #endif
  }

  @objc private func quit() {
    NSApp.terminate(nil)
  }

  /// The menu-bar icon: the "StatusBarIcon" image set in Assets.xcassets (the logo's island with its
  /// circle and bars cut out, one colour). Template images are tinted by macOS for light and dark
  /// menu bars and for the pressed state. If the set is ever missing, a simple capsule is drawn.
  private static func makeIcon() -> NSImage {
    if let designed = NSImage(named: "StatusBarIcon") {
      designed.isTemplate = true
      NSLog("StatusItem: using the designed icon (\(Int(designed.size.width))x\(Int(designed.size.height)) pt)")
      return designed
    }
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: false) { _ in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: NSRect(x: 1.25, y: 5.75, width: 9.75, height: 6.5), xRadius: 3.25, yRadius: 3.25).fill()
      NSBezierPath(ovalIn: NSRect(x: 12.5, y: 6.25, width: 5.5, height: 5.5)).fill()
      return true
    }
    image.isTemplate = true
    return image
  }
}
