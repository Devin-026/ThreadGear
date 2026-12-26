import CryptoKit
import Foundation

// The engine lock covers publication, verification and retention across app instances.
struct DailyBackup {
  private struct Receipt: Codable {
    let format: String, database: String, day: String, checksum: String
  }
  private static let format = "ThreadGear.daily.1"
  private let fm = FileManager.default
  private let base: URL, key: String
  let day: String, cutoff: String
  var directory: URL { base.appendingPathComponent(day, isDirectory: true) }

  init(root: URL, source: URL, now: Date = Date(), zone: TimeZone = .current) {
    key = digest(Data(source.resolvingSymlinksInPath().standardizedFileURL.path.utf8))
    base = root.appendingPathComponent("Daily-" + key, isDirectory: true)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    func stamp(_ date: Date) -> String {
      let c = calendar.dateComponents([.year, .month, .day], from: date)
      return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    day = stamp(now)
    cutoff = stamp(calendar.date(byAdding: .day, value: -6, to: now)!)
  }

  private func kind(_ path: URL) -> FileAttributeType? {
    (try? fm.attributesOfItem(atPath: path.path)[.type]) as? FileAttributeType
  }

  private func checksum(_ url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hash = SHA256()
    while let bytes = try handle.read(upToCount: 1 << 20), !bytes.isEmpty {
      hash.update(data: bytes)
    }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }

  private func receipt(_ folder: URL) -> Receipt? {
    let marker = folder.appendingPathComponent("snapshot.json")
    guard kind(folder) == .typeDirectory, kind(marker) == .typeRegular,
      kind(folder.appendingPathComponent("state_5.sqlite")) == .typeRegular,
      let data = try? Data(contentsOf: marker),
      let r = try? JSONDecoder().decode(Receipt.self, from: data),
      r.format == Self.format, r.database == key, r.day == folder.lastPathComponent
    else { return nil }
    return r
  }

  // Returns true only for a newly published snapshot. Never replace a damaged same-day copy.
  func ensure(_ db: Database) throws -> Bool {
    if kind(base) == nil {
      try fm.createDirectory(at: base, withIntermediateDirectories: false,
        attributes: [.posixPermissions: 0o700])
    }
    guard kind(base) == .typeDirectory else { throw Failure("Invalid backup directory") }
    if kind(directory) != nil {
      guard let r = receipt(directory),
        try checksum(directory.appendingPathComponent("state_5.sqlite")) == r.checksum
      else { throw Failure("Daily backup failed verification") }
      return false
    }
    let pages = try db.query("PRAGMA page_count").first?["page_count"].flatMap(Int64.init)
    let size = try db.query("PRAGMA page_size").first?["page_size"].flatMap(Int64.init)
    let free = try fm.attributesOfFileSystem(forPath: base.path)[.systemFreeSize] as? NSNumber
    guard let pages, let size, let free, free.int64Value > pages * size + (16 << 20)
    else { throw Failure("Insufficient space for backup") }
    let stage = base.appendingPathComponent(".creating-" + UUID().uuidString)
    try fm.createDirectory(at: stage, withIntermediateDirectories: false,
      attributes: [.posixPermissions: 0o700])
    defer { if fm.fileExists(atPath: stage.path) { try? fm.removeItem(at: stage) } }
    let file = stage.appendingPathComponent("state_5.sqlite")
    try db.backup(file)
    // A closed SQLite connection can leave a detached shared-memory index in the staging area.
    let shm = stage.appendingPathComponent("state_5.sqlite-shm")
    if kind(shm) == .typeRegular { try fm.removeItem(at: shm) }
    guard try fm.contentsOfDirectory(atPath: stage.path) == ["state_5.sqlite"]
    else { throw Failure("Incomplete standalone snapshot") }
    let r = Receipt(format: Self.format, database: key, day: day, checksum: try checksum(file))
    try JSONEncoder().encode(r).write(to: stage.appendingPathComponent("snapshot.json"), options: .atomic)
    try fm.moveItem(at: stage, to: directory)
    return true
  }

  // Original per-batch backups, logs, links and unrecognized files never enter this deletion path.
  func prune() throws {
    guard kind(base) == .typeDirectory, receipt(directory) != nil else { return }
    for folder in try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) {
      let name = folder.lastPathComponent
      guard name < cutoff, name.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil,
        receipt(folder) != nil else { continue }
      let files = try fm.contentsOfDirectory(atPath: folder.path)
      guard Set(files) == ["state_5.sqlite", "snapshot.json"] else { continue }
      try fm.removeItem(at: folder.appendingPathComponent("state_5.sqlite"))
      try fm.removeItem(at: folder.appendingPathComponent("snapshot.json"))
      if rmdir(folder.path) != 0 { throw Failure("Could not remove empty backup directory") }
    }
  }
}
