import SwiftUI

extension Store {
  func undo(_ batch: Batch, includeUncertain: Bool = false) {
    guard batch.key == identity.key, !identity.key.isEmpty else { return }
    let plan = (includeUncertain ? batch.undo : batch.verifiedUndo).filter { item in
      guard !rules.locked.contains(item.id) else { return false }
      return item.id == defaultID || scan?.byID[item.id].flatMap(Values.init) == item.before
    }
    guard !plan.isEmpty else {
      notice = tr("没有可撤销的配置", "No eligible settings to undo")
      return
    }
    run(plan, isUndo: true)
  }

  func run(
    _ changes: [Change], defaults: Profile? = nil, isUndo: Bool = false, retryOf: String? = nil,
    automatic: Bool = false
  ) {
    #if DEMO
      return
    #else
      guard !busy, !writing, !changes.isEmpty || defaults != nil else { return }
      let allowed = changes.filter { !rules.locked.contains($0.id) }
      guard allowed.count == changes.count else {
        notice = tr("锁定状态已变化", "Locks changed")
        return
      }
      let client = Engine(account: identity)
      afterQuit = nil
      showResult = false
      reviewStamps = [:]
      notice = tr("正在准备并核对配置…", "Preparing and checking settings…")
      writing = true
      Task {
        do {
          let batch = try await Task.detached {
            try client.execute(allowed, defaults: defaults, retryOf: retryOf, isUndo: isUndo)
          }
          .value
          sync.completed(batch, retryBusy: automatic && !isUndo)
          notice = ""
          showResult = true
        } catch { notice = error.localizedDescription }
        writing = false
        refresh()
        for delay in [4, 12, 22] {
          try? await Task.sleep(for: .seconds(delay))
          if !editing { verifyRecords() }
        }
      }
    #endif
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
      Label(
        tr("每天首次修改自动备份，保留 7 天", "Daily backup before the first change · Kept for 7 days"),
        systemImage: "clock.arrow.circlepath"
      ).font(.callout).foregroundStyle(.secondary)
      Spacer()
      Button(tr("应用 \(pending.count) 条", "Apply \(pending.count)")) {
        let changes = pending
        preview = false
        s.run(changes)
      }.buttonStyle(.borderedProminent).disabled(
        pending.isEmpty || s.identity.key.isEmpty || s.writing || s.busy)
    }
  }
}
struct History: View {
  @ObservedObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var selected: Batch?
  var body: some View {
    VStack(alignment: .leading) {
      Text(tr("操作记录", "History")).font(.title2.bold())
      Text(
        tr(
          "完整备份保留 7 天，操作记录单独保留。撤销只改配置，跳过锁定或已变化的对话。",
          "Daily backups last 7 days. Logs remain available. Undo skips locked or changed threads.")
      )
      HStack {
        CheckTime(s: s)
        Spacer()
        Button(tr("重新核对", "Check again")) { s.verifyRecords(force: true, history: true) }
          .disabled(s.busy || s.writing || s.checkingRecords)
      }
      List(s.receipts) { b in
        let report = s.review(b)
        DisclosureGroup {
          if let day = b.backupDay {
            Text(tr("对应的每日备份 · ", "Daily snapshot · ") + day).font(.caption)
          }
          ForEach(b.changes) { c in
            HistoryItem(s: s, change: c)
          }
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 3) {
              HStack {
                Text(b.date.formatted(date: .abbreviated, time: .standard))
                if b.isUndo == true { Text(tr("撤销", "Undo")) }
                if b.retryOf != nil { Text(tr("重试", "Retry")) }
                Text(b.summary).foregroundStyle(.secondary)
              }
              if !s.reviewFailed && !report.summary.isEmpty {
                Text(report.summary).font(.callout)
                  .foregroundStyle(report.attention ? Color.orange : Color.secondary)
              }
            }
            Spacer()
            if !report.retry.isEmpty && !s.reviewFailed {
              Button(tr("重试 \(report.retry.count) 条", "Retry \(report.retry.count)")) {
                dismiss()
                s.retry(b, expected: report.retry)
              }.buttonStyle(.borderless).disabled(
                s.busy || s.writing || s.checkingRecords || s.afterQuit != nil)
            }
            let review = b.undo.contains(where: { $0.id == defaultID }) || b.undo.count != b.applied
            Button(review ? tr("核对恢复…", "Review…") : tr("撤销", "Undo")) {
              if review {
                selected = b
              } else {
                dismiss()
                s.undo(b)
              }
            }.buttonStyle(.borderless).disabled(
              b.undo.allSatisfy { s.rules.locked.contains($0.id) } || s.writing || s.busy)
          }
        }
      }
      HStack {
        Button(tr("在访达中显示", "Show in Finder")) { NSWorkspace.shared.open(Batch.root) }.disabled(
          !FileManager.default.fileExists(atPath: Batch.root.path))
        Spacer()
        Button(tr("完成", "Done")) { dismiss() }
      }
    }.frame(width: 752, height: 504).padding()
      .alert(
        tr("恢复此批次的原有配置？", "Restore previous settings?"),
        isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
        presenting: selected
      ) { batch in
        Button(tr("取消", "Cancel"), role: .cancel) {}
        Button(tr("确认恢复", "Restore")) {
          dismiss()
          s.undo(batch, includeUncertain: true)
        }
      } message: { batch in
        Text(
          batch.undo.contains(where: { $0.id == defaultID })
            ? tr("本次包含共享默认值，会影响共用配置的账号。", "This includes shared defaults used by other logins.")
            : tr(
              "本批次包含尚未核实的改动，只有当前值匹配时才会恢复。",
              "This batch includes unverified changes. Only matching settings can be restored."))
      }
  }
}
