import Cocoa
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
  var cardHeight: CGFloat { isCompact ? 130 : 156 }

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
  var artist: Color { tone(0.68, 0.62) }
  var time: Color { tone(0.54, 0.50) }
  var icon: Color { tone(0.95, 0.88) }
  var iconSecondary: Color { tone(0.70, 0.64) }
  var iconDisabled: Color { tone(0.36, 0.34) }
  var track: Color { tone(0.20, 0.14) }
  var fill: Color { tone(0.88, 0.78) }
  var fillPaused: Color { tone(0.48, 0.42) }
  var hover: Color { tone(0.14, 0.09) }
  var pressed: Color { tone(0.22, 0.15) }
  var artStroke: Color { tone(0.16, 0.10) }
  var fallbackFill: Color { tone(0.12, 0.08) }
  var fallbackGlyph: Color { tone(0.55, 0.48) }
  var waveform: Color { tone(0.78, 0.72) }
  var waveformIdle: Color { tone(0.38, 0.34) }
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
  /// y of the control row's top: 110 with the progress bar above it, 84 without.
  private var controlsTop: CGFloat { showsProgress ? 110 : 84 }

  var body: some View {
    ZStack(alignment: .topLeading) {
      artwork
      titleBlock
      waveform.modifier(entrance(.wave, rise: 0)).offset(x: 282.5, y: 22)
      if showsProgress {
        progress.transition(reduceMotion ? .opacity : AnyTransition.opacity.combined(with: .offset(y: -4)))
      }
      controls
      sweep
    }
    .frame(width: 316, height: model.cardHeight, alignment: .topLeading)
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
        .offset(x: 18, y: 18)
        .transition(reduceMotion ? .opacity : AnyTransition.scale(scale: 0.4).combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? LockMotion.easeOut(0.14) : LockMotion.easeOut(0.26).delay(0.04), value: model.artworkVersion)
    .animation(reduceMotion ? LockMotion.easeOut(0.14) : LockMotion.glyphPop, value: model.hideDetails)
    .frame(width: 52, height: 52)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ink.artStroke, lineWidth: 0.5))
    .shadow(color: Color.black.opacity(scheme == .dark ? 0.24 : 0.16), radius: 8, x: 0, y: 3)
    .scaleEffect(model.isPlaying ? 1 : 0.96)
    .opacity(model.isPlaying ? 1 : 0.86)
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
    return ZStack(alignment: .topLeading) {
      ZStack(alignment: .topLeading) {
        FadingText(
          text: title, size: 14, weight: .semibold, kerning: -0.15,
          color: ink.title.opacity(model.isPlaying ? 1 : 0.9), width: 200, fadeFrom: 176
        )
        .id(identity)
        .transition(trackTransition)
      }
      .animation(reduceMotion ? LockMotion.easeOut(0.14) : LockMotion.trackSlide.delay(0.055), value: identity)
      .offset(x: 80, y: 23)
      ZStack(alignment: .topLeading) {
        FadingText(
          text: subtitle, size: 13, weight: .regular, kerning: -0.08, color: ink.artist, width: 220, fadeFrom: 196
        )
        .id(identity)
        .transition(trackTransition)
      }
      .animation(reduceMotion ? LockMotion.easeOut(0.14) : LockMotion.trackSlide.delay(0.08), value: identity)
      .offset(x: 80, y: 43)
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
      bars(heights: [6, 12, 9, 5], color: ink.waveform)
    } else {
      bars(heights: [3, 3, 3, 3], color: ink.waveformIdle)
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
    .frame(width: 17.5, height: 14)
    .animation(reduceMotion ? nil : LockMotion.easeOut(0.22), value: model.isPlaying)
  }

  /// Four bars on a 960 ms ease-in-out loop, each offset in time and capped at its own height.
  private static func liveHeights(at date: Date, scale: Double) -> [CGFloat] {
    let t = date.timeIntervalSinceReferenceDate
    return (0..<4).map { index in
      let phase = ((t - phases[index]) / 0.96).truncatingRemainder(dividingBy: 1)
      let wave = 0.5 - 0.5 * cos(phase * 2 * .pi)
      return CGFloat(3 + (14 - 3) * amplitudes[index] * wave * scale)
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
      CardButton(
        size: 32, glyph: "backward.fill", glyphSize: 16, weight: .semibold, tint: ink.icon, ink: ink, nudge: -2,
        label: "Previous Track"
      ) { model.send(.previous) }
      .offset(x: 84, y: controlsTop + 2)
      CardButton(
        size: 36, glyph: model.isPlaying ? "pause.fill" : "play.fill", glyphSize: 22, weight: .semibold, tint: ink.icon,
        ink: ink, nudge: 0, label: model.isPlaying ? "Pause" : "Play"
      ) { model.send(.toggle) }
      .offset(x: 140, y: controlsTop)
      CardButton(
        size: 32, glyph: "forward.fill", glyphSize: 16, weight: .semibold, tint: ink.icon, ink: ink, nudge: 2,
        label: "Next Track"
      ) { model.send(.next) }
      .offset(x: 200, y: controlsTop + 2)
      OutputGlyph(model: model, ink: ink).offset(x: 268, y: controlsTop + 2)
    }
    .frame(width: 316, height: 156, alignment: .topLeading)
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

/// The progress bar and the two times. It re-reads the clock ten times a second while the track
/// is playing and the display is awake, and does nothing otherwise. (A TimelineView did this
/// before, but inside this card it stopped drawing at all.)
private struct ProgressBlock: View {
  @ObservedObject var model: LockCardModel
  let ink: Ink
  @State private var now = Date()
  private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

  var body: some View {
    let elapsed = model.elapsedNow(at: now)
    let duration = max(model.duration ?? 1, 1)
    ZStack(alignment: .topLeading) {
      Capsule().fill(ink.track).frame(width: 284, height: 5).offset(x: 16, y: 82)
      Capsule().fill(model.isPlaying ? ink.fill : ink.fillPaused)
        .frame(width: max(0, 284 * CGFloat(min(elapsed / duration, 1))), height: 5)
        .offset(x: 16, y: 82)
      Text(LockCardModel.formatted(elapsed))
        .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundColor(ink.time)
        .frame(width: 52, alignment: .leading)
        .offset(x: 16, y: 92)
      Text("-" + LockCardModel.formatted(max(duration - elapsed, 0)))
        .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundColor(ink.time)
        .frame(width: 52, alignment: .trailing)
        .offset(x: 248, y: 92)
    }
    .frame(width: 316, height: 156, alignment: .topLeading)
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

/// The trailing output-device glyph. Status only: it shows where the sound is going and names
/// the device on hover. When the device changes the glyph swaps with a small pop.
private struct OutputGlyph: View {
  @ObservedObject var model: LockCardModel
  let ink: Ink
  @State private var hovering = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let symbol = Self.symbol(for: model.output)
    ZStack {
      Image(systemName: symbol)
        .font(.system(size: 15, weight: .medium))
        .foregroundColor(hovering ? ink.icon : ink.iconSecondary)
        .id(symbol)
        .transition(reduceMotion ? .opacity : AnyTransition.scale(scale: 0.72).combined(with: .opacity))
    }
    .animation(reduceMotion ? LockMotion.easeOut(0.12) : LockMotion.glyphPop, value: symbol)
    .frame(width: 32, height: 32)
    .background(Circle().fill(hovering ? ink.hover : Color.clear))
    .onHover { hovering = $0 }
    .animation(LockMotion.easeOut(0.12), value: hovering)
    .help(model.outputName)
    .accessibilityLabel("Audio Output: \(model.outputName)")
  }

  /// The symbol for the device, falling back to a generic one on a system that lacks the specific glyph.
  static func symbol(for output: LockCardModel.Output) -> String {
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
}
