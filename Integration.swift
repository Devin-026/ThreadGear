#if TEST
  import Foundation
  func integration() throws {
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
    guard busy.changes[0].state == "busy" else { throw Failure("Busy test failed") }
    setup.close()
    let result = try runner.execute([first, second])
    print("apply", result.summary, result.changes.map { $0.state })
    guard result.applied == 2 else { throw Failure("Application failed") }
    let updated = try Scan.read(dir)
    guard updated.items.first(where: { $0.id == one })?.speed == "Fast" else {
      throw Failure("Native post-write read failed")
    }
    print("PASS: native scanner")
    let conflict = try runner.execute([first])
    precondition(conflict.applied == 0)
    let back = try runner.execute(result.undo)
    print("restore", back.summary)
    guard back.applied == 2, try db.metadata(one) == meta,
      try Data(contentsOf: file).starts(with: bytes), Batch.history(root).count == 4
    else { throw Failure("Restore or log check failed") }
    let backup = try Database(root.appendingPathComponent(result.id))
    guard try backup.metadata(one) == meta else { throw Failure("Backup mismatch") }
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
    print("PASS: real Codex, busy, update, stale selection, rollback, WAL, history prefix")
  }
#endif
