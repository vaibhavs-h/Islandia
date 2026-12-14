import Cocoa
import Combine
import SwiftUI

/// What the lock-screen card shows. Dart pushes a fresh reading whenever the track, the play
/// state or the output device changes; the progress bar and times are worked out here from the
/// elapsed time and the moment it was read, so nothing needs to arrive once a second.
final class LockCardModel: ObservableObject {
  enum Command: String {
    case previous, toggle, next
  }

  enum Output {
    case speakers, airpods, airpodsPro, airpodsMax, headphones, other
  }

  /// How the card is arriving, which sets how much choreography it gets (see LockMotion).
  enum AppearKind {
    /// The Mac has just locked: the full sequence.
    case freshLock
    /// The lock screen was already up (music started while locked): a lighter one.
    case alreadyLocked
    /// The display woke onto the lock screen: nearly instant.
    case wake
  }

  /// Dart says there is something worth showing (a player, not hidden by the pause timer).
  @Published var hasPlayer = false
  @Published var title = ""
  @Published var artist = ""
  @Published var sourceName = ""
  @Published var artwork: NSImage?
  @Published var isPlaying = false
  /// Seconds elapsed as of [stamp]; nil when the player doesn't say.
  @Published var elapsed: Double = 0
  @Published var duration: Double?
  @Published var stamp = Date()
  @Published var output = Output.speakers
  @Published var outputName = ""
  /// One sound output in the card's picker.
  struct OutputDevice: Identifiable {
    let id: UInt32
    let name: String
    let output: Output
    let isCurrent: Bool
  }

  /// Where a switch of the output stands.
  enum SwitchState: Equatable {
    case idle
    case connecting(UInt32)
    case failed(UInt32)
  }

  /// The output picker replaces the card's content while it is open.
  @Published var outputPickerOpen = false
  @Published var outputDevices: [OutputDevice] = []
  @Published var switchState = SwitchState.idle
  private var pickerTimer: Timer?
  private var failTimer: Timer?

  func toggleOutputPicker() {
    outputPickerOpen ? closeOutputPicker() : openOutputPicker()
  }

  func openOutputPicker() {
    refreshOutputs()
    switchState = .idle
    outputPickerOpen = true
    armPickerTimer()
  }

  func closeOutputPicker() {
    pickerTimer?.invalidate()
    pickerTimer = nil
    failTimer?.invalidate()
    failTimer = nil
    outputPickerOpen = false
    switchState = .idle
  }

  /// Switches the Mac's sound to [device]: a beat of "Connecting…", then it is the output (the check moves and
  /// the picker closes), or the system refuses and a banner offers Retry.
  func pickOutput(_ device: OutputDevice) {
    armPickerTimer()
    if device.isCurrent {
      closeOutputPicker()
      return
    }
    failTimer?.invalidate()
    switchState = .connecting(device.id)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
      guard let self, self.switchState == .connecting(device.id) else { return }
      if AudioOutputDevices.setDefault(device.id) {
        self.output = device.output
        self.outputName = device.name
        self.refreshOutputs()
        self.refreshVolume()
        self.switchState = .idle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { [weak self] in self?.closeOutputPicker() }
      } else {
        self.switchState = .failed(device.id)
        self.failTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
          if case .failed = self?.switchState { self?.switchState = .idle }
        }
      }
    }
  }

  /// A picker nobody touches closes itself, so the card is never left on the list.
  func armPickerTimer() {
    pickerTimer?.invalidate()
    pickerTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
      self?.closeOutputPicker()
    }
  }

  private func refreshOutputs() {
    outputDevices = AudioOutputDevices.list().map {
      OutputDevice(
        id: $0.id, name: $0.name, output: LockCardChannel.output(named: $0.name, builtIn: $0.isBuiltIn),
        isCurrent: $0.isCurrent)
    }
  }

  // MARK: Podcast mode

  /// A podcast or audiobook app: 15 second skips replace previous / next, and a speed capsule shows.
  @Published var isSpokenWord = false
  @Published var speedIndex = 0
  static let speeds: [Double] = [1.0, 1.25, 1.5, 2.0, 0.75]
  var speedLabel: String {
    let rate = Self.speeds[speedIndex]
    return rate == rate.rounded() ? String(format: "%.1fx", rate) : "\(rate)x"
  }
  var onSeek: ((Double) -> Void)?
  var onSpeed: ((Double) -> Void)?

  /// Jumps to [seconds] into the track; the bar shows it at once rather than waiting for the player.
  func seek(to seconds: Double) {
    elapsed = seconds
    stamp = Date()
    onSeek?(seconds)
  }

  func skip(_ delta: Double) {
    seek(to: min(max(0, elapsedNow(at: Date()) + delta), duration ?? .greatestFiniteMagnitude))
  }

  func cycleSpeed() {
    speedIndex = (speedIndex + 1) % Self.speeds.count
    onSpeed?(Self.speeds[speedIndex])
  }

  // MARK: Volume (of the output in use)

  @Published var volumeSupported = false
  @Published var volume: Float = 0
  @Published var volumeMuted = false

  func refreshVolume() {
    if let reading = AudioOutputDevices.volume() {
      volumeSupported = true
      volume = reading.volume
      volumeMuted = reading.muted
    } else {
      volumeSupported = false
    }
  }

  func setVolume(_ value: Float) {
    volume = min(max(value, 0), 1)
    volumeMuted = false
    AudioOutputDevices.setVolume(volume)
  }

  func toggleMute() {
    volumeMuted.toggle()
    AudioOutputDevices.setMuted(volumeMuted)
  }

  /// The "hide track details" preference: only transport controls, no title, artist, artwork or times.
  @Published var hideDetails = false

  // MARK: Motion state

  /// True while the card is on screen: the content's entrance and exit follow it.
  @Published var presented = false
  @Published var appearKind = AppearKind.freshLock
  /// True for a slow, gentle exit (a paused player expiring) rather than the quick one on unlock.
  @Published var gentleExit = false
  @Published var appearedAt = Date.distantPast
  /// Bumped to play the one-off highlight sweep across the glass.
  @Published var sweepToken = 0
  /// Bumped when the track changes, so the title, artist and artwork can hand over.
  @Published var trackID = 0
  /// +1 when the change followed a press of Next, -1 after Previous, 0 otherwise (a new song, or the
  /// first one arriving).
  @Published var trackDirection = 0
  /// Bumped whenever the artwork is set or cleared.
  @Published var artworkVersion = 0
  /// False while the display sleeps, which stops every repeating animation.
  @Published var isAwake = true

  var trackKey = ""
  private var lastCommand: (command: Command, at: Date)?
  var onCommand: ((Command) -> Void)?

  /// A press of one of the card's buttons. Remembered briefly so the track change that follows
  /// can slide the right way.
  func send(_ command: Command) {
    lastCommand = (command, Date())
    onCommand?(command)
  }

  func consumeDirection() -> Int {
    defer { lastCommand = nil }
    guard let last = lastCommand, Date().timeIntervalSince(last.at) < 3 else { return 0 }
    switch last.command {
    case .next: return 1
    case .previous: return -1
    case .toggle: return 0
    }
  }

  var hasDuration: Bool { (duration ?? 0) > 0 }
  var isCompact: Bool { hideDetails || !hasDuration }
  var cardHeight: CGFloat { isCompact ? 132 : 162 }

  func elapsedNow(at date: Date) -> Double {
    guard isPlaying else { return elapsed }
    let value = elapsed + max(0, date.timeIntervalSince(stamp))
    guard let duration, duration > 0 else { return value }
    return min(value, duration)
  }

  static func formatted(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    return String(format: "%d:%02d", total / 60, total % 60)
  }
}

/// The card's width, in one place: every part is placed from it, so the card can be made wider or narrower.
enum LockCardLayout {
  static let width: CGFloat = 392
}

/// The motion tokens from the motion spec (temp/lock-screen-now-playing-spec.md), in one place.
enum LockMotion {
  enum Slot { case artwork, text, progress, times, controls, wave }

  /// How long after the card starts to appear each part of it starts, in seconds.
  static func delay(_ slot: Slot, _ kind: LockCardModel.AppearKind) -> Double {
    switch kind {
    case .freshLock:
      switch slot {
      case .artwork: return 0.05
      case .text: return 0.08
      case .progress: return 0.11
      case .times: return 0.125
      case .controls: return 0.155
      case .wave: return 0.195
      }
    case .alreadyLocked: return slot == .wave ? 0.09 : 0.035
    case .wake: return slot == .wave ? 0.06 : 0
    }
  }

  static func duration(_ slot: Slot, _ kind: LockCardModel.AppearKind) -> Double {
    switch kind {
    case .freshLock:
      switch slot {
      case .artwork: return 0.28
      case .times: return 0.20
      default: return 0.24
      }
    case .alreadyLocked: return slot == .wave ? 0.20 : 0.22
    case .wake: return slot == .wave ? 0.18 : 0.24
    }
  }

  static func easeOut(_ duration: Double) -> Animation { .timingCurve(0.16, 1.0, 0.3, 1.0, duration: duration) }
  static func easeIn(_ duration: Double) -> Animation { .timingCurve(0.32, 0.0, 0.67, 0.0, duration: duration) }
  static func easeInOut(_ duration: Double) -> Animation { .timingCurve(0.45, 0.05, 0.55, 0.95, duration: duration) }

  static let trackSlide = Animation.spring(response: 0.28, dampingFraction: 0.94)
  static let glyphPop = Animation.spring(response: 0.26, dampingFraction: 0.82)
  static let buttonRelease = Animation.spring(response: 0.24, dampingFraction: 0.78)
  static let reflow = Animation.spring(response: 0.30, dampingFraction: 0.92)
}

private struct Ink {
  let dark: Bool

  private func tone(_ onDark: Double, _ onLight: Double) -> Color {
    dark ? Color.white.opacity(onDark) : Color.black.opacity(onLight)
  }

  var title: Color { tone(0.96, 0.88) }
  var artist: Color { tone(0.66, 0.60) }
  var time: Color { tone(0.66, 0.60) }
  var icon: Color { tone(0.95, 0.88) }
  var iconSecondary: Color { tone(0.70, 0.64) }
  var iconDisabled: Color { tone(0.36, 0.34) }
  var track: Color { tone(0.18, 0.14) }
  var fill: Color { tone(0.88, 0.82) }
  var fillPaused: Color { tone(0.44, 0.38) }
  var hover: Color { tone(0.14, 0.09) }
  var pressed: Color { tone(0.22, 0.15) }
  var artStroke: Color { tone(0.16, 0.10) }
  var fallbackFill: Color { tone(0.12, 0.08) }
  var fallbackGlyph: Color { tone(0.55, 0.48) }
  /// The live bars: green (#30D158 on dark glass, the darker #248A3D on light so it holds its contrast).
  var waveform: Color {
    dark ? Color(red: 0.188, green: 0.820, blue: 0.345).opacity(0.92) : Color(red: 0.141, green: 0.541, blue: 0.239).opacity(0.96)
  }
  var waveformIdle: Color { tone(0.34, 0.30) }
  var playFill: Color { dark ? .white : Color(white: 0.11) }
  var playGlyph: Color { dark ? .black : .white }
  var capsule: Color { tone(0.10, 0.07) }
  var capsuleHover: Color { tone(0.17, 0.12) }
  var hairline: Color { tone(0.10, 0.08) }
  var tick: Color { dark ? .white : Color(white: 0.11) }
  var tooltipFill: Color { dark ? Color(white: 0.12).opacity(0.94) : Color.white.opacity(0.94) }
  var tooltipRim: Color { tone(0.14, 0.10) }
  var volumeTrack: Color { tone(0.18, 0.14) }
  var volumeTrackDisabled: Color { tone(0.10, 0.09) }
  var volumeFill: Color { tone(0.86, 0.80) }
  var pickerCheck: Color { dark ? Color(red: 0.039, green: 0.518, blue: 1) : Color(red: 0, green: 0.478, blue: 1) }
  var warnFill: Color { dark ? Color(red: 0.137, green: 0.110, blue: 0.071).opacity(0.92) : Color(red: 1, green: 0.965, blue: 0.902).opacity(0.94) }
  var warnRim: Color { dark ? Color(red: 1, green: 0.624, blue: 0.039).opacity(0.32) : Color(red: 0.698, green: 0.314, blue: 0).opacity(0.24) }
  var warnText: Color { dark ? Color(red: 0.961, green: 0.847, blue: 0.659) : Color(red: 0.478, green: 0.220, blue: 0) }
  var warnAccent: Color { dark ? Color(red: 1, green: 0.624, blue: 0.039) : Color(red: 0.698, green: 0.314, blue: 0) }
}

/// One part of the card arriving: it fades (and rises a little) in its own turn, so the glass
/// settles first and the content resolves inside it. With Reduce Motion it is a plain fade.
private struct Entrance: ViewModifier {
  /// Plain values, not the model: a modifier that only held a reference to the model would never be
  /// told that `presented` changed, and its part of the card could stay invisible.
  let presented: Bool
  let kind: LockCardModel.AppearKind
  let gentle: Bool
  let slot: LockMotion.Slot
  var rise: CGFloat = 5
  var scale: CGFloat = 1
  var anchor: UnitPoint = .center

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let moves = !reduceMotion
    let appear: Animation =
      reduceMotion
      ? LockMotion.easeOut(0.18)
      : LockMotion.easeOut(LockMotion.duration(slot, kind)).delay(LockMotion.delay(slot, kind))
    // On the way out the glass carries the fade; a paused player expiring lets the content go first.
    let leave: Animation = gentle ? LockMotion.easeInOut(0.36) : LockMotion.easeIn(0.10)
    return content
      .opacity(presented ? 1 : 0)
      .scaleEffect(presented || !moves ? 1 : scale, anchor: anchor)
      .offset(y: presented || !moves ? 0 : rise)
      .animation(presented ? appear : leave, value: presented)
  }
}

struct LockCardView: View {
  @ObservedObject var model: LockCardModel
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// The one-off highlight that crosses the glass as the card arrives after a lock.
  @State private var sweepX: CGFloat = -0.5
  @State private var sweepVisible = false

  private var ink: Ink { Ink(dark: scheme == .dark) }

  private func entrance(
    _ slot: LockMotion.Slot, rise: CGFloat = 5, scale: CGFloat = 1, anchor: UnitPoint = .center
  ) -> Entrance {
    Entrance(
      presented: model.presented, kind: model.appearKind, gentle: model.gentleExit, slot: slot, rise: rise,
      scale: scale, anchor: anchor)
  }

  private var showsProgress: Bool { !model.isCompact }
  /// y of the control row's top: 112 with the progress bar above it, 86 without.
  private var controlsTop: CGFloat { showsProgress ? 112 : 86 }

  var body: some View {
    ZStack(alignment: .topLeading) {
      ZStack(alignment: .topLeading) {
        artwork
        titleBlock
        waveform.modifier(entrance(.wave, rise: 0)).offset(x: LockCardLayout.width - 36, y: 28)
        if showsProgress {
          progress.transition(reduceMotion ? .opacity : AnyTransition.opacity.combined(with: .offset(y: -4)))
        }
        controls
      }
      .opacity(model.outputPickerOpen ? 0 : 1)
      .allowsHitTesting(!model.outputPickerOpen)
      if model.outputPickerOpen {
        OutputPicker(model: model, ink: ink)
          .transition(reduceMotion ? .opacity : AnyTransition.opacity.combined(with: .offset(y: 4)))
      }
      sweep
    }
    .animation(reduceMotion ? LockMotion.easeOut(0.12) : LockMotion.easeOut(0.2), value: model.outputPickerOpen)
    .onReceive(model.$presented) { presented in
      if presented { model.refreshVolume() } else { model.closeOutputPicker() }
    }
    .frame(width: LockCardLayout.width, height: model.cardHeight, alignment: .topLeading)
    .animation(reduceMotion ? nil : LockMotion.reflow, value: model.cardHeight)
    .animation(reduceMotion ? LockMotion.easeOut(0.1) : LockMotion.easeOut(0.18), value: showsProgress)
    .onReceive(model.$sweepToken.dropFirst()) { _ in playSweep() }
  }

  // MARK: Artwork and text

  private var artwork: some View {
    ZStack {
      ZStack {
        if model.hideDetails || model.artwork == nil {
          RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ink.fallbackFill)
          Image(systemName: "music.note")
            .font(.system(size: model.hideDetails ? 20 : 22, weight: .medium))
            .foregroundColor(ink.fallbackGlyph)
        } else if let image = model.artwork {
          Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        }
      }
      // A new cover (or none) hands over to the old one: it fades and settles in from a touch smaller.
      .id(model.hideDetails ? -1 : model.artworkVersion)
      .transition(
        reduceMotion
          ? .opacity : .asymmetric(insertion: AnyTransition.scale(scale: 0.94).combined(with: .opacity), removal: .opacity)
      )
      if model.hideDetails {
        ZStack {
          Circle().fill(scheme == .dark ? Color(white: 0.11).opacity(0.9) : Color.white.opacity(0.9))
          Image(systemName: "lock.fill").font(.system(size: 8.5, weight: .semibold)).foregroundColor(ink.icon)
        }
        .frame(width: 14, height: 14)
        .offset(x: 20, y: 20)
        .transition(reduceMotion ? .opacity : AnyTransition.scale(scale: 0.4).combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? LockMotion.easeOut(0.14) : LockMotion.easeOut(0.26).delay(0.04), value: model.artworkVersion)
    .animation(reduceMotion ? LockMotion.easeOut(0.14) : LockMotion.glyphPop, value: model.hideDetails)
    .frame(width: 56, height: 56)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ink.artStroke, lineWidth: 0.5))
    .shadow(color: Color.black.opacity(scheme == .dark ? 0.24 : 0.16), radius: 8, x: 0, y: 3)
    // Paused: the cover goes quiet (less colour, a touch darker) instead of shrinking.
    .saturation(model.isPlaying ? 1 : 0.15)
    .brightness(model.isPlaying ? 0 : -0.14)
    .animation(reduceMotion ? LockMotion.easeOut(0.14) : LockMotion.easeOut(0.24), value: model.isPlaying)
    .modifier(entrance(.artwork, rise: 5, scale: 0.92))
    .offset(x: 16, y: 16)
  }

  /// The slide a new track's text arrives with: from the side the press came from, or from just
  /// below when it was not a press (a new song, or the first one).
  private var trackTransition: AnyTransition {
    guard !reduceMotion else { return .opacity }
    let direction = CGFloat(model.trackDirection)
    let offset = model.trackDirection == 0 ? CGSize(width: 0, height: 4) : CGSize(width: 10 * direction, height: 0)
    return .asymmetric(insertion: AnyTransition.opacity.combined(with: .offset(offset)), removal: .opacity)
  }

  private var titleBlock: some View {
    let title = model.hideDetails ? "Now Playing" : model.title
    let subtitle =
      model.hideDetails ? "Hidden on Lock Screen" : (model.artist.isEmpty ? model.sourceName : model.artist)
    let identity = model.hideDetails ? -1 : model.trackID
    // A podcast's show name leaves room for the speed capsule beside it.
    let showsSpeed = model.isSpokenWord && !model.hideDetails
    let textWidth = LockCardLayout.width - 134
    let artistWidth: CGFloat = showsSpeed ? textWidth - 46 : textWidth
    return ZStack(alignment: .topLeading) {
      ZStack(alignment: .topLeading) {
        FadingText(
          text: title, size: 15, weight: .semibold, kerning: -0.2,
          color: ink.title.opacity(model.isPlaying ? 1 : 0.9), width: textWidth, fadeFrom: textWidth - 20
        )
        .id(identity)
        .transition(trackTransition)
      }
      .animation(reduceMotion ? LockMotion.easeOut(0.14) : LockMotion.trackSlide.delay(0.055), value: identity)
      .offset(x: 84, y: 22)
      ZStack(alignment: .topLeading) {
        FadingText(
          text: subtitle, size: 13, weight: .regular, kerning: -0.1, color: ink.artist, width: artistWidth,
          fadeFrom: artistWidth - 20
        )
        .id(identity)
        .transition(trackTransition)
      }
      .animation(reduceMotion ? LockMotion.easeOut(0.14) : LockMotion.trackSlide.delay(0.08), value: identity)
      .offset(x: 84, y: 44)
      if showsSpeed {
        SpeedCapsule(model: model, ink: ink).offset(x: LockCardLayout.width - 88, y: 43)
      }
    }
    .modifier(entrance(.text))
  }

  // MARK: Waveform

  private static let amplitudes: [Double] = [0.72, 1.0, 0.86, 0.58]
  private static let phases: [Double] = [0, 0.22, 0.46, 0.14]

  @ViewBuilder private var waveform: some View {
    if model.isPlaying && !reduceMotion {
      // Stops at once when the display sleeps, so nothing runs while nobody is looking.
      TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !model.isAwake)) { timeline in
        let bloom = Self.bloom(
          since: timeline.date.timeIntervalSince(model.appearedAt) - LockMotion.delay(.wave, model.appearKind))
        bars(heights: Self.liveHeights(at: timeline.date, scale: bloom), color: ink.waveform)
      }
    } else if model.isPlaying {
      bars(heights: [5, 11, 8, 4], color: ink.waveform)
    } else {
      // Paused: four still dots.
      bars(heights: [2.5, 2.5, 2.5, 2.5], color: ink.waveformIdle)
    }
  }

  /// The bars grow up from nothing over 240 ms as the card arrives, then settle into the loop.
  private static func bloom(since seconds: Double) -> Double {
    guard seconds < 0.24 else { return 1 }
    let t = max(0, seconds) / 0.24
    return 1 - pow(1 - t, 3)
  }

  private func bars(heights: [CGFloat], color: Color) -> some View {
    HStack(alignment: .center, spacing: 2.5) {
      ForEach(0..<4, id: \.self) { index in
        Capsule().fill(color).frame(width: 2.5, height: heights[index])
      }
    }
    .frame(width: 18, height: 13)
    .animation(reduceMotion ? nil : LockMotion.easeOut(0.22), value: model.isPlaying)
  }

  /// Four bars on a 960 ms ease-in-out loop, each offset in time and capped at its own height.
  private static func liveHeights(at date: Date, scale: Double) -> [CGFloat] {
    let t = date.timeIntervalSinceReferenceDate
    return (0..<4).map { index in
      let phase = ((t - phases[index]) / 0.96).truncatingRemainder(dividingBy: 1)
      let wave = 0.5 - 0.5 * cos(phase * 2 * .pi)
      return CGFloat(3 + (13 - 3) * amplitudes[index] * wave * scale)
    }
  }

  // MARK: Progress

  private var progress: some View {
    ProgressBlock(model: model, ink: ink)
      .modifier(entrance(.progress, rise: 0))
  }

  // MARK: Controls

  private var controls: some View {
    ZStack(alignment: .topLeading) {
      VolumeControl(model: model, ink: ink).offset(x: 16, y: controlsTop + 2)
      if model.isSpokenWord {
        CardButton(
          size: 28, glyph: "gobackward.15", glyphSize: 16, weight: .regular, tint: ink.icon, ink: ink, nudge: 0,
          label: "Back 15 Seconds"
        ) { model.skip(-15) }
        .offset(x: LockCardLayout.width / 2 - 58, y: controlsTop + 2)
      } else {
        CardButton(
          size: 28, glyph: "backward.fill", glyphSize: 14, weight: .semibold, tint: ink.icon, ink: ink, nudge: -2.5,
          label: "Previous Track"
        ) { model.send(.previous) }
        .offset(x: LockCardLayout.width / 2 - 58, y: controlsTop + 2)
      }
      CardButton(
        size: 32, glyph: model.isPlaying ? "pause.fill" : "play.fill", glyphSize: 16, weight: .semibold,
        tint: ink.playGlyph, ink: ink, nudge: 0, label: model.isPlaying ? "Pause" : "Play", fill: ink.playFill
      ) { model.send(.toggle) }
      .offset(x: LockCardLayout.width / 2 - 16, y: controlsTop)
      if model.isSpokenWord {
        CardButton(
          size: 28, glyph: "goforward.15", glyphSize: 16, weight: .regular, tint: ink.icon, ink: ink, nudge: 0,
          label: "Forward 15 Seconds"
        ) { model.skip(15) }
        .offset(x: LockCardLayout.width / 2 + 30, y: controlsTop + 2)
      } else {
        CardButton(
          size: 28, glyph: "forward.fill", glyphSize: 14, weight: .semibold, tint: ink.icon, ink: ink, nudge: 2.5,
          label: "Next Track"
        ) { model.send(.next) }
        .offset(x: LockCardLayout.width / 2 + 30, y: controlsTop + 2)
      }
      OutputControl(model: model, ink: ink)
        .frame(width: LockCardLayout.width - 16, alignment: .trailing)
        .offset(y: controlsTop + 2)
    }
    .frame(width: LockCardLayout.width, height: 162, alignment: .topLeading)
    .modifier(entrance(.controls, rise: 4, scale: 0.94, anchor: UnitPoint(x: 0.5, y: 0.82)))
    // The controls slide with the card's height instead of jumping when it reflows.
    .animation(reduceMotion ? nil : LockMotion.reflow, value: controlsTop)
  }

  // MARK: Highlight sweep

  /// A soft diagonal band that crosses the glass once as the card arrives after a lock, clipped to
  /// the card's shape. Drawn as ordinary content on top of the glass, so it needs nothing from the
  /// system material, and removed afterwards so it costs nothing at rest.
  @ViewBuilder private var sweep: some View {
    if sweepVisible {
      GeometryReader { proxy in
        LinearGradient(
          colors: [.clear, Color.white.opacity(scheme == .dark ? 0.12 : 0.22), .clear],
          startPoint: .leading, endPoint: .trailing
        )
        .frame(width: proxy.size.width * 0.55, height: proxy.size.height * 1.6)
        .rotationEffect(.degrees(-22))
        .offset(x: proxy.size.width * sweepX, y: -proxy.size.height * 0.3)
      }
      .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
      .allowsHitTesting(false)
    }
  }

  private func playSweep() {
    guard !reduceMotion else { return }
    sweepX = -0.5
    sweepVisible = true
    withAnimation(LockMotion.easeOut(0.52).delay(0.12)) { sweepX = 1.1 }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { sweepVisible = false }
  }
}

/// The progress bar, the elapsed and total time, and scrubbing. It re-reads the clock ten times a second
/// while the track is playing and the display is awake, and does nothing otherwise. (A TimelineView did
/// this before, but inside this card it stopped drawing at all.)
///
/// After a moment under the pointer (or on pressing it) the 3.5 pt track thickens to 5.5 pt and
/// brightens; dragging shows a thin tick and the time left in a small pill above it, and letting go seeks.
/// A tap seeks too.
private struct ProgressBlock: View {
  @ObservedObject var model: LockCardModel
  let ink: Ink
  @State private var now = Date()
  @State private var engaged = false
  @State private var dragging = false
  @State private var dragFraction: CGFloat = 0
  @State private var dwell: DispatchWorkItem?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
  private let trackX: CGFloat = 56
  private let trackWidth: CGFloat = LockCardLayout.width - 112

  var body: some View {
    let duration = max(model.duration ?? 1, 1)
    let live = model.elapsedNow(at: now)
    let fraction = dragging ? dragFraction : CGFloat(min(live / duration, 1))
    let shown = dragging ? Double(dragFraction) * duration : live
    let thick = engaged || dragging
    let height: CGFloat = thick ? 5.5 : 3.5
    let fillColor = thick ? ink.tick.opacity(1) : (model.isPlaying ? ink.fill : ink.fillPaused)
    ZStack(alignment: .topLeading) {
      Capsule().fill(ink.track).frame(width: trackWidth, height: height).offset(x: trackX, y: 92 - height / 2)
      Capsule().fill(fillColor)
        .frame(width: max(0, trackWidth * fraction), height: height)
        .offset(x: trackX, y: 92 - height / 2)
      if dragging {
        RoundedRectangle(cornerRadius: 1.25, style: .continuous).fill(ink.tick)
          .frame(width: 2.5, height: 10)
          .shadow(color: Color.black.opacity(0.35), radius: 1.5)
          .offset(x: trackX + trackWidth * fraction - 1.25, y: 87)
      }
      Text(LockCardModel.formatted(shown))
        .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundColor(ink.time)
        .frame(width: 36, alignment: .leading)
        .offset(x: 16, y: 86)
      Text(LockCardModel.formatted(duration))
        .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundColor(ink.time)
        .frame(width: 36, alignment: .trailing)
        .offset(x: LockCardLayout.width - 52, y: 86)
      // The hit zone: 228 x 20 round the track.
      Color.clear
        .frame(width: trackWidth, height: 20)
        .contentShape(Rectangle())
        .offset(x: trackX, y: 82)
        .onHover { inside in
          dwell?.cancel()
          if inside {
            let work = DispatchWorkItem { engaged = true }
            dwell = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
          } else {
            engaged = false
          }
        }
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              dragging = true
              dragFraction = min(max(value.location.x / trackWidth, 0), 1)
            }
            .onEnded { value in
              let f = min(max(value.location.x / trackWidth, 0), 1)
              dragging = false
              model.seek(to: Double(f) * duration)
            }
        )
      if dragging {
        Text("-" + LockCardModel.formatted(max(duration - shown, 0)))
          .font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundColor(ink.title)
          .padding(.horizontal, 8)
          .frame(minWidth: 46, minHeight: 20)
          .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(ink.tooltipFill))
          .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(ink.tooltipRim, lineWidth: 0.5))
          .offset(x: min(max(trackX + trackWidth * fraction - 23, trackX), trackX + trackWidth - 46), y: 63)
          .transition(reduceMotion ? .opacity : AnyTransition.opacity.combined(with: .offset(y: 4)))
      }
    }
    .frame(width: LockCardLayout.width, height: 162, alignment: .topLeading)
    .animation(reduceMotion ? LockMotion.easeOut(0.1) : LockMotion.easeOut(0.16), value: thick)
    .animation(reduceMotion ? LockMotion.easeOut(0.1) : LockMotion.easeOut(0.16), value: dragging)
    .onReceive(ticker) { date in
      if model.isPlaying && model.isAwake { now = date }
    }
    // A pause or a seek shows the new position at once.
    .onReceive(model.$stamp) { _ in now = Date() }
    .onReceive(model.$isPlaying) { _ in now = Date() }
  }
}

/// A single line that never wraps: if it is wider than its box, the last 24 pt fade out instead
/// of cutting off or adding an ellipsis.
private struct FadingText: View {
  let text: String
  let size: CGFloat
  let weight: Font.Weight
  let kerning: CGFloat
  let color: Color
  let width: CGFloat
  let fadeFrom: CGFloat

  @State private var textWidth: CGFloat = 0

  var body: some View {
    Text(text)
      .font(.system(size: size, weight: weight)).kerning(kerning).foregroundColor(color)
      .lineLimit(1).fixedSize(horizontal: true, vertical: false)
      .background(
        GeometryReader { proxy in Color.clear.preference(key: TextWidthKey.self, value: proxy.size.width) }
      )
      .onPreferenceChange(TextWidthKey.self) { textWidth = $0 }
      .frame(width: width, height: size + 4, alignment: .leading)
      .clipped()
      .mask(
        LinearGradient(
          stops: textWidth > width
            ? [
              .init(color: .black, location: 0), .init(color: .black, location: fadeFrom / width),
              .init(color: .clear, location: 1),
            ] : [.init(color: .black, location: 0), .init(color: .black, location: 1)],
          startPoint: .leading, endPoint: .trailing)
      )
  }
}

private struct TextWidthKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// A round transport button with the spec's hover wash and pressed squeeze. Its glyph swaps with a
/// small pop when it changes (play <-> pause).
private struct CardButton: View {
  let size: CGFloat
  let glyph: String
  let glyphSize: CGFloat
  let weight: Font.Weight
  let tint: Color
  let ink: Ink
  /// How far the glyph slides sideways while pressed (previous goes left, next goes right).
  let nudge: CGFloat
  let label: String
  var fill: Color? = nil
  let action: () -> Void

  @State private var hovering = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Button(action: action) {
      ZStack {
        Image(systemName: glyph)
          .font(.system(size: glyphSize, weight: weight))
          .foregroundColor(tint)
          .id(glyph)
          .transition(reduceMotion ? .opacity : AnyTransition.scale(scale: 0.72).combined(with: .opacity))
      }
      .animation(reduceMotion ? LockMotion.easeOut(0.12) : LockMotion.glyphPop, value: glyph)
      .frame(width: size, height: size)
      .background(Circle().fill(fill ?? Color.clear))
      .contentShape(Circle())
    }
    .buttonStyle(CardPressStyle(hovering: hovering, ink: ink, nudge: nudge, reduceMotion: reduceMotion))
    .onHover { hovering = $0 }
    .accessibilityLabel(label)
  }
}

private struct CardPressStyle: ButtonStyle {
  let hovering: Bool
  let ink: Ink
  let nudge: CGFloat
  let reduceMotion: Bool

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(Circle().fill(configuration.isPressed ? ink.pressed : (hovering ? ink.hover : Color.clear)))
      .opacity(reduceMotion && configuration.isPressed ? 0.7 : 1)
      .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.9 : (hovering ? 1.04 : 1)))
      .offset(x: reduceMotion || !configuration.isPressed ? 0 : nudge)
      // Down is quick and direct; letting go springs back with a little snap.
      .animation(
        configuration.isPressed ? LockMotion.easeOut(0.07) : (reduceMotion ? LockMotion.easeOut(0.12) : LockMotion.buttonRelease),
        value: configuration.isPressed
      )
      .animation(LockMotion.easeOut(0.12), value: hovering)
  }
}

/// The glyph for an output.
private func outputSymbol(for output: LockCardModel.Output) -> String {
  let wanted: [String]
  switch output {
  case .speakers: wanted = ["laptopcomputer"]
  case .airpodsPro: wanted = ["airpods.pro", "airpods", "headphones"]
  case .airpodsMax: wanted = ["airpodsmax", "headphones"]
  case .airpods: wanted = ["airpods", "headphones"]
  case .headphones: wanted = ["headphones"]
  case .other: wanted = ["speaker.wave.2.fill"]
  }
  return wanted.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? "speaker.wave.2.fill"
}

/// The trailing output control: a 28 pt laptop button for the Mac's speakers, a capsule with the device's glyph
/// and name for anything else (a generic speaker with no name in the private mode, so a device's name is not
/// on show to a locked screen). Pressing it opens the output picker.
private struct OutputControl: View {
  @ObservedObject var model: LockCardModel
  let ink: Ink
  @State private var hovering = false

  var body: some View {
    let symbol = outputSymbol(for: model.output)
    if model.output == .speakers || model.hideDetails || model.outputName.isEmpty {
      CardButton(
        size: 28, glyph: model.hideDetails && model.output != .speakers ? "speaker.wave.2.fill" : symbol, glyphSize: 14,
        weight: .medium, tint: ink.iconSecondary, ink: ink, nudge: 0, label: "Audio Output: \(model.outputName)"
      ) { model.toggleOutputPicker() }
      .help(model.hideDetails ? "" : model.outputName)
    } else {
      Button { model.toggleOutputPicker() } label: {
        HStack(spacing: 4) {
          Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundColor(ink.icon)
            .id(symbol)
            .transition(AnyTransition.scale(scale: 0.72).combined(with: .opacity))
          Text(model.outputName).font(.system(size: 10.5, weight: .medium)).foregroundColor(ink.iconSecondary)
            .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: 108, minHeight: 28, maxHeight: 28)
        .background(Capsule().fill(hovering ? ink.capsuleHover : ink.capsule))
        .animation(LockMotion.glyphPop, value: symbol)
        .animation(LockMotion.easeOut(0.12), value: hovering)
      }
      .buttonStyle(.plain)
      .onHover { hovering = $0 }
      .help(model.outputName)
      .accessibilityLabel("Audio Output: \(model.outputName)")
    }
  }
}

/// The inline volume at the bottom left: a speaker (press it to mute) and a 56 pt slider, the volume of the
/// output in use. For an output that sets its own volume it is quiet: a dimmed speaker, an empty track, no
/// thumb, and "Fixed volume output" on hover.
private struct VolumeControl: View {
  @ObservedObject var model: LockCardModel
  let ink: Ink
  @State private var hovering = false
  @State private var dragging = false

  private var symbol: String {
    if model.volumeMuted || model.volume <= 0.01 { return "speaker.slash.fill" }
    if model.volume < 0.34 { return "speaker.wave.1.fill" }
    if model.volume < 0.67 { return "speaker.wave.2.fill" }
    return "speaker.wave.3.fill"
  }

  var body: some View {
    let enabled = model.volumeSupported
    let level = model.volumeMuted ? CGFloat(0) : CGFloat(model.volume)
    let engaged = enabled && (hovering || dragging)
    let trackHeight: CGFloat = engaged ? 4.5 : 3
    let thumb: CGFloat = dragging ? 10 : 8
    HStack(spacing: 4) {
      Button { model.toggleMute() } label: {
        Image(systemName: symbol)
          .font(.system(size: 12))
          .foregroundColor(enabled ? (engaged ? ink.icon : ink.iconSecondary) : ink.iconDisabled)
          .frame(width: 20, height: 28)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(!enabled)
      .accessibilityLabel(model.volumeMuted ? "Unmute" : "Mute")
      ZStack(alignment: .leading) {
        Capsule().fill(enabled ? ink.volumeTrack : ink.volumeTrackDisabled).frame(width: 56, height: trackHeight)
        if enabled {
          Capsule().fill(ink.volumeFill).frame(width: 56 * level, height: trackHeight)
          Circle().fill(ink.icon).frame(width: thumb, height: thumb)
            .offset(x: min(max(56 * level - thumb / 2, 0), 56 - thumb))
        }
      }
      .frame(width: 56, height: 28)
      .contentShape(Rectangle())
      .allowsHitTesting(enabled)
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            dragging = true
            model.setVolume(Float(min(max(value.location.x / 56, 0), 1)))
          }
          .onEnded { _ in dragging = false }
      )
    }
    .frame(width: 84, height: 28, alignment: .leading)
    .onHover { hovering = $0 }
    .animation(LockMotion.easeOut(0.12), value: engaged)
    .animation(LockMotion.easeOut(0.12), value: dragging)
    .help(enabled ? "" : "Fixed volume output")
  }
}

/// The podcast speed beside the show name: 1.0x, 1.25x, 1.5x, 2.0x, 0.75x, one step per press.
private struct SpeedCapsule: View {
  @ObservedObject var model: LockCardModel
  let ink: Ink
  @State private var hovering = false

  var body: some View {
    Button { model.cycleSpeed() } label: {
      Text(model.speedLabel)
        .font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundColor(ink.title)
        .id(model.speedLabel)
        .transition(AnyTransition.opacity.combined(with: .offset(y: 3)))
        .frame(minWidth: 38, minHeight: 18)
        .background(Capsule().fill(hovering ? ink.capsuleHover : ink.capsule))
        .animation(LockMotion.easeOut(0.16), value: model.speedLabel)
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .accessibilityLabel("Playback speed \(model.speedLabel)")
  }
}

/// The output picker, which takes the card over: a header with a way back, a row per output with a check on
/// the one in use, a spinner on the one being connected, a caption when there is only one, and a banner with
/// Retry when a switch fails.
private struct OutputPicker: View {
  @ObservedObject var model: LockCardModel
  let ink: Ink

  var body: some View {
    let failedDevice: LockCardModel.OutputDevice? = {
      if case .failed(let id) = model.switchState { return model.outputDevices.first { $0.id == id } }
      return nil
    }()
    let bannerTop = model.cardHeight - 40
    ZStack(alignment: .topLeading) {
      Text("Audio Output")
        .font(.system(size: 12.5, weight: .semibold)).kerning(-0.1).foregroundColor(ink.title)
        .frame(width: LockCardLayout.width, height: 34)
      CardButton(
        size: 24, glyph: "chevron.left", glyphSize: 12, weight: .semibold, tint: ink.iconSecondary, ink: ink,
        nudge: 0, label: "Back"
      ) { model.closeOutputPicker() }
      .offset(x: 12, y: 5)
      Rectangle().fill(ink.hairline).frame(width: LockCardLayout.width, height: 0.5).offset(y: 34)
      ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 4) {
          ForEach(model.outputDevices) { device in
            OutputRow(model: model, device: device, ink: ink) { model.pickOutput(device) }
          }
          if model.outputDevices.count <= 1 {
            Text("No other audio devices found")
              .font(.system(size: 11)).italic().foregroundColor(ink.time)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.leading, 10).padding(.top, 2)
          }
        }
        .padding(.horizontal, 12)
      }
      .frame(width: LockCardLayout.width, height: failedDevice == nil ? model.cardHeight - 46 : bannerTop - 42)
      .offset(y: 38)
      if let device = failedDevice {
        HStack(spacing: 6) {
          Image(systemName: "exclamationmark.circle").font(.system(size: 12)).foregroundColor(ink.warnAccent)
          Text("Couldn't connect to \(device.name)")
            .font(.system(size: 11)).foregroundColor(ink.warnText).lineLimit(1)
          Spacer(minLength: 4)
          Button { model.pickOutput(device) } label: {
            Text("Retry").font(.system(size: 10.5, weight: .semibold)).foregroundColor(ink.warnAccent)
              .frame(width: 44, height: 20)
              .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(ink.warnAccent.opacity(0.22)))
          }
          .buttonStyle(.plain)
        }
        .padding(.leading, 9).padding(.trailing, 4)
        .frame(width: LockCardLayout.width - 24, height: 28)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ink.warnFill))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(ink.warnRim, lineWidth: 0.5))
        .offset(x: 12, y: bannerTop)
        .transition(AnyTransition.opacity.combined(with: .offset(y: 8)))
      }
    }
    .frame(width: LockCardLayout.width, height: model.cardHeight, alignment: .topLeading)
    .animation(LockMotion.easeOut(0.18), value: failedDevice?.id)
  }
}

private struct OutputRow: View {
  @ObservedObject var model: LockCardModel
  let device: LockCardModel.OutputDevice
  let ink: Ink
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    let connecting = model.switchState == .connecting(device.id)
    let busy: Bool = {
      if case .connecting = model.switchState { return true }
      return false
    }()
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: outputSymbol(for: device.output))
          .font(.system(size: 14, weight: .medium))
          .foregroundColor(device.isCurrent ? ink.icon : ink.iconSecondary)
          .frame(width: 20)
        VStack(alignment: .leading, spacing: 0) {
          Text(device.name)
            .font(.system(size: 12.5, weight: device.isCurrent ? .semibold : .regular))
            .foregroundColor(ink.title).lineLimit(1)
          if connecting {
            Text("Connecting…").font(.system(size: 10.5)).foregroundColor(ink.time)
          }
        }
        Spacer(minLength: 0)
        if connecting {
          ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 13, height: 13)
        } else if device.isCurrent {
          Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold))
            .foregroundColor(ink.pickerCheck.opacity(busy ? 0.45 : 1))
        }
      }
      .padding(.horizontal, 10)
      .frame(height: 28)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering && !busy ? ink.hover : Color.clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(busy)
    .onHover { hovering = $0 }
    .accessibilityLabel(device.isCurrent ? "\(device.name), in use" : device.name)
  }
}
