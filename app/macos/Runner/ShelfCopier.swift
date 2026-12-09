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
