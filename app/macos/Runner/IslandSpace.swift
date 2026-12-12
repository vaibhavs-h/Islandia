import Cocoa

/// Keeps the Island on screen while the user swipes between Spaces.
///
/// A normal window — even one that joins all Spaces — belongs to the Space
/// the window server put it in, so during a three-finger swipe between
/// desktops or full-screen apps it slides with that Space (or drops out for
/// the length of the gesture). The window server's own always-on-top
/// overlays avoid this by living in a Space of their own, ranked above every
/// ordinary one, and that Space is never swiped away. There is no public API
/// for it, so this loads the few SkyLight calls it needs at runtime. If any is
/// missing (a future macOS removed it) [attach] returns false and the window
/// simply behaves as it did before.
final class IslandSpace {
  static let shared = IslandSpace()

  private typealias MainConnection = @convention(c) () -> Int32
  private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> Int32
  private typealias SpaceSetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
  private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
  private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
  private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

  private struct Symbols {
    let connection: Int32
    let create: SpaceCreate
    let setLevel: SpaceSetLevel
    let show: ShowSpaces
    let add: AddWindows
    let copySpaces: CopySpaces?
  }

  /// The Island's own space (0 until the first window has been attached).
  private(set) var space: Int32 = 0
  /// A second space for the lock-screen card, at the one level the lock screen leaves visible
  /// (found by experiment: windows in the max-level space above are hidden once it is up).
  private(set) var lockSpace: Int32 = 0
  private var loaded: Symbols?

  /// Moves [window] into the lock-screen space, creating it the first time. True only when the
  /// window server confirms the window is now in it (the add call's own return code is not a
  /// reliable success signal: it returns 3 even when it works).
  @discardableResult
  func attachForLockScreen(_ window: NSWindow) -> Bool {
    guard window.windowNumber > 0, let symbols = load() else { return false }
    if lockSpace == 0 {
      guard let created = makeSpace(flag: 1, level: 400) else { return false }
      lockSpace = created
    }
    _ = add(window, to: lockSpace, symbols)
    return spaces(of: window).contains(lockSpace)
  }

  /// The spaces the window server says [window] is in.
  func spaces(of window: NSWindow) -> [Int32] {
    guard window.windowNumber > 0, let symbols = load(), let copy = symbols.copySpaces else { return [] }
    let result = copy(symbols.connection, 15, [NSNumber(value: window.windowNumber)] as CFArray)?.takeRetainedValue()
    return (result as? [NSNumber])?.map { $0.int32Value } ?? []
  }

  /// Moves [window] into the Island's own Space, creating it the first time.
  @discardableResult
  func attach(_ window: NSWindow) -> Bool {
    guard window.windowNumber > 0, let symbols = load() else { return false }
    if space == 0 {
      guard let created = makeSpace(flag: 1, level: Int32.max) else { return false }
      space = created
    }
    _ = add(window, to: space, symbols)
    return spaces(of: window).contains(space)
  }

  /// A new always-on-top space with the given create flag and absolute level.
  func makeSpace(flag: Int32, level: Int32) -> Int32? {
    guard let symbols = load() else { return nil }
    let created = symbols.create(symbols.connection, flag, nil)
    guard created != 0 else { return nil }
    _ = symbols.setLevel(symbols.connection, created, level)
    _ = symbols.show(symbols.connection, [NSNumber(value: created)] as CFArray)
    return created
  }

  /// Puts [window] into [target] (and takes it out of every other); true once the window server
  /// confirms it is there.
  func attach(_ window: NSWindow, toSpace target: Int32) -> Bool {
    guard window.windowNumber > 0, let symbols = load() else { return false }
    _ = add(window, to: target, symbols)
    return spaces(of: window).contains(target)
  }

  private func add(_ window: NSWindow, to target: Int32, _ symbols: Symbols) -> Int32 {
    let windows = [NSNumber(value: window.windowNumber)] as CFArray
    // 7 is the option mask the system's own overlays use: put the window in
    // this space and take it out of every other one.
    return symbols.add(symbols.connection, target, windows, 7)
  }

  private func load() -> Symbols? {
    if let loaded { return loaded }
    guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
      let mainConnection = dlsym(handle, "SLSMainConnectionID"),
      let create = dlsym(handle, "SLSSpaceCreate"),
      let setLevel = dlsym(handle, "SLSSpaceSetAbsoluteLevel"),
      let show = dlsym(handle, "SLSShowSpaces"),
      let add = dlsym(handle, "SLSSpaceAddWindowsAndRemoveFromSpaces")
    else {
      NSLog("IslandSpace: SkyLight symbols unavailable; window stays in its normal space")
      return nil
    }
    let symbols = Symbols(
      connection: unsafeBitCast(mainConnection, to: MainConnection.self)(),
      create: unsafeBitCast(create, to: SpaceCreate.self),
      setLevel: unsafeBitCast(setLevel, to: SpaceSetLevel.self),
      show: unsafeBitCast(show, to: ShowSpaces.self),
      add: unsafeBitCast(add, to: AddWindows.self),
      copySpaces: dlsym(handle, "SLSCopySpacesForWindows").map { unsafeBitCast($0, to: CopySpaces.self) })
    loaded = symbols
    return symbols
  }
}
