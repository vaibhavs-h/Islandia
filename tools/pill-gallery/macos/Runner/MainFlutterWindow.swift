import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Stand-in for Islandia's download control channel — only serves the
    // real Finder icons the pills ask for, so screenshots show them.
    let channel = FlutterMethodChannel(name: "islandia/downloads/control", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      func png(_ icon: NSImage) -> FlutterStandardTypedData? {
        icon.size = NSSize(width: 64, height: 64)
        guard let tiff = icon.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
          let data = bitmap.representation(using: .png, properties: [:]) else { return nil }
        return FlutterStandardTypedData(bytes: data)
      }
      switch call.method {
      case "fileIcon":
        let ext = (call.arguments as? String) ?? ""
        result(png(NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)))
      case "folderIcon":
        result(png(NSWorkspace.shared.icon(for: .folder)))
      case "finderIcon":
        result(png(NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app")))
      default:
        result(nil)
      }
    }

    super.awakeFromNib()
  }
}
