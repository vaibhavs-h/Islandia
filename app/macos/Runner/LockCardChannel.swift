import Cocoa
import FlutterMacOS

/// Connects the lock-screen card to Dart (lib/providers/lock_card_bridge.dart).
///
/// Dart owns what is playing (it already has the Now Playing arbiter, which brings back the
/// right player after a YouTube tab interrupts Spotify) and sends the card a reading whenever
/// something changes. The card's buttons send a command back, and Dart runs it through the same
/// playback commands the pill uses, so a player brought back from behind the system's current
/// one is the one that gets paused.
final class LockCardChannel: NSObject {
  private var channel: FlutterMethodChannel?

  func register(on controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "islandia/lock-card",
      binaryMessenger: controller.engine.binaryMessenger
    )
    self.channel = channel
    let model = LockScreenCard.shared.model
    model.onCommand = { [weak channel] command in
      channel?.invokeMethod("command", arguments: command.rawValue)
    }
    model.onSeek = { [weak channel] seconds in
      channel?.invokeMethod("command", arguments: ["kind": "seek", "seconds": seconds])
    }
    model.onSpeed = { [weak channel] rate in
      channel?.invokeMethod("command", arguments: ["kind": "speed", "rate": rate])
    }
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "update":
        if let map = call.arguments as? [String: Any], !LockScreenCard.shared.isPreviewingSample {
          DispatchQueue.main.async { Self.apply(map, to: model) }
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// A reading from Dart. `visible: false` means nothing is worth showing (no player, or paused
  /// for too long); the other fields are only read when it is true. Artwork is sent only when the
  /// track changes, so a missing key means "keep what you have".
  static func apply(_ map: [String: Any], to model: LockCardModel) {
    let visible = map["visible"] as? Bool ?? false
    if visible {
      let bundle = map["bundle"] as? String ?? ""
      let title = map["title"] as? String ?? ""
      let artist = map["artist"] as? String ?? ""
      // A different track: the title, artist and artwork hand over. It slides from the side the
      // button press came from (Next or Previous), or rises from below when nobody pressed
      // anything (a song ending, or the first track arriving).
      let key = "\(bundle)|\(title)|\(artist)"
      if key != model.trackKey {
        model.trackDirection = model.consumeDirection()
        model.trackKey = key
        model.trackID += 1
      }
      model.title = title
      model.artist = artist
      model.sourceName = appName(forBundle: bundle)
      model.isSpokenWord = map["spokenWord"] as? Bool ?? false
      model.isPlaying = map["isPlaying"] as? Bool ?? false
      model.elapsed = (map["elapsed"] as? NSNumber)?.doubleValue ?? 0
      model.duration = (map["duration"] as? NSNumber)?.doubleValue
      if let milliseconds = (map["timestampMs"] as? NSNumber)?.doubleValue {
        model.stamp = Date(timeIntervalSince1970: milliseconds / 1000)
      } else {
        model.stamp = Date()
      }
      if map["clearArtwork"] as? Bool == true {
        model.artwork = nil
        model.artworkVersion += 1
      }
      if let data = map["artwork"] as? FlutterStandardTypedData {
        model.artwork = NSImage(data: data.data)
        model.artworkVersion += 1
      }
      let outputName = map["outputName"] as? String ?? ""
      let outputChanged = outputName != model.outputName
      model.outputName = outputName
      model.output = output(named: outputName, builtIn: map["outputBuiltIn"] as? Bool ?? true)
      if outputChanged { model.refreshVolume() }
    }
    model.hasPlayer = visible
  }

  static func output(named name: String, builtIn: Bool) -> LockCardModel.Output {
    if builtIn { return .speakers }
    let lowered = name.lowercased()
    if lowered.contains("airpods max") { return .airpodsMax }
    if lowered.contains("airpods pro") { return .airpodsPro }
    if lowered.contains("airpods") { return .airpods }
    if lowered.contains("headphone") || lowered.contains("headset") || lowered.contains("beats") { return .headphones }
    return .other
  }

  private static func appName(forBundle bundle: String?) -> String {
    guard let bundle else { return "" }
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
      let name = FileManager.default.displayName(atPath: url.path)
      return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
    return bundle.split(separator: ".").last.map(String.init) ?? bundle
  }
}
