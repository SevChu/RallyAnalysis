import Foundation

// A fresh history for every launch. Never encode entries or their video paths.
@MainActor
final class SessionHistory {
  private(set) var entries: [Entry] = []

  func save(_ entry: Entry) {
    if let i = entries.firstIndex(where: { $0.id == entry.id }) {
      entries[i] = entry
    } else {
      entries.insert(entry, at: 0)
    }
  }

  func remove(_ entry: Entry) { entries.removeAll { $0.id == entry.id } }
  func clear() { entries.removeAll() }
}

// Use job-specific directories. A process killed during export or upload may
// not run its defer. Never touch a live job, a symlink, or an unrelated folder.
struct Scratch {
  static let root = FileManager.default.temporaryDirectory.appending(
    path: "RallyScope-Jobs", directoryHint: .isDirectory)

  static func create(in parent: URL = root) throws -> URL {
    let fm = FileManager.default
    let mode: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
    try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: mode)
    guard try parent.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
      throw Problem(ui("临时目录不可用。", "The temporary folder is unavailable."))
    }
    let job = parent.appending(
      path: "\(getpid())-\(UUID().uuidString)", directoryHint: .isDirectory)
    try fm.createDirectory(at: job, withIntermediateDirectories: false, attributes: mode)
    return job
  }

  static func sweep(in parent: URL = root) {
    let fm = FileManager.default
    let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isDirectoryKey]
    guard let info = try? parent.resourceValues(forKeys: keys),
      info.isSymbolicLink != true, info.isDirectory == true,
      let children = try? fm.contentsOfDirectory(
        at: parent, includingPropertiesForKeys: Array(keys))
    else { return }
    for child in children {
      let parts = child.lastPathComponent.split(
        separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
      guard parts.count == 2, UUID(uuidString: String(parts[1])) != nil,
        let pid = pid_t(parts[0]), pid > 0, String(pid) == parts[0],
        let values = try? child.resourceValues(forKeys: keys),
        values.isDirectory == true, values.isSymbolicLink != true,
        kill(pid, 0) == -1, errno == ESRCH
      else { continue }
      try? fm.removeItem(at: child)
    }
  }
}
