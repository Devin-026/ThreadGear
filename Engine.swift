import Foundation

struct Change: Codable, Identifiable {
  var id: String, before: Values, after: Values
  var state = "planned"
  var reverse: Change { Change(id: id, before: after, after: before) }
}
struct Batch: Codable, Identifiable {
  var id = UUID().uuidString, date = Date()
  var key: String, changes: [Change]
  var result = "prepared"
  var backupDay: String?
  var cleanupPending: Bool?
  var retryOf: String?
  var isUndo: Bool?
  var verifiedUndo: [Change] {
    changes.reversed().filter { $0.state == "verified" }.map { $0.reverse }
  }
  var undo: [Change] {
    changes.reversed().filter {
      $0.state == "verified" || $0.state == "uncertain" || $0.state == "sent"
    }.map { $0.reverse }
  }
  var applied: Int { changes.filter { $0.state == "verified" }.count }
  var summary: String {
    let status: String
    switch result {
    case "verified": status = tr("当时已写入", "Written at apply")
    case "skipped items": status = tr("当时写入", "Written at apply")
    case "backup failed": status = tr("备份未通过，未写入", "Backup failed. No changes.")
    default: status = result
    }
    return status + " · " + String(applied) + "/" + String(changes.count)
      + (cleanupPending == true ? tr(" · 清理待重试", " · Cleanup pending") : "")
  }
  // Preserve the existing history, pending recovery logs and writer lock during upgrades.
  static func historyRoot(in support: URL) -> URL {
    let legacy = support.appendingPathComponent("Codex Profile Manager/History")
    let current = support.appendingPathComponent("ThreadGear/History")
    if FileManager.default.fileExists(atPath: current.path) { return current }
    return FileManager.default.fileExists(atPath: legacy.path) ? legacy : current
  }
  static let root = historyRoot(in:
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
  func save(_ dir: URL) throws {
    try JSONEncoder().encode(self).write(
      to: dir.appendingPathComponent("batch.json"), options: .atomic)
  }
  static func history(_ root: URL = Self.root) -> [Self] {
    let folders =
      (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil))
      ?? []
    return folders.compactMap { dir -> Self? in
      guard !dir.lastPathComponent.hasPrefix("Daily-") else { return nil }
      guard let data = try? Data(contentsOf: dir.appendingPathComponent("batch.json")) else {
        return nil
      }
      return try? JSONDecoder().decode(Self.self, from: data)
    }.sorted { $0.date > $1.date }
  }
}
struct Engine {
  var dir = home, root = Batch.root
  let account: Identity
  #if TEST
    var failAfterFirst = false
  #endif
  private func invariant(_ m: [String: String]) -> [String: String] {
    m.filter { !["model", "reasoning_effort"].contains($0.key) }
  }
  func execute(_ input: [Change], defaults: Profile? = nil, retryOf: String? = nil, isUndo: Bool = false) throws -> Batch {
    var requested = input
    guard !requested.isEmpty || defaults != nil, !account.key.isEmpty,
      Set(requested.map { $0.id }).count == requested.count
    else { throw Failure("Invalid selection") }
    let db = try Database(dir)
    try db.validate()
    let fm = FileManager.default
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let lock = open(root.appendingPathComponent("engine.lock").path, O_CREAT | O_RDWR, 0o600)
    guard lock >= 0 else { throw Failure("History unavailable") }
    defer { close(lock) }
    guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure("Another batch is active") }
    // Never replay an old action after a newer batch, including a later undo.
    if let retryOf {
      let history = Batch.history(root)
      let selected = Set(input.map(\.id))
      let data = try Scan.read(dir, only: selected)
      guard defaults == nil, !selected.contains(defaultID),
        let source = history.first(where: { $0.id == retryOf && $0.key == account.key }),
        selected.allSatisfy({ id in history.first { $0.changes.contains { $0.id == id } }?.id == retryOf })
      else { throw Failure("Newer action found. Preview again.") }
      let eligible = BatchReview(source, scan: data, key: account.key, locked: [],
        latest: Dictionary(uniqueKeysWithValues: selected.map { ($0, retryOf) })).retry
      guard input.allSatisfy({ c in eligible.contains {
        $0.id == c.id && $0.before == c.before && $0.after == c.after
      } }) else { throw Failure("Settings changed. Preview again.") }
    }
    var batch = Batch(key: account.key, changes: requested, retryOf: retryOf, isUndo: isUndo)
    let folder = root.appendingPathComponent(batch.id)
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    try batch.save(folder)
    func ensureBackup() throws {
      let daily = DailyBackup(root: root, source: dir)
      do {
        _ = try daily.ensure(db)
        batch.backupDay = daily.day
      } catch { throw Failure("backup failed") }
      do { try daily.prune() } catch { batch.cleanupPending = true }
    }
    var original = [String: [String: String]]()
    var sent = [Int]()
    let server = try Service(dir)
    defer { server.close() }
    do {
      try server.verify(account, dir: dir)
      let models = try server.capabilities()
      if let defaults, let (v, _) = try? server.defaults() {
        let after = v.applying(defaults)
        if v != after {
          let global = Change(id: defaultID, before: v, after: after)
          requested.append(global)
          batch.changes.append(global)
          try batch.save(folder)
        }
      } else if defaults != nil {
        throw Failure("Global defaults unavailable. Disable global sync and retry.")
      }
      for i in requested.indices {
        let c = requested[i]
        if c.id == defaultID {
          guard c.before.allowed(models), c.after.allowed(models),
            try server.settings(c.id) == c.before
          else {
            batch.changes[i].state = "conflict"
            continue
          }
          if batch.backupDay == nil {
            try ensureBackup()
            guard try server.settings(c.id) == c.before else {
              batch.changes[i].state = "conflict"
              continue
            }
          }
          try server.verify(account, dir: dir)
          batch.changes[i].state = "sent"
          try batch.save(folder)
          sent.append(i)
          try server.apply(c)
          guard try server.settings(c.id) == c.after else {
            throw Failure("Default verification failed")
          }
          continue
        }
        guard UUID(uuidString: c.id) != nil, c.before != c.after, c.before.allowed(models),
          c.after.allowed(models),
          let m = try db.metadata(c.id), m["archived"] == "0",
          m["attached_thread_parent_id"] == nil,
          ["cli", "vscode", "{\"custom\":\"chatgpt\"}", "{\"custom\":\"atlas\"}"].contains(
            m["source"] ?? ""),
          m["model"] == c.before.model, m["reasoning_effort"] == c.before.effort
        else {
          batch.changes[i].state = "ineligible"
          continue
        }
        let current: Values
        do { current = try server.settings(c.id) } catch let e as Failure {
          batch.changes[i].state = e.reason == "Busy" ? "busy" : "unavailable"
          continue
        }
        guard current == c.before, try db.metadata(c.id) == m else {
          batch.changes[i].state = "conflict"
          continue
        }
        if batch.backupDay == nil {
          try ensureBackup()
          guard (try? server.settings(c.id)) == c.before, try db.metadata(c.id) == m else {
            batch.changes[i].state = "conflict"
            continue
          }
        }
        try server.verify(account, dir: dir)
        original[c.id] = invariant(m)
        batch.changes[i].state = "sent"
        try batch.save(folder)
        sent.append(i)
        try server.apply(c)
        guard try server.settings(c.id) == c.after else {
          throw Failure("Live verification failed")
        }
        #if TEST
          if failAfterFirst { throw Failure("Simulated interruption") }
        #endif
      }
      server.close()
      if !sent.isEmpty {
        let reader = try Service(dir)
        defer { reader.close() }
        try reader.verify(account, dir: dir)
        for i in sent {
          try reader.verify(account, dir: dir)
          let c = requested[i]
          if c.id == defaultID {
            guard try reader.settings(c.id) == c.after else { throw Failure("Default mismatch") }
            batch.changes[i].state = "verified"
            continue
          }
          guard try reader.settings(c.id) == c.after, let m = try db.metadata(c.id),
            m["model"] == c.after.model, m["reasoning_effort"] == c.after.effort,
            invariant(m) == original[c.id]
          else { throw Failure("Persistence check failed") }
          batch.changes[i].state = "verified"
        }
      }
      batch.result = sent.count == requested.count ? "verified" : "skipped items"
    } catch {
      server.close()
      batch.result = (error as? Failure)?.reason ?? "Failed"
      for i in sent.reversed() {
        let c = requested[i]
        batch.changes[i].state = "uncertain"
        do {
          let rollback = try Service(dir)
          defer { rollback.close() }
          try rollback.verify(account, dir: dir)
          let live = try rollback.settings(c.id)
          if live != c.before {
            guard live == c.after else { continue }
            try rollback.apply(c.reverse)
          }
          rollback.close()
          let check = try Service(dir)
          defer { check.close() }
          if c.id == defaultID, try check.settings(c.id) == c.before {
            batch.changes[i].state = "reverted"
            continue
          }
          if try check.settings(c.id) == c.before, let m = try db.metadata(c.id),
            invariant(m) == original[c.id]
          {
            batch.changes[i].state = "reverted"
          }
        } catch {}
      }
    }
    try batch.save(folder)
    return batch
  }
}
