import Foundation

/// Copies a file or folder while reporting how many bytes have landed so
/// far. FileManager.copyItem has no progress callback, so this runs the copy
/// on a worker queue and measures the destination every 0.2s on the calling
/// thread — Foundation only, so it can be compiled and tested on its own.
enum ShelfCopier {
  /// A file's own size, or for a folder the sum of every file inside it —
  /// `attributesOfItem` on a directory alone reports only the entry's own
  /// few-KB metadata size.
  static func recursiveSize(of url: URL, isDirectory: Bool) -> Int64? {
    if !isDirectory {
      return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int64
    }
    guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: [], errorHandler: nil) else {
      return nil
    }
    var total: Int64 = 0
    for case let fileURL as URL in enumerator {
      let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
      total += Int64(size)
    }
    return total
  }

  private final class ErrorBox: @unchecked Sendable {
    var error: Error?
  }

  /// Blocks until the copy finishes, calling [onProgress] with the bytes
  /// copied so far (never more than [totalBytes]) about five times a second.
  /// Throws whatever `copyItem` threw.
  static func copy(from source: URL, to destination: URL, isDirectory: Bool, totalBytes: Int64, onProgress: @escaping (Int64) -> Void) throws {
    let box = ErrorBox()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try FileManager.default.copyItem(at: source, to: destination)
      } catch {
        box.error = error
      }
      group.leave()
    }
    while group.wait(timeout: .now() + 0.2) == .timedOut {
      let copied = recursiveSize(of: destination, isDirectory: isDirectory) ?? 0
      onProgress(min(copied, totalBytes))
    }
    if let error = box.error { throw error }
  }
}

/// Removes the Shelf's cached copies without throwing work away. Dragging from the Shelf into an
/// editor opens the copy itself, so what is saved there exists nowhere else: a copy that is no
/// longer as it was made goes to the Trash, an untouched one is simply deleted.
///
/// What each copy looked like is noted in a small file beside the storage folder, so it still
/// holds after a restart. Anything with no note is treated as changed.
enum ShelfStorage {
  private static let lock = NSLock()
  /// Copies still being written: never handed to anyone, so deleted without a second look.
  private static var inFlight = Set<String>()

  /// Call just before copying to [destination].
  static func beginCopy(to destination: URL) {
    // Something already there is not this copy, and must not be treated as half-written.
    guard !FileManager.default.fileExists(atPath: destination.path) else { return }
    lock.lock()
    defer { lock.unlock() }
    inFlight.insert(destination.lastPathComponent)
  }

  /// The copy is complete: note what it looks like.
  static func finishCopy(to destination: URL) {
    let print = fingerprint(of: destination)
    lock.lock()
    defer { lock.unlock() }
    inFlight.remove(destination.lastPathComponent)
    var notes = readNotes(for: destination.deletingLastPathComponent())
    notes[destination.lastPathComponent] = print
    writeNotes(notes, for: destination.deletingLastPathComponent())
  }

  /// The copy failed: whatever got written was never usable.
  static func abandonCopy(to destination: URL) {
    lock.lock()
    defer { lock.unlock() }
    guard inFlight.remove(destination.lastPathComponent) != nil else { return }
    try? FileManager.default.removeItem(at: destination)
  }

  /// Empties [directory]. [moveToTrash] is replaceable so this can be tested without filling the
  /// real Trash; it says whether the move worked.
  static func removeAll(
    in directory: URL,
    moveToTrash: (URL) -> Bool = { (try? FileManager.default.trashItem(at: $0, resultingItemURL: nil)) != nil }
  ) {
    lock.lock()
    defer { lock.unlock() }
    let manager = FileManager.default
    guard let contents = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
    var notes = readNotes(for: directory)
    for url in contents {
      let name = url.lastPathComponent
      if name == ".DS_Store" || inFlight.contains(name) || notes[name] == fingerprint(of: url) {
        try? manager.removeItem(at: url)
      } else if !moveToTrash(url) {
        // No Trash to use: set it aside rather than lose it.
        let aside = directory.deletingLastPathComponent()
          .appendingPathComponent("Shelf-Recovered")
          .appendingPathComponent(UUID().uuidString)
        try? manager.createDirectory(at: aside, withIntermediateDirectories: true)
        try? manager.moveItem(at: url, to: aside.appendingPathComponent(name))
      }
      notes[name] = nil
    }
    writeNotes(notes, for: directory)
  }

  /// The size and modification time of a file, or of everything inside a folder. A folder's own
  /// time is left out: Finder changes it just by opening the folder.
  static func fingerprint(of url: URL) -> [String: String] {
    let manager = FileManager.default
    func line(_ attributes: [FileAttributeKey: Any]) -> String {
      let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
      let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
      return "\(size):\(modified)"
    }
    guard let attributes = try? manager.attributesOfItem(atPath: url.path) else { return [:] }
    guard attributes[.type] as? FileAttributeType == .typeDirectory else { return ["": line(attributes)] }
    var result = ["": "folder"]
    guard let enumerator = manager.enumerator(atPath: url.path) else { return result }
    for case let path as String in enumerator where (path as NSString).lastPathComponent != ".DS_Store" {
      let found = enumerator.fileAttributes ?? [:]
      result[path] = found[.type] as? FileAttributeType == .typeDirectory ? "folder" : line(found)
    }
    return result
  }

  private static func notesURL(for directory: URL) -> URL {
    directory.deletingLastPathComponent().appendingPathComponent(directory.lastPathComponent + ".notes.json")
  }

  private static func readNotes(for directory: URL) -> [String: [String: String]] {
    guard let data = try? Data(contentsOf: notesURL(for: directory)) else { return [:] }
    return (try? JSONDecoder().decode([String: [String: String]].self, from: data)) ?? [:]
  }

  private static func writeNotes(_ notes: [String: [String: String]], for directory: URL) {
    guard let data = try? JSONEncoder().encode(notes) else { return }
    try? data.write(to: notesURL(for: directory), options: .atomic)
  }
}
