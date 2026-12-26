import Darwin
import Foundation

struct Failure: LocalizedError {
  var reason: String
  var errorDescription: String? { reason }
  init(_ message: String) { reason = message }
}
/// One private stdio child. Never attach to, kill, or restart the desktop.
final class Service {
  static var executable: URL? {
    for app in ["ChatGPT", "Codex"] {
      for path in ["codex-cli/CodexCLI.app/Contents/MacOS/codex", "codex"] {
        let file = URL(fileURLWithPath: "/Applications/\(app).app/Contents/Resources/" + path)
        if FileManager.default.isExecutableFile(atPath: file.path) { return file }
      }
    }
    return nil
  }
  let child = Process(), input = Pipe(), output = Pipe()
  var buf = Data(), seq = 0
  init(_ dir: URL) throws {
    guard let file = Self.executable else { throw Failure("Codex executable unavailable") }
    child.executableURL = file
    child.arguments = ["app-server", "--stdio"]
    child.environment = [
      "HOME": dir == home ? NSHomeDirectory() : dir.path, "CODEX_HOME": dir.path,
      "PATH": "/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin", "TMPDIR": NSTemporaryDirectory(),
    ]
    child.currentDirectoryURL = dir
    child.standardInput = input
    child.standardOutput = output
    child.standardError = FileHandle.nullDevice
    try child.run()
    do {
      _ = try call(
        "initialize",
        [
          "clientInfo": ["name": "threadgear", "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.4.0"],
          "capabilities": ["experimentalApi": true],
        ])
      try send(["method": "initialized"])
    } catch {
      close()
      throw error
    }
  }
  func close() {
    try? input.fileHandleForWriting.close()
    for _ in 0..<40 {
      if !child.isRunning { break }
      usleep(50000)
    }
    if child.isRunning { child.terminate() }
    try? output.fileHandleForReading.close()
  }
  deinit { if child.isRunning { close() } }
  private func send(_ obj: Object) throws {
    try input.fileHandleForWriting.write(
      contentsOf: JSONSerialization.data(withJSONObject: obj) + Data([10]))
  }
  func call(_ name: String, _ params: Object = [:]) throws -> Object {
    seq += 1
    try send(["id": seq, "method": name, "params": params])
    let until = Date().addingTimeInterval(25)
    let fd = output.fileHandleForReading.fileDescriptor
    var bytes = [UInt8](repeating: 0, count: 65536)
    while Date() < until {
      if let end = buf.firstIndex(of: 10) {
        let msg = object(Data(buf[..<end]))
        buf.removeSubrange(...end)
        if msg["method"] != nil {
          if let id = msg["id"] {
            try send(["id": id, "error": ["code": -32601, "message": "Unsupported request"]])
          }
          continue
        }
        guard msg["id"] as? Int == seq else { continue }
        if let err = msg["error"] as? Object {
          let reason = (err["message"] as? String ?? "").lowercased()
          if reason.contains("active writer") || reason.contains("already loaded") {
            throw Failure("Busy")
          }
          throw Failure(name + " rejected (" + String(err["code"] as? Int ?? -1) + ")")
        }
        guard let r = msg["result"] as? Object else { throw Failure("Invalid response: " + name) }
        return r
      }
      var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
      if poll(&event, 1, 300) <= 0 { continue }
      let count = Darwin.read(fd, &bytes, 65536)
      guard count > 0, buf.count < 32 * 1024 * 1024 else {
        throw Failure("Service closed or message too large")
      }
      buf.append(contentsOf: bytes.prefix(count))
    }
    throw Failure("Timeout: " + name)
  }
  private(set) var reportedPlan = ""
  func verify(_ id: Identity, dir: URL) throws {
    #if TEST
      if dir != home && id.key == "fixture" { return }
    #endif
    guard !id.key.isEmpty, Identity.read(dir).key == id.key else {
      throw Failure("Account changed or unknown")
    }
    let r = try call("account/read", ["refreshToken": false])
    reportedPlan = (r["account"] as? Object)?["planType"] as? String ?? ""
    guard let user = r["userId"] as? String, digest(Data(user.utf8)) == id.subject else {
      throw Failure("Account mismatch")
    }
  }
  func settings(_ id: String) throws -> Values {
    if id == defaultID { return try defaults().0 }
    let r = try call("thread/resume", ["threadId": id, "excludeTurns": true])
    guard let t = r["thread"] as? Object, t["id"] as? String == id,
      let status = (t["status"] as? Object)?["type"] as? String
    else { throw Failure("Thread status unknown") }
    if status == "active" { throw Failure("Busy") }
    guard status == "idle", let v = Values(r) else { throw Failure("Thread settings unknown") }
    return v
  }
  func capabilities() throws -> [Model] {
    var params: Object = ["limit": 100]
    var models = [Model]()
    for _ in 0..<8 {
      let r = try call("model/list", params)
      for m in r["data"] as? [Object] ?? [] {
        guard let name = m["model"] as? String, m["hidden"] as? Bool != true else { continue }
        let levels = (m["supportedReasoningEfforts"] as? [Object] ?? []).compactMap {
          $0["reasoningEffort"] as? String
        }
        models.append(
          Model(
            id: name, levels: levels,
            fast: (m["serviceTiers"] as? [Object] ?? []).contains {
              $0["id"] as? String == "priority"
            }))
      }
      guard let next = r["nextCursor"] as? String else { break }
      params["cursor"] = next
    }
    return models
  }
}
struct Values: Codable, Equatable {
  var model: String, effort: String, tier: String
  init(_ model: String, _ effort: String, _ tier: String) {
    self.model = model
    self.effort = effort
    self.tier = tier
  }
  init?(_ response: Object) {
    guard let model = response["model"] as? String,
      let effort = response["reasoningEffort"] as? String,
      let tier = response["serviceTier"] as? String, ["priority", "default"].contains(tier)
    else { return nil }
    self.init(model, effort, tier)
  }
  init?(_ r: Row) {
    guard r.note.isEmpty, ["Normal", "Fast"].contains(r.speed), r.interactive, !r.archived,
      r.parent.isEmpty
    else { return nil }
    self.init(r.model, r.effort, r.speed == "Fast" ? "priority" : "default")
  }
  func applying(_ p: Profile) -> Values {
    Values(
      p.model.isEmpty ? model : p.model, p.effort.isEmpty ? effort : p.effort,
      p.speed.isEmpty ? tier : p.speed == "Normal" ? "default" : "priority")
  }
  func allowed(_ models: [Model]) -> Bool {
    models.contains {
      $0.id == model && $0.levels.contains(effort)
        && (tier == "default" || (tier == "priority" && $0.fast))
    }
  }
  func changes(from before: Values) -> [String: String] {
    var args = [String: String]()
    if model != before.model { args["model"] = model }
    if effort != before.effort { args["effort"] = effort }
    if tier != before.tier { args["serviceTier"] = tier }
    return args
  }
  var summary: String { model + " · " + effort + " · " + (tier == "priority" ? "Fast" : "Normal") }
}
