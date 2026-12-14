import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  /// Islandia is a background app: hiding or closing any of its windows (the lock-screen
  /// card goes away on every unlock) must never quit it.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  /// Quitting must not leave the helpers Islandia started (the media adapter, `log stream`
  /// readers) running on their own, so stop everything that is a direct child of this process.
  override func applicationWillTerminate(_ notification: Notification) {
    NSLog("Islandia: quitting, stopping helper processes")
    let pkill = Process()
    pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
    pkill.arguments = ["-TERM", "-P", String(ProcessInfo.processInfo.processIdentifier)]
    try? pkill.run()
    pkill.waitUntilExit()
    super.applicationWillTerminate(notification)
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
