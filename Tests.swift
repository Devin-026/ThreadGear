#if TEST
  import Foundation
  @main struct Tests {
    static func main() throws {
      let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: support) }
      precondition(Batch.historyRoot(in: support).path.hasSuffix("/ThreadGear/History"))
      let legacy = support.appendingPathComponent("Codex Profile Manager/History")
      let batch = Batch(key: "demo", changes: [])
      let folder = legacy.appendingPathComponent(batch.id)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try batch.save(folder)
      let upgraded = Batch.historyRoot(in: support)
      precondition(upgraded.path == legacy.path && Batch.history(upgraded).first?.id == batch.id)
      precondition(
        !FileManager.default.fileExists(atPath: support.appendingPathComponent("ThreadGear").path))
      print("PASS: ThreadGear fresh install and legacy backup discovery")
      var verified = Change(
        id: "test", before: Values("m", "high", "priority"), after: Values("m", "low", "default"))
      verified.state = "verified"
      var busy = verified
      busy.id = "busy"
      busy.state = "busy"
      let partial = Batch(key: "demo", changes: [verified, busy])
      precondition(
        partial.verifiedUndo.count == 1 && partial.verifiedUndo.first?.before == verified.after
          && partial.verifiedUndo.first?.after == verified.before)
      var syncAfterUndo = SyncState()
      syncAfterUndo.last = "demo"
      syncAfterUndo.completed(partial, retryBusy: false)
      precondition(syncAfterUndo.waiting.isEmpty)
      print("PASS: undo includes only verified changes and never queues busy items")
      let a = Row(
        id: "1", title: "A", parent: "Parent", model: "m", effort: "high", speed: "Fast", note: "",
        project: "P", pid: "p", interactive: true, archived: false, pinned: true, updated: 100)
      for q in [0, 1, 2, 3, 4, 6, 7] { precondition(a.matches(q, now: 110)) }
      precondition(!a.matches(5))
      precondition(!a.matches(1, now: 100 + 8 * 86400) && a.matches(2, now: 100 + 8 * 86400))
      precondition(!a.matches(2, now: 100 + 31 * 86400))
      let m = Model(id: "m", levels: ["low", "high"], fast: true)
      let preset = Profile(name: "Test", effort: "low", speed: "Normal")
      precondition(preset.diff(a, [m]).contains("low"))
      var rules = Rules()
      let other = Profile(name: "Other")
      rules.accounts["a"] = BindingRule(fallback: preset.id, projects: ["p": other.id])
      precondition(rules.profile("a", "p", [preset, other])?.id == other.id)
      precondition(rules.profile("b", "p", [preset, other]) == nil)
      rules.remove(other.id)
      precondition(rules.profile("a", "p", [preset])?.id == preset.id)
      print("PASS: account isolation and overrides")
      var pro = a
      pro = Row(
        id: "x", title: "A", parent: "", model: "m", effort: "high", speed: "Fast", note: "",
        project: "P", pid: "p", interactive: true, archived: false, pinned: false, updated: 100)
      let plus = Row(
        id: "x", title: "A", parent: "", model: "m", effort: "low", speed: "Normal", note: "",
        project: "P", pid: "p", interactive: true, archived: false, pinned: false, updated: 100)
      var state = SyncState()
      state.enabled = ["old", "new"]
      rules.accounts["old"] = BindingRule(fallback: preset.id, restore: true)
      rules.accounts["new"] = BindingRule(fallback: preset.id)
      state.observe([pro], key: "old", locked: [])
      let toPlus = state.plan(
        [pro], key: "new", rules: rules, profiles: [preset], models: [m], retry: false)
      precondition(toPlus.count == 1 && toPlus[0].after == Values(plus))
      let toPro = state.plan(
        [plus], key: "old", rules: rules, profiles: [preset], models: [m], retry: false)
      precondition(toPro.count == 1 && toPro[0].after == Values(pro))
      state.observe([plus], key: "old", locked: [])
      precondition(state.saved["old"]?["x"] == Values(pro))
      rules.locked.insert("x")
      precondition(
        state.plan([pro], key: "new", rules: rules, profiles: [preset], models: [m], retry: true)
          .isEmpty)
      precondition(
        state.plan(
          [pro], key: "unbound", rules: rules, profiles: [preset], models: [m], retry: true
        ).isEmpty)
      print("PASS: switch, restore, snapshot protection, locks and unknown accounts")
      let quotas = Allowance.parse([
        "rateLimits": [
          "primary": ["windowDurationMins": 300, "usedPercent": 37],
          "secondary": ["windowDurationMins": 10080, "usedPercent": 105],
        ]
      ])
      precondition(quotas.count == 1 && quotas.first?.left == 63)
      precondition(Allowance.parse([:]).isEmpty)
      print("PASS: rate limit parsing and invalid windows")
      print("PASS: filters, dates and preview")
      var change = Change(
        id: plus.id, before: Values("m", "low", "default"), after: Values("m", "low", "priority"))
      change.state = "verified"
      precondition(change.check(Values("upgraded", "high", "priority")) == .matches)
      precondition(change.check(nil) == .review && change.check(change.before) == .replaced)
      change.state = "busy"
      precondition(change.check(Values("m", "high", "default")) == .conflict)
      precondition(change.check(change.after) == .matches && change.check(change.before) == .busy)
      let logged = Batch(key: "one", changes: [change])
      let sample = Scan(items: [plus], models: [m])
      for key in ["other", ""] {
        precondition(
          BatchReview(logged, scan: sample, key: key, locked: [], latest: [plus.id: logged.id])
            .retry.isEmpty)
      }
      precondition(
        BatchReview(logged, scan: sample, key: "one", locked: [], latest: [:]).retry.isEmpty)
      print("PASS: field-level comparison, account separation and stale retry guards")
      if CommandLine.arguments.contains("--integration") {
        do { try integration() } catch {
          print(error.localizedDescription)
          exit(1)
        }
      }
    }
  }
#endif
