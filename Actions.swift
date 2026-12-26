import SwiftUI

extension Store {
  func run(_ changes: [Change], defaults: Profile? = nil) {
    guard !busy, !writing, !changes.isEmpty || defaults != nil else { return }
    let allowed = changes.filter { !rules.locked.contains($0.id) }
    guard allowed.count == changes.count else {
      notice = "锁定状态已变化"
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
      Toggle("本次允许写入", isOn: $armed)
      Spacer()
      Button("备份并应用 " + String(pending.count) + " 条") {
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
      Text("备份与操作日志").font(.title2.bold())
      Text("仅恢复配置。已锁定或与操作后配置不一致的线程会跳过。")
      List(Batch.history().filter { $0.key == s.identity.key }) { b in
        DisclosureGroup {
          ForEach(b.changes) { c in
            VStack(alignment: .leading) {
              Text(c.id.suffix(8) + " · " + c.state)
              Text(c.before.summary + " → " + c.after.summary).font(.caption)
            }
          }
        } label: {
          HStack {
            Text(b.date.formatted())
            Text(b.summary)
            Spacer()
            Button("恢复") { selected = b }.disabled(b.undo.isEmpty || s.writing || s.busy)
          }
        }
      }
      HStack {
        Button("在访达中显示") { NSWorkspace.shared.open(Batch.root) }.disabled(
          !FileManager.default.fileExists(atPath: Batch.root.path))
        Spacer()
        Button("完成") { dismiss() }
      }
    }.frame(width: 660, height: 460).padding()
      .alert(
        "恢复此批次的原有配置？",
        isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
        presenting: selected
      ) { batch in
        Button("取消", role: .cancel) {}
        Button("备份并恢复") {
          let undo = batch.undo.filter { !s.rules.locked.contains($0.id) }
          dismiss()
          s.run(undo)
        }
      }
  }
}
