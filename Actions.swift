import SwiftUI

extension Store {
  func run(_ changes: [Change], defaults: Profile? = nil) {
    guard !busy, !writing, !changes.isEmpty || defaults != nil else { return }
    let allowed = changes.filter { !rules.locked.contains($0.id) }
    guard allowed.count == changes.count else {
      notice = tr("锁定状态已变化", "Locks changed")
      return
    }
    let client = Engine(account: identity)
    writing = true
    Task {
      do {
        let batch = try await Task.detached { try client.execute(allowed, defaults: defaults) }
          .value
        sync.completed(batch)
        notice = batch.summary
      } catch { notice = error.localizedDescription }
      writing = false
      refresh()
    }
  }
}
extension Main {
  var pending: [Change] {
    chosen.compactMap { r in
      guard !s.rules.locked.contains(r.id), let before = Values(r), let p = target(r) else {
        return nil
      }
      let after = before.applying(p)
      guard before != after, after.allowed(models), before.allowed(models) else { return nil }
      return Change(id: r.id, before: before, after: after)
    }
  }
  var applyBar: some View {
    HStack {
      Toggle(tr("本次允许写入", "Allow this batch"), isOn: $armed)
      Spacer()
      Button(tr("备份并应用 ", "Back up and apply ") + String(pending.count) + tr(" 条", "")) {
        let changes = pending
        preview = false
        armed = false
        s.run(changes)
      }.buttonStyle(.borderedProminent).disabled(
        !armed || pending.isEmpty || s.identity.key.isEmpty || s.writing || s.busy)
    }
  }
}
struct History: View {
  @ObservedObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var selected: Batch?
  var body: some View {
    VStack(alignment: .leading) {
      Text(tr("备份与操作日志", "Backups and history")).font(.title2.bold())
      Text(
        tr(
          "仅恢复配置。已锁定或与操作后配置不一致的线程会跳过。",
          "Only settings are restored. Locked or changed threads are skipped."))
      List(Batch.history().filter { $0.key == s.identity.key }) { b in
        DisclosureGroup {
          ForEach(b.changes) { c in
            VStack(alignment: .leading) {
              Text(
                (c.id == defaultID
                  ? "config.toml"
                  : s.privacy
                    ? "•••"
                    : s.scan?.items.first(where: { $0.id == c.id })?.title ?? String(c.id.suffix(8)))
                  + " · " + c.state)
              Text(c.before.summary + " → " + c.after.summary).font(.caption)
            }
          }
        } label: {
          HStack {
            Text(b.date.formatted())
            Text(b.summary)
            Spacer()
            Button(tr("恢复", "Restore")) { selected = b }.disabled(
              b.undo.isEmpty || s.writing || s.busy)
          }
        }
      }
      HStack {
        Button(tr("在访达中显示", "Show in Finder")) { NSWorkspace.shared.open(Batch.root) }.disabled(
          !FileManager.default.fileExists(atPath: Batch.root.path))
        Spacer()
        Button(tr("完成", "Done")) { dismiss() }
      }
    }.frame(width: 660, height: 460).padding()
      .alert(
        tr("恢复此批次的原有配置？", "Restore previous settings?"),
        isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
        presenting: selected
      ) { batch in
        Button(tr("取消", "Cancel"), role: .cancel) {}
        Button(tr("备份并恢复", "Back up and restore")) {
          let undo = batch.undo.filter { !s.rules.locked.contains($0.id) }
          dismiss()
          if undo.isEmpty {
            s.notice = tr("全部受保护，未写入", "All locked. No changes.")
          } else {
            s.run(undo)
          }
        }
      }
  }
}
