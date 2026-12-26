import SwiftUI

let defaultID = "global-defaults"
extension Service {
  func defaults() throws -> (Values, String) {
    let r = try call("config/read", ["includeLayers": true])
    guard
      let layer = (r["layers"] as? [Object])?.first(where: {
        ($0["name"] as? Object)?["type"] as? String == "user"
      }),
      let conf = layer["config"] as? Object, let version = layer["version"] as? String,
      let m = conf["model"] as? String, let e = conf["model_reasoning_effort"] as? String,
      let tier = conf["service_tier"] as? String, ["priority", "default"].contains(tier)
    else { throw Failure("Global settings incomplete") }
    return (Values(m, e, tier), version)
  }
  func apply(_ change: Change) throws {
    let fields = change.after.changes(from: change.before)
    if change.id == defaultID {
      let (before, version) = try defaults()
      guard before == change.before else { throw Failure("Defaults changed") }
      let edits = fields.map { key, value in
        [
          "keyPath": ["effort": "model_reasoning_effort", "serviceTier": "service_tier"][key]
            ?? key, "value": value, "mergeStrategy": "replace",
        ]
      }
      let response = try call(
        "config/batchWrite", ["edits": edits, "expectedVersion": version, "reloadUserConfig": true])
      guard response["status"] as? String == "ok" else { throw Failure("Defaults overridden") }
    } else {
      var args: Object = fields
      args["threadId"] = change.id
      _ = try call("thread/settings/update", args)
    }
  }
}
struct SyncState: Codable {
  var enabled = Set<String>(), global = Set<String>()
  var saved = [String: [String: Values]]()
  var last = "", known = Set<String>(), waiting = [String: Change]()
  var protectedIDs = Set<String>()
  var attempts: [String: Int]?
  mutating func observe(_ rows: [Row], key: String, locked: Set<String>) {
    guard !key.isEmpty else { return }
    var values = saved[key] ?? [:]
    for r in rows
    where !locked.contains(r.id) && !protectedIDs.contains(r.id) && waiting[r.id] == nil {
      if let v = Values(r) { values[r.id] = v }
    }
    saved[key] = values
  }
  func profile(_ r: Row, key: String, rules: Rules, profiles: [Profile]) -> Profile? {
    if rules.accounts[key]?.restore == true, let v = saved[key]?[r.id] {
      return Profile(
        name: tr("快照", "Snapshot"), model: v.model, effort: v.effort,
        speed: v.tier == "priority" ? "Fast" : "Normal")
    }
    return rules.profile(key, r.pid, profiles)
  }
  mutating func plan(
    _ rows: [Row], key: String, rules: Rules, profiles: [Profile], models: [Model], retry: Bool
  ) -> [Change] {
    guard enabled.contains(key), !key.isEmpty else { return [] }
    let switched = last != key
    if switched {
      known = []
      waiting = [:]
      protectedIDs = []
      attempts = [:]
      last = key
    }
    var changes = [Change]()
    for r in rows {
      if rules.locked.contains(r.id) {
        waiting.removeValue(forKey: r.id)
        continue
      }
      guard let v = Values(r) else { continue }
      let first = known.insert(r.id).inserted
      if let old = waiting[r.id] {
        if old.before != v {
          waiting.removeValue(forKey: r.id)
          protectedIDs.insert(r.id)
          continue
        }
        if !retry || (attempts?[r.id] ?? 0) >= 4 { continue }
      } else if !first {
        continue
      }
      guard let p = profile(r, key: key, rules: rules, profiles: profiles) else { continue }
      let after = v.applying(p)
      guard after != v else {
        waiting.removeValue(forKey: r.id)
        continue
      }
      protectedIDs.insert(r.id)
      guard v.allowed(models), after.allowed(models) else { continue }
      changes.append(Change(id: r.id, before: v, after: after))
    }
    return changes
  }
  mutating func completed(_ batch: Batch, retryBusy: Bool = true) {
    guard last == batch.key else { return }
    for c in batch.changes {
      waiting.removeValue(forKey: c.id)
      if c.state == "busy" && retryBusy {
        waiting[c.id] = c
        if attempts == nil { attempts = [:] }
        attempts?[c.id, default: 0] += 1
      }
      if c.state == "verified" {
        protectedIDs.remove(c.id)
        if c.id != defaultID { saved[last, default: [:]][c.id] = c.after }
      }
    }
  }
}
extension Store {
  func watch() {
    dailyCheck()
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.tick() }
    }
  }
  func tick() {
    dailyCheck()
    processPendingRetry()
    guard !writing, !busy, !editing else { return }
    let now = Identity.read()
    if now.key != identity.key {
      receipts = []
      afterQuit = nil
      showResult = false
      notice = ""
    }
    if now.key != candidate {
      candidate = now.key
      return
    }
    guard !now.key.isEmpty else {
      windows = []
      quotaPlan = ""
      quotaNote = ""
      identity = now
      return
    }
    if now.key != identity.key {
      refresh()
      return
    }
    if monitor && Date().timeIntervalSince(lastQuota) > 900 {
      quota()
      return
    }
    if afterQuit == nil { verifyRecords() }
    guard sync.enabled.contains(now.key), !paused, afterQuit == nil else { return }
    let stamp = Date()
    guard stamp.timeIntervalSince(lastPoll) > 55 || sync.last != now.key else { return }
    lastPoll = stamp
    refresh(automatic: true)
  }
  func synchronize(_ data: Scan) {
    let key = identity.key
    guard !paused, !editing, sync.enabled.contains(key), !key.isEmpty, Identity.read().key == key
    else { return }
    let switched = sync.last != key
    let retry = Date().timeIntervalSince(lastRetry) > 900
    if retry { lastRetry = Date() }
    var state = sync
    let list = state.plan(
      data.items, key: key, rules: rules, profiles: profiles, models: data.models, retry: retry)
    if !switched && list.isEmpty { state.observe(data.items, key: key, locked: rules.locked) }
    sync = state
    let p = switched && state.global.contains(key) ? rules.profile(key, "-", profiles) : nil
    if !list.isEmpty || p != nil { run(list, defaults: p, automatic: true) }
  }
  func bind(_ rule: BindingRule, key: String, automatic: Bool, global: Bool) {
    guard key == identity.key, Identity.read().key == key, !key.isEmpty else {
      notice = tr("账号待核实", "Account unknown")
      return
    }
    rules.accounts[key] = rule
    var state = sync
    if state.saved[key] == nil, let rows = scan?.items {
      for r in rows where !rules.locked.contains(r.id) {
        if let v = Values(r) { state.saved[key, default: [:]][r.id] = v }
      }
    }
    if automatic { state.enabled.insert(key) } else { state.enabled.remove(key) }
    if automatic && global { state.global.insert(key) } else { state.global.remove(key) }
    state.last = ""
    state.waiting = [:]
    sync = state
    candidate = ""
    notice =
      automatic
      ? tr("已授权，账号稳定后开始同步", "Sync authorized. Waiting for a stable login.")
      : tr("自动同步已关闭", "Automatic sync off")
  }
}
