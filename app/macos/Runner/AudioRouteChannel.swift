import Cocoa
import CoreAudio
import FlutterMacOS

/// Output device / AirPlay / Bluetooth-audio status (§04/§05, alpha) — a
/// stable public API (CoreAudio), unlike Now Playing's MediaRemote detour.
/// Reports the current default output device's name and pushes an update
/// whenever the user switches devices (AirPods connect, HomePod selected,
/// headphones plugged in).
final class AudioRouteAdapter {
  private var eventSink: FlutterEventSink?
  private var isListening = false

  private static let systemObject = AudioObjectID(kAudioObjectSystemObject)

  private static var defaultOutputDeviceAddress = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )

  func start(eventSink: @escaping FlutterEventSink) {
    self.eventSink = eventSink
    emitCurrentDevice()

    guard !isListening else { return }
    isListening = true
    AudioObjectAddPropertyListenerBlock(Self.systemObject, &Self.defaultOutputDeviceAddress, DispatchQueue.main) { [weak self] _, _ in
      self?.emitCurrentDevice()
    }
  }

  func stop() {
    eventSink = nil
    guard isListening else { return }
    isListening = false
    AudioObjectRemovePropertyListenerBlock(Self.systemObject, &Self.defaultOutputDeviceAddress, DispatchQueue.main) { _, _ in }
  }

  private func emitCurrentDevice() {
    guard let sink = eventSink else { return }
    guard let deviceId = Self.currentOutputDeviceId(), let name = Self.deviceName(for: deviceId) else {
      sink(FlutterError(code: "no_output_device", message: "No default output device", details: nil))
      return
    }
    sink([
      "name": name,
      "isBuiltIn": Self.isBuiltIn(deviceId),
    ])
  }

  private static func currentOutputDeviceId() -> AudioDeviceID? {
    var deviceId = AudioDeviceID()
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = defaultOutputDeviceAddress
    let status = AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &deviceId)
    return status == noErr ? deviceId : nil
  }

  private static func deviceName(for deviceId: AudioDeviceID) -> String? {
    var name: CFString = "" as CFString
    var size = UInt32(MemoryLayout<CFString>.size)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioObjectPropertyName,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    let status = withUnsafeMutablePointer(to: &name) { pointer -> OSStatus in
      AudioObjectGetPropertyData(deviceId, &address, 0, nil, &size, pointer)
    }
    return status == noErr ? (name as String) : nil
  }

  /// The built-in speakers/headphone jack transport type — everything else
  /// (Bluetooth, AirPlay, USB, HDMI) is something the user deliberately
  /// switched to.
  private static func isBuiltIn(_ deviceId: AudioDeviceID) -> Bool {
    var transportType: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyTransportType,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    let status = AudioObjectGetPropertyData(deviceId, &address, 0, nil, &size, &transportType)
    return status == noErr && transportType == kAudioDeviceTransportTypeBuiltIn
  }
}

final class AudioRouteChannel: NSObject, FlutterStreamHandler {
  private let adapter = AudioRouteAdapter()

  func register(on controller: FlutterViewController) {
    let channel = FlutterEventChannel(
      name: "islandia/audio-route/updates",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setStreamHandler(self)

    // The Now Playing card's output picker: which outputs there are, and make one the default.
    let control = FlutterMethodChannel(
      name: "islandia/audio-output/control",
      binaryMessenger: controller.engine.binaryMessenger
    )
    control.setMethodCallHandler { call, result in
      switch call.method {
      case "list":
        result(
          AudioOutputDevices.list().map {
            ["id": Int($0.id), "name": $0.name, "isBuiltIn": $0.isBuiltIn, "isCurrent": $0.isCurrent]
          })
      case "getVolume":
        if let reading = AudioOutputDevices.volume() {
          result(["supported": true, "volume": Double(reading.volume), "muted": reading.muted])
        } else {
          result(["supported": false, "volume": 0.0, "muted": false])
        }
      case "setVolume":
        result(AudioOutputDevices.setVolume(Float((call.arguments as? NSNumber)?.doubleValue ?? 0)))
      case "setMuted":
        result(AudioOutputDevices.setMuted((call.arguments as? NSNumber)?.boolValue ?? false))
      case "select":
        guard let id = (call.arguments as? NSNumber)?.uint32Value else {
          result(false)
          return
        }
        result(AudioOutputDevices.setDefault(AudioDeviceID(id)))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    adapter.start(eventSink: events)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    adapter.stop()
    return nil
  }
}

/// The Mac's sound outputs, for the lock-screen card's output picker: which ones there are and a way
/// to make one the default. No permission is needed to read the list or to switch the default.
enum AudioOutputDevices {
  struct Device {
    let id: AudioDeviceID
    let name: String
    let isBuiltIn: Bool
    let isCurrent: Bool
  }

  private static let system = AudioObjectID(kAudioObjectSystemObject)

  private static func address(
    _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
  }

  /// Every device that can play sound, in the system's order, the current default marked.
  static func list() -> [Device] {
    var listAddress = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &listAddress, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &listAddress, 0, nil, &size, &ids) == noErr else { return [] }
    let current = currentId()
    return ids.compactMap { id in
      guard hasOutput(id), transport(id) != kAudioDeviceTransportTypeAggregate, let name = name(id) else { return nil }
      return Device(id: id, name: name, isBuiltIn: transport(id) == kAudioDeviceTransportTypeBuiltIn, isCurrent: id == current)
    }
  }

  /// Makes [id] the output for everything, alerts included. True when the system accepted it.
  @discardableResult
  static func setDefault(_ id: AudioDeviceID) -> Bool {
    var device = id
    let size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var main = address(kAudioHardwarePropertyDefaultOutputDevice)
    let ok = AudioObjectSetPropertyData(system, &main, 0, nil, size, &device) == noErr
    var alerts = address(kAudioHardwarePropertyDefaultSystemOutputDevice)
    _ = AudioObjectSetPropertyData(system, &alerts, 0, nil, size, &device)
    return ok
  }

  // MARK: Volume of the current output

  /// The output volume (0...1) and whether it is muted; nil when the current output has no volume control (some
  /// HDMI and Bluetooth devices set theirs themselves).
  static func volume() -> (volume: Float, muted: Bool)? {
    guard let device = currentId() else { return nil }
    guard let level = averageVolume(device) else { return nil }
    return (level, isMuted(device))
  }

  @discardableResult
  static func setVolume(_ value: Float) -> Bool {
    guard let device = currentId() else { return false }
    let clamped = min(1, max(0, value))
    var wrote = false
    for element in volumeElements(device) {
      var level = clamped
      var volumeAddress = address(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput, element: element)
      if AudioObjectSetPropertyData(device, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float>.size), &level) == noErr {
        wrote = true
      }
    }
    // Moving the volume up from muted unmutes it, as the volume keys do.
    if wrote, clamped > 0, isMuted(device) { setMuted(false) }
    return wrote
  }

  @discardableResult
  static func setMuted(_ muted: Bool) -> Bool {
    guard let device = currentId() else { return false }
    var value: UInt32 = muted ? 1 : 0
    var muteAddress = address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput, element: kAudioObjectPropertyElementMain)
    return AudioObjectSetPropertyData(device, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
  }

  /// The main element when the device has one, else its two channels.
  private static func volumeElements(_ device: AudioDeviceID) -> [AudioObjectPropertyElement] {
    var main = address(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput, element: kAudioObjectPropertyElementMain)
    if AudioObjectHasProperty(device, &main) { return [kAudioObjectPropertyElementMain] }
    return [1, 2].filter {
      var channel = address(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput, element: $0)
      return AudioObjectHasProperty(device, &channel)
    }
  }

  private static func averageVolume(_ device: AudioDeviceID) -> Float? {
    let elements = volumeElements(device)
    guard !elements.isEmpty else { return nil }
    var total: Float = 0
    for element in elements {
      var level: Float = 0
      var size = UInt32(MemoryLayout<Float>.size)
      var volumeAddress = address(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput, element: element)
      guard AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &level) == noErr else { return nil }
      total += level
    }
    return total / Float(elements.count)
  }

  private static func isMuted(_ device: AudioDeviceID) -> Bool {
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    var muteAddress = address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput, element: kAudioObjectPropertyElementMain)
    guard AudioObjectHasProperty(device, &muteAddress) else { return false }
    return AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &size, &value) == noErr && value != 0
  }

  private static func currentId() -> AudioDeviceID? {
    var id = AudioDeviceID()
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var main = address(kAudioHardwarePropertyDefaultOutputDevice)
    return AudioObjectGetPropertyData(system, &main, 0, nil, &size, &id) == noErr ? id : nil
  }

  private static func hasOutput(_ id: AudioDeviceID) -> Bool {
    var streams = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput)
    var size: UInt32 = 0
    return AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &size) == noErr && size > 0
  }

  private static func transport(_ id: AudioDeviceID) -> UInt32 {
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    var transport = address(kAudioDevicePropertyTransportType)
    return AudioObjectGetPropertyData(id, &transport, 0, nil, &size, &value) == noErr ? value : 0
  }

  private static func name(_ id: AudioDeviceID) -> String? {
    var name: CFString = "" as CFString
    var size = UInt32(MemoryLayout<CFString>.size)
    var nameAddress = address(kAudioObjectPropertyName)
    let status = withUnsafeMutablePointer(to: &name) { AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &size, $0) }
    return status == noErr ? (name as String) : nil
  }
}
