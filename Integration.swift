#if TEST
  import Foundation
  import SQLite3
  func integration() throws {
    try verifyResumedSpeed()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
      "ProfileFixture-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let config =
      "model=\"gpt-6.3-astra\"\nmodel_reasoning_effort=\"low\"\nservice_tier=\"default\"\ncli_auth_credentials_store=\"file\"\n"
    try config.write(
      to: dir.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
    let setup = try Service(dir)
    defer { setup.close() }
    let initial = Values("gpt-6.3-astra", "low", "default")
    let target = Values("gpt-6.1-sol", "high", "priority")
    let available = try setup.capabilities()
    guard initial.allowed(available), target.allowed(available) else {
      throw Failure("Need compatible fixture models")
    }
    func makeThread() throws -> String {
      let response = try setup.call("thread/start", ["cwd": dir.path, "ephemeral": false])
      guard let id = (response["thread"] as? Object)?["id"] as? String else {
        throw Failure("No test thread")
      }
      _ = try setup.call(
        "thread/inject_items",
        [
          "threadId": id,
          "items": [
            [
              "type": "message", "role": "user",
              "content": [["type": "input_text", "text": "fixture only"]],
            ]
          ],
        ])
      return id
    }
    let one = try makeThread()
    let two = try makeThread()
    Thread.sleep(forTimeInterval: 0.4)
    let root = dir.appendingPathComponent("history")
    let runner = Engine(dir: dir, root: root, account: Identity(key: "fixture"))
    let first = Change(id: one, before: initial, after: target)
    let second = Change(id: two, before: initial, after: Values(initial.model, "high", "default"))
    let db = try Database(dir)
    guard let meta = try db.metadata(one), let path = meta["rollout_path"] else {
      throw Failure("Fixture missing")
    }
    let file = URL(fileURLWithPath: path)
    let bytes = try Data(contentsOf: file)
    let native = try Scan.read(dir)
    guard native.items.first(where: { $0.id == one })?.speed == "Normal" else {
      throw Failure("Native settings read failed")
    }
    let busy = try runner.execute([first])
    print("occupied", busy.summary, busy.changes[0].state, meta["source"] ?? "")
    let daily = DailyBackup(root: root, source: dir)
    let fm = FileManager.default
    guard busy.changes[0].state == "busy", busy.backupDay == nil,
      !fm.fileExists(atPath: daily.directory.path)
    else { throw Failure("Busy test failed") }
    setup.close()
    let result = try runner.execute([first, second])
    print("apply", result.summary, result.changes.map { $0.state })
    guard result.applied == 2, result.backupDay == daily.day,
      !fm.fileExists(atPath: root.appendingPathComponent(result.id + "/state_5.sqlite").path)
    else { throw Failure("Application or daily backup failed") }
    let updated = try Scan.read(dir)
    guard updated.items.first(where: { $0.id == one })?.speed == "Fast" else {
      throw Failure("Native post-write read failed")
    }
    print("PASS: native scanner")
    let conflict = try runner.execute([first])
    precondition(conflict.applied == 0)
    let back = try runner.execute(result.verifiedUndo)
    print("restore", back.summary)
    guard back.applied == 2, try db.metadata(one) == meta,
      try Data(contentsOf: file).starts(with: bytes), Batch.history(root).count == 4
    else { throw Failure("Restore or log check failed") }
    guard back.backupDay == result.backupDay, try Database(daily.directory).metadata(one) == meta,
      try !daily.ensure(db)
    else { throw Failure("Backup mismatch") }
    var broken = runner
    broken.failAfterFirst = true
    let aborted = try broken.execute([first, second])
    guard aborted.changes.map({ $0.state }) == ["reverted", "planned"], try db.metadata(one) == meta
    else { throw Failure("Fault rollback failed") }
    let defaults = try runner.execute(
      [], defaults: Profile(name: "new", model: target.model, effort: "high", speed: "Fast"))
    guard defaults.applied == 1 else { throw Failure("Global default update: " + defaults.summary) }
    let newServer = try Service(dir)
    let newStart = try newServer.call("thread/start", ["ephemeral": true, "cwd": dir.path])
    guard Values(newStart) == target else { throw Failure("New thread defaults mismatch") }
    newServer.close()
    let restored = try runner.execute(defaults.undo)
    guard restored.applied == 1,
      try String(contentsOf: dir.appendingPathComponent("config.toml"), encoding: .utf8) == config
    else { throw Failure("Defaults restore mismatch") }
    print("PASS: global version check, new thread defaults, full TOML restore")
    print("PASS: compensated after simulated interruption")
    try checkDailyBackups(db, runner: runner, change: first, daily: daily)
    print("PASS: real Codex, busy, update, stale selection, rollback, WAL, history prefix")
  }

  private func checkDailyBackups(_ db: Database, runner: Engine, change: Change, daily: DailyBackup)
    throws
  {
    let fm = FileManager.default
    let root = runner.root
    let logs = Batch.history(root)
    guard logs.count == 7,
      logs.allSatisfy({ log in
        let files = try? fm.contentsOfDirectory(atPath: root.appendingPathComponent(log.id).path)
        return files == ["batch.json"]
      })
    else { throw Failure("Unexpected log contents") }
    let legacy = root.appendingPathComponent(logs[0].id + "/state_5.sqlite")
    try Data("legacy".utf8).write(to: legacy)
    let dbFile = daily.directory.appendingPathComponent("state_5.sqlite")
    let saved = try Data(contentsOf: dbFile)
    var damaged = saved
    damaged[200] ^= 1
    try damaged.write(to: dbFile)
    let blocked = try runner.execute([change])
    guard blocked.result == "backup failed", blocked.applied == 0,
      try db.metadata(change.id)?["model"] == change.before.model,
      try Data(contentsOf: dbFile) == damaged
    else { throw Failure("A damaged snapshot must block writes") }
    try saved.write(to: dbFile)
    let cal = Calendar(identifier: .gregorian)
    let today = Date()
    let unrelated = daily.directory.deletingLastPathComponent().appendingPathComponent("2000-01-01")
    try fm.createDirectory(at: unrelated, withIntermediateDirectories: false)
    try Data("private".utf8).write(to: unrelated.appendingPathComponent("state_5.sqlite"))
    let link = daily.directory.deletingLastPathComponent().appendingPathComponent("2000-01-02")
    try fm.createSymbolicLink(at: link, withDestinationURL: unrelated)
    for offset in 1...8 {
      let future = DailyBackup(
        root: root, source: runner.dir, now: cal.date(byAdding: .day, value: offset, to: today)!)
      guard try future.ensure(db), try !future.ensure(db) else {
        throw Failure("Daily deduplication")
      }
      try future.prune()
      guard fm.fileExists(atPath: daily.directory.path) == (offset < 7) else {
        print(
          "Unexpected snapshot", daily.day, future.day, future.cutoff,
          (try? fm.contentsOfDirectory(atPath: daily.directory.path)) ?? [])
        throw Failure("Day boundary")
      }
    }
    let entries = try fm.contentsOfDirectory(
      at: daily.directory.deletingLastPathComponent(), includingPropertiesForKeys: nil)
    guard
      entries.filter({ fm.fileExists(atPath: $0.appendingPathComponent("snapshot.json").path) })
        .count == 7,
      fm.fileExists(atPath: legacy.path), fm.fileExists(atPath: link.path),
      Batch.history(root).count == logs.count + 1,
      Batch.history(root).contains(where: { $0.verifiedUndo.count == 2 })
    else { throw Failure("Retention must preserve logs and unrelated files") }
    print(
      "PASS: daily WAL snapshot, reuse, damaged backup blocks writes, 7-day rollover, logs and legacy files"
    )
  }
  // A clean resume inherits the write. A stale desktop can supply its own tier.
  // Reproduce both paths without connecting to the user's account or Desktop.
  private func verifyResumedSpeed() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("TG-speed-" + UUID().uuidString)
    guard tmp.standardizedFileURL != home.standardizedFileURL else { throw Failure("bad home") }
    try fm.createDirectory(
      at: tmp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: tmp) }
    let cfg =
      "model=\"gpt-6.1-sol\"\nmodel_reasoning_effort=\"high\"\nservice_tier=\"priority\"\ncli_auth_credentials_store=\"file\"\n"
    let config = tmp.appendingPathComponent("config.toml")
    try cfg.write(to: config, atomically: true, encoding: .utf8)
    let normal = Values("gpt-6.1-sol", "high", "default")
    let fast = Values("gpt-6.1-sol", "high", "priority")
    let setup = try Service(tmp)
    defer { setup.close() }
    guard fast.allowed(try setup.capabilities()) else { throw Failure("Test model unavailable") }
    var ids = [String]()
    for _ in 0..<2 {
      let ans = try setup.call(
        "thread/start", ["cwd": tmp.path, "ephemeral": false, "serviceTier": "default"])
      guard let id = (ans["thread"] as? Object)?["id"] as? String else {
        throw Failure("No fixture ID")
      }
      _ = try setup.call(
        "thread/inject_items",
        [
          "threadId": id,
          "items": [
            [
              "type": "message", "role": "user",
              "content": [["type": "input_text", "text": "Synthetic speed test only"]],
            ]
          ],
        ])
      guard try setup.settings(id) == normal else { throw Failure("Need normal") }
      ids.append(id)
    }
    Thread.sleep(forTimeInterval: 0.5)
    // In the offline fixture there is no signed-in model cache.
    let cache: [String: Any] = [
      "models": [
        [
          "slug": normal.model,
          "supported_reasoning_levels": [["effort": "high"]], "service_tiers": [["id": "priority"]],
        ]
      ]
    ]
    try JSONSerialization.data(withJSONObject: cache).write(
      to: tmp.appendingPathComponent("models_cache.json"))
    let db = try Database(tmp)
    try db.validate()
    var prefixes = [Data]()
    var files = [URL]()
    for id in ids {
      guard let p = try db.metadata(id)?["rollout_path"] else {
        throw Failure("Missing synthetic fixture")
      }
      guard
        URL(fileURLWithPath: p).resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(
          tmp.resolvingSymlinksInPath().standardizedFileURL.path + "/")
      else { throw Failure("Fixture location") }
      let url = URL(fileURLWithPath: p)
      prefixes.append(try Data(contentsOf: url))
      files.append(url)
    }
    setup.close()
    // Injected test messages have no sidebar preview until a model turn.
    // Set it only inside this generated, isolated TEST database.
    let path = tmp.appendingPathComponent("state_5.sqlite").resolvingSymlinksInPath()
    guard path.deletingLastPathComponent().path == tmp.resolvingSymlinksInPath().path else {
      throw Failure("Not a temporary database")
    }
    var testDB: OpaquePointer?
    guard sqlite3_open_v2(path.path, &testDB, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
      throw Failure("No temporary fixture")
    }
    defer { sqlite3_close(testDB) }
    guard
      sqlite3_exec(
        testDB, "UPDATE threads SET preview='fixture only' WHERE preview=''", nil, nil, nil)
        == SQLITE_OK
    else { throw Failure("Test fixture unavailable") }
    let e = Engine(
      dir: tmp, root: tmp.appendingPathComponent("history"), account: Identity(key: "fixture"))
    let changes = ids.map { Change(id: $0, before: normal, after: fast) }
    let first = try e.execute(changes)
    print("ThreadGear target Normal -> Fast, speed only", first.changes.map { $0.state })
    guard first.applied == 2 else { throw Failure("Failed first apply") }
    func scan(_ expected: [String]) throws {
      let rows = try Scan.read(tmp).items
      let speeds = ids.map { id in rows.first(where: { $0.id == id })?.speed ?? "unknown" }
      guard speeds == expected,
        rows.allSatisfy({ $0.model == normal.model && $0.effort == normal.effort })
      else { throw Failure("Scan mismatch " + speeds.joined(separator: ",")) }
      print("Scan", speeds)
    }
    try scan(["Fast", "Fast"])
    let oldStamp = try ReviewStamp.read(Set(ids), in: tmp)
    let desktop = try Service(tmp)
    defer { desktop.close() }
    let inherited = try desktop.settings(ids[0])
    let overridden = try desktop.call(
      "thread/resume", ["threadId": ids[1], "excludeTurns": true, "serviceTier": "default"])
    print(
      "New client resume, tier omitted:", inherited.summary, "explicit Normal:",
      Values(overridden)?.summary ?? "missing")
    guard inherited == fast, Values(overridden) == normal else {
      throw Failure("Unexpected resume")
    }
    Thread.sleep(forTimeInterval: 0.5)
    try scan(["Fast", "Normal"])
    let newStamp = try ReviewStamp.read(Set(ids), in: tmp)
    guard newStamp[ids[1]] != oldStamp[ids[1]] else { throw Failure("No file change detected") }
    func report(_ batch: Batch, _ locks: Set<String> = []) throws -> BatchReview {
      let data = try Scan.read(tmp, only: Set(ids))
      return BatchReview(
        batch, scan: data, key: "fixture", locked: locks,
        latest: Dictionary(uniqueKeysWithValues: ids.map { ($0, batch.id) }))
    }
    let check = try report(first)
    guard check.matching == 1, check.replaced == 1, check.undoCount == 1,
      check.retry.map(\.id) == [ids[1]], try report(first, [ids[1]]).retry.isEmpty
    else { throw Failure("Follow-up status incorrect") }
    var prior = first
    for _ in 0..<2 {
      let repeatBatch = try e.execute(try report(prior).retry, retryOf: prior.id)
      prior = repeatBatch
      print("Repeat while client holds writer", repeatBatch.changes[0].state)
      guard repeatBatch.applied == 0, repeatBatch.changes[0].state == "busy" else {
        throw Failure("Expected busy")
      }
    }
    desktop.close()
    do {
      _ = try e.execute(check.retry, retryOf: first.id)
      throw Failure("Superseded retry accepted")
    } catch let err as Failure where err.reason.contains("Newer action") {}
    let ok = try e.execute(try report(prior).retry, retryOf: prior.id)
    guard ok.retryOf == prior.id, try report(ok).matching == 1, try report(ok).retry.isEmpty
    else { throw Failure("Incorrect retry log") }
    guard ok.applied == 1 else { throw Failure("Released write") }
    try scan(["Fast", "Fast"])
    guard try String(contentsOf: config, encoding: .utf8) == cfg else {
      throw Failure("Default changed")
    }
    for n in 0..<2 {
      guard try Data(contentsOf: files[n]).starts(with: prefixes[n]) else {
        throw Failure("History changed")
      }
    }
    print(
      "PASS isolated speed regression. Fresh resume vs override, busy twice, release and reapply, original content preserved."
    )
  }
#endif
