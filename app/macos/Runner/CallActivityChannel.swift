import Cocoa
import FlutterMacOS

/// Calls and meetings from any app or browser tab (§04, Phase 6).
///
/// `islandia/call-activity/updates` (EventChannel) streams one map per change of a
/// call's state; `islandia/call-activity/control` (MethodChannel) takes `perform`
/// {id, action} for the buttons on the pill. The Dart side is
/// lib/providers/call_provider.dart (`CallEvent.fromMap`, `CallControl.perform`).
///
/// Event map: `id` (stable for the whole call), `state` (incoming, outgoing,
/// waiting, connected, inCall, ended, missed, declined), `appId`, `appName` (the
/// service for a web call, e.g. "Google Meet"), `title?`, `video`, `connectedAtMs?`,
/// `icon?` (PNG), `actions` (a subset of open/accept/decline/leave: only what really
/// works for that call's source). See CallActivityAdapter.swift for what feeds it
/// and CallSessionTracker.swift for the state transitions.
///
/// A repeated `state` for the same `id` is an UPDATE to that call (a title that
/// arrived late, the camera turning on), not a new arrival.
final class CallActivityChannel: NSObject, FlutterStreamHandler {
  private let adapter: CallActivityAdapter
  private var eventSink: FlutterEventSink?
  private let cameraIndicator = WindowServerStatusIndicatorAdapter(keyword: "camera")

  override init() {
    adapter = CallActivityAdapter()
    super.init()
    adapter.emit = { [weak self] emission in self?.send(emission) }
    // The WindowServer camera log is only watched while a call is live.
    adapter.cameraProbe = { [weak self] onChange in
      guard let self else { return {} }
      self.cameraIndicator.start { value in
        guard let on = value as? Bool else { return }
        DispatchQueue.main.async { onChange(on) }
      }
      return { [weak self] in self?.cameraIndicator.stop() }
    }
  }

  func register(on controller: FlutterViewController) {
    let messenger = controller.engine.binaryMessenger
    FlutterEventChannel(name: "islandia/call-activity/updates", binaryMessenger: messenger).setStreamHandler(self)
    FlutterMethodChannel(name: "islandia/call-activity/control", binaryMessenger: messenger).setMethodCallHandler {
      [weak self] call, result in
      guard call.method == "perform", let args = call.arguments as? [String: Any],
        let id = args["id"] as? String, let raw = args["action"] as? String, let action = CallActionName(rawValue: raw)
      else { return result(false) }
      guard let self else { return result(false) }
      self.adapter.perform(id: id, action: action) { result($0) }
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    adapter.start()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    adapter.stop()
    eventSink = nil
    return nil
  }

  private func send(_ emission: CallActivityAdapter.Emission) {
    var map = emission.fields
    if let icon = emission.icon { map["icon"] = FlutterStandardTypedData(bytes: icon) }
    eventSink?(map)
  }
}
