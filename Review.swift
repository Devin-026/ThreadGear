import SwiftUI

// An immutable write receipt and a later observation answer different questions.
// Never infer the settings of an active turn from its last recorded settings.
enum CurrentResult: Equatable {
  case matches, replaced, busy, conflict, review, other

  var label: String {
    switch self {
    case .matches: return tr("当前记录相符", "Matches now")
    case .replaced: return tr("写入后被覆盖", "Overridden after write")
    case .busy: return tr("占用，未写入", "Busy, not written")
    case .conflict: return tr("配置有变化，请重新预览", "Changed, preview again")
    case .review: return tr("待核实", "Needs review")
    case .other: return tr("未应用", "Not applied")
    }
  }
}

extension Change {
  func check(_ live: Values?) -> CurrentResult {
    guard id != defaultID, let live else { return .review }
    guard state == "busy" || state == "verified" else {
      if state == "conflict" { return .conflict }
      return ["uncertain", "sent", "unavailable", "planned"].contains(state) ? .review : .other
    }
    // A subsequent model upgrade must not invalidate an independent speed change.
    let matches =
      (before.model == after.model || live.model == after.model)
      && (before.effort == after.effort || live.effort == after.effort)
      && (before.tier == after.tier || live.tier == after.tier)
    if matches { return .matches }
    if state == "verified" { return .replaced }
    return live == before ? .busy : .conflict
  }

  var receipt: String {
    switch state {
    case "verified": return tr("当时已写入", "Written")
    case "busy": return tr("当时被占用", "Busy at attempt")
    case "ineligible": return tr("条件不符", "Ineligible")
    case "conflict": return tr("配置冲突", "Conflict")
    case "unavailable": return tr("读取失败", "Unavailable")
    case "reverted": return tr("已回滚", "Rolled back")
    case "planned": return tr("未执行", "Not attempted")
    default: return tr("未核实", "Unverified")
    }
  }
}

struct BatchReview {
  var matching = 0, replaced = 0, busy = 0, check = 0
  var retry = [Change]()
  var undoCount = 0
  var attention: Bool { replaced + busy + check > 0 }

  init(_ batch: Batch, scan: Scan?, key: String, locked: Set<String>, latest: [String: String]) {
    guard !key.isEmpty, batch.key == key else { return }
    for c in batch.changes where c.id != defaultID {
      let live = scan?.byID[c.id].flatMap(Values.init)
      let state = c.check(live)
      switch state {
      case .matches: matching += 1
      case .replaced: replaced += 1
      case .busy: busy += 1
      default: check += 1
      }
      guard !locked.contains(c.id), let live else { continue }
      if c.state == "verified", live == c.after { undoCount += 1 }
      guard latest[c.id] == batch.id, state == .busy || state == .replaced,
        live == c.before, let scan, c.before.allowed(scan.models), c.after.allowed(scan.models)
      else { continue }
      retry.append(Change(id: c.id, before: live, after: c.after))
    }
  }

  var summary: String {
    var parts = [String]()
    if matching > 0 { parts.append(tr("当前相符 \(matching)", "\(matching) match now")) }
    if replaced > 0 { parts.append(tr("被覆盖 \(replaced)", "\(replaced) overridden")) }
    if busy > 0 { parts.append(tr("占用未写 \(busy)", "\(busy) busy, skipped")) }
    if check > 0 { parts.append(tr("需核对 \(check)", "\(check) to review")) }
    return parts.joined(separator: " · ")
  }
}

struct PendingRetry {
  let batch: Batch
  let changes: [Change]
  let deadline: Date
}

// Do not re-read hundreds of session files on a timer. Check file metadata for
// monitored rows and only parse sessions if the stamp changed or a user asks.
struct ReviewStamp: Equatable {
  let updated: String?
  let model: String?
  let effort: String?
  let archived: String?
  let size: UInt64?
  let modified: Date?
  let inode: UInt64?

  static func read(_ ids: Set<String>, in dir: URL) throws -> [String: Self] {
    let db = try Database(dir)
    let root = dir.resolvingSymlinksInPath().path
    var stamps = [String: Self]()
    for id in ids {
      guard
        let r = try db.query(
          "SELECT model,reasoning_effort,archived,updated_at_ms,rollout_path FROM threads WHERE id=?",
          id
        ).first, let path = r["rollout_path"]
      else { continue }
      let file = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
      guard file.hasPrefix(root + "/sessions/") || file.hasPrefix(root + "/archived_sessions/")
      else { continue }
      let fm = FileManager.default
      let a = try? fm.attributesOfItem(atPath: fm.fileExists(atPath: file) ? file : file + ".zst")
      stamps[id] = Self(
        updated: r["updated_at_ms"], model: r["model"], effort: r["reasoning_effort"],
        archived: r["archived"], size: a?[.size] as? UInt64,
        modified: a?[.modificationDate] as? Date,
        inode: a?[.systemFileNumber] as? UInt64)
    }
    return stamps
  }
}

extension Store {
  var latest: [String: String] {
    var ids = [String: String]()
    for batch in receipts {
      for c in batch.changes where ids[c.id] == nil { ids[c.id] = batch.id }
    }
    return ids
  }
  func review(_ batch: Batch) -> BatchReview {
    BatchReview(batch, scan: scan, key: identity.key, locked: rules.locked, latest: latest)
  }
  var desktopOpen: Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").isEmpty
  }
  func retry(_ batch: Batch, expected: [Change]) {
    guard !expected.isEmpty, !writing, !busy, !checkingRecords else { return }
    let current = review(batch).retry
    let safe = expected.filter { c in
      current.contains {
        $0.id == c.id && $0.before == c.before && $0.after == c.after
      }
    }
    guard !identity.key.isEmpty, identity.key == batch.key, Identity.read().key == batch.key,
      safe.count == expected.count
    else {
      notice = tr("账号、锁定或配置已变化，请重新预览。", "Login, locks or settings changed. Preview again.")
      return
    }
    run(safe, isUndo: batch.isUndo == true, retryOf: batch.id)
  }
  func verifyRecords(force: Bool = false, history: Bool = false) {
    #if !DEMO
      guard !checkingRecords, !busy, !writing, !receipts.isEmpty, scan != nil,
        !identity.key.isEmpty
      else { return }
      let key = identity.key
      let ids = Set(
        (history ? receipts : Array(receipts.prefix(1)))
          .flatMap { $0.changes.map(\.id) }.filter { $0 != defaultID })
      guard !ids.isEmpty else { return }
      let previous = reviewStamps
      checkingRecords = true
      Task {
        defer { checkingRecords = false }
        do {
          let output = try await Task.detached(priority: .utility) {
            () -> ([String: ReviewStamp], Scan?) in
            let stamps = try ReviewStamp.read(ids, in: home)
            guard force || stamps != previous else { return (stamps, nil) }
            return (stamps, try Scan.read(home, only: ids))
          }.value
          guard !busy, !writing, let original = scan, key == identity.key,
            key == Identity.read().key
          else {
            return
          }
          reviewStamps = output.0
          if let observed = output.1 {
            var items = original.items.compactMap {
              ids.contains($0.id) ? observed.byID[$0.id] : $0
            }
            items += observed.items.filter { original.byID[$0.id] == nil }
            scan = Scan(items: items, models: observed.models)
            if let b = receipts.first, review(b).attention { showResult = true }
          }
          reviewDate = Date()
          reviewFailed = false
        } catch {
          if key == identity.key {
            reviewFailed = true
            reviewStamps = [:]
          }
        }
      }
    #endif
  }
  func processPendingRetry() {
    guard let pending = afterQuit else { return }
    if pending.deadline < Date() || pending.batch.key != identity.key
      || Identity.read().key != identity.key
    {
      afterQuit = nil
      notice = tr("等待重试已过期或账号有变化，已取消。", "Retry canceled. Login changed or request expired.")
      return
    }
    guard !desktopOpen, !editing, !writing, !busy, !checkingRecords else { return }
    afterQuit = nil
    retry(pending.batch, expected: pending.changes)
  }
}

struct CheckTime: View {
  @ObservedObject var s: Store
  var body: some View {
    HStack(spacing: 5) {
      if s.checkingRecords {
        ProgressView().controlSize(.small)
        Text(tr("核对中…", "Checking…"))
      } else if s.reviewFailed {
        Text(tr("复核失败，请重新扫描", "Check failed. Refresh.")).foregroundStyle(.orange)
      } else if let date = s.reviewDate {
        Text(tr("本机记录", "Local records"))
        Text(date, style: .time)
      }
    }.font(.caption).foregroundStyle(.secondary)
  }
}

struct ResultBar: View {
  @ObservedObject var s: Store
  let batch: Batch
  @Binding var history: Bool
  @State private var confirmWait = false
  var body: some View {
    let r = s.review(batch)
    let n = r.retry.count
    HStack(spacing: 10) {
      Image(systemName: r.attention || s.reviewFailed ? "exclamationmark.triangle" : "clock")
        .foregroundStyle(r.attention || s.reviewFailed ? Color.orange : Color.secondary)
      VStack(alignment: .leading, spacing: 4) {
        if let wait = s.afterQuit {
          Text(
            tr(
              "等待你退出 Codex · 待重试 \(wait.changes.count) 条",
              "Waiting for you to quit Codex · \(wait.changes.count) pending")
          ).fontWeight(.medium)
          Text(
            tr("到期自动取消", "Expires") + " "
              + wait.deadline.formatted(date: .omitted, time: .shortened)
          )
          .font(.caption)
        } else {
          HStack {
            Text((batch.isUndo == true ? tr("撤销 · ", "Undo · ") : "") + batch.summary)
            CheckTime(s: s)
          }
          if !s.reviewFailed {
            Text(r.summary).fontWeight(.medium)
            if r.busy > 0 || r.replaced > 0 {
              Text(
                tr(
                  "等任务结束后再重试。仍被占用时，可先退出 Codex。",
                  "Retry after the task finishes. If still busy, quit Codex first.")
              )
              .font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
      Spacer(minLength: 1)
      if s.afterQuit != nil {
        Button(tr("取消等待", "Cancel wait")) { s.afterQuit = nil }
      } else {
        if n > 0 && !s.reviewFailed {
          Button(tr("重试 \(n) 条", "Retry \(n)")) { s.retry(batch, expected: r.retry) }
            .buttonStyle(.borderedProminent)
            .disabled(s.busy || s.checkingRecords)
          if s.desktopOpen {
            Button(tr("等退出后重试…", "After quit…")) { confirmWait = true }
              .disabled(s.busy || s.checkingRecords)
          }
        }
        if r.undoCount > 0 && batch.isUndo != true && batch.applied == batch.undo.count
          && !batch.changes.contains(where: { $0.id == defaultID }) && !s.reviewFailed
        {
          Button(tr("撤销 \(r.undoCount) 条", "Undo \(r.undoCount)")) { s.undo(batch) }
            .disabled(s.busy || s.checkingRecords)
        }
        Button(tr("详情", "Details")) {
          history = true
          s.verifyRecords(force: true, history: true)
        }
        Button {
          s.showResult = false
        } label: {
          Image(systemName: "xmark")
        }
        .buttonStyle(.plain).help(tr("收起结果", "Dismiss result"))
      }
    }.padding(10).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
      .alert(
        tr("你退出 Codex 后重试 \(n) 条？", "Retry \(n) when you quit Codex?"), isPresented: $confirmWait
      ) {
        Button(tr("取消", "Cancel"), role: .cancel) {}
        Button(tr("等我退出后重试", "Wait for me to quit")) {
          s.afterQuit = PendingRetry(
            batch: batch, changes: r.retry, deadline: Date().addingTimeInterval(900))
        }
      } message: {
        Text(
          tr(
            "ThreadGear 不会关闭 Codex。请在任务结束后自行退出。15 分钟内检测到退出后，仅重试一次。换号、锁定、配置变化或退出 ThreadGear 都会取消。请在重开 Codex 后核对结果。",
            "Finish running tasks and quit Codex yourself. ThreadGear will retry once within 15 minutes. Switching logins, locks, changed settings or quitting ThreadGear cancels the retry. Check again after reopening Codex."
          ))
      }
  }
}

struct HistoryItem: View {
  @ObservedObject var s: Store
  let change: Change
  var body: some View {
    let row = s.scan?.byID[change.id]
    let current = row.flatMap(Values.init)
    let result = change.check(current)
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(
          change.id == defaultID
            ? "config.toml"
            : row.map { s.threadName($0) }
              ?? (s.privacy ? "•••" : String(change.id.suffix(8)))
        ).lineLimit(1)
        Spacer()
        Text(change.receipt).foregroundStyle(.secondary)
        if change.id != defaultID && !s.reviewFailed {
          Text(result.label).foregroundStyle(result == .matches ? Color.teal : Color.orange)
        }
      }
      Text(change.before.summary + " → " + change.after.summary).font(.callout)
      if change.id != defaultID && !s.reviewFailed {
        HStack {
          Text(tr("当前记录 · ", "Recorded now · ") + (current?.summary ?? tr("无法核实", "Unavailable")))
            .foregroundStyle(.secondary)
          Spacer()
          if let row, !s.privacy {
            Button(tr("在 Codex 中打开", "Open in Codex")) { row.openThread() }.buttonStyle(.borderless)
          }
        }.font(.caption)
      }
    }.padding(.vertical, 4)
  }
}
