import SwiftUI

struct Allowance: Identifiable {
  let id: String, minutes: Int, left: Int, reset: Date?
  static func parse(_ r: Object) -> [Self] {
    guard let d = r["rateLimits"] as? Object else { return [] }
    return ["primary", "secondary"].compactMap { k in
      guard let q = d[k] as? Object, let m = q["windowDurationMins"] as? Int, m > 0,
        let used = q["usedPercent"] as? Int, (0...100).contains(used)
      else { return nil }
      return Self(
        id: k, minutes: m, left: 100 - used,
        reset: (q["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:)))
    }
  }
  var label: String {
    let window =
      minutes % 1440 == 0
      ? String(minutes / 1440) + "d"
      : minutes % 60 == 0 ? String(minutes / 60) + "h" : String(minutes) + "m"
    return window + "  ·  " + String(left) + "%"
      + (reset.map { "  ↻ " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
  }
}
struct Shortcut: Identifiable {
  var id = UUID()
  var action: String, preset: Profile?
}
extension Store {
  func quota() {
    guard !writing, !busy, !checking, !identity.key.isEmpty else { return }
    let id = identity
    checking = true
    Task {
      defer { checking = false }
      do {
        let result = try await Task.detached { () -> ([Allowance], String) in
          let client = try Service(home)
          defer { client.close() }
          try client.verify(id, dir: home)
          let data = try client.call("account/rateLimits/read")
          let values = Allowance.parse(data)
          guard !values.isEmpty else { throw Failure("Quota unavailable") }
          return (
            values, (data["rateLimits"] as? Object)?["planType"] as? String ?? client.reportedPlan
          )
        }.value
        guard Identity.read().key == id.key, identity.key == id.key else { return }
        windows = result.0
        quotaPlan = result.1
        quotaNote = Date().formatted(date: .omitted, time: .shortened)
      } catch {
        windows = []
        quotaPlan = ""
        quotaNote = tr("额度不可用", "Quota unavailable")
      }
      lastQuota = Date()
    }
  }
}
struct MenuContent: View {
  @ObservedObject var s: Store
  @Environment(\.openWindow) var open
  func launch(_ action: String = "", _ preset: Profile? = nil) {
    if !action.isEmpty { s.shortcut = Shortcut(action: action, preset: preset) }
    open(id: "main")
    NSApp.activate(ignoringOtherApps: true)
  }
  var body: some View {
    Text(s.label)
    if s.writing {
      Text(tr("正在核对批次…", "Verifying batch…"))
    } else if s.afterQuit != nil {
      Button(tr("取消退出后重试", "Cancel retry after quit")) { s.afterQuit = nil }
    } else if !s.notice.isEmpty {
      Text(s.notice)
    }
    if let b = s.receipts.first, s.showResult, s.scan != nil {
      Text(s.reviewFailed ? tr("复核失败", "Check failed") : s.review(b).summary)
    }
    Text(
      !s.quotaPlan.isEmpty
        ? s.quotaPlan : s.identity.plan.isEmpty ? tr("套餐待核实", "Unknown plan") : s.identity.plan)
    if !s.windows.isEmpty { Text(tr("剩余额度 · ", "Remaining · ") + s.quotaNote) }
    ForEach(s.windows) { q in Text(q.label) }
    if s.windows.isEmpty && !s.quotaNote.isEmpty { Text(s.quotaNote) }
    Button(s.checking ? tr("查询中…", "Checking…") : tr("查询 Codex 额度", "Check Codex quota")) {
      s.quota()
    }.disabled(
      s.identity.key.isEmpty || s.busy || s.checking || s.writing)
    Toggle(tr("每 15 分钟查询额度", "Refresh quota every 15 minutes"), isOn: $s.monitor)
    Divider()
    Group {
      Menu(tr("预览预设", "Preview a preset")) {
        ForEach(s.profiles) { p in Button(s.presetName(p)) { launch("preset", p) } }
      }
      Button(tr("预览关闭所有 Fast", "Preview disabling Fast")) { launch("normal") }
      Button(tr("恢复账号快照…", "Restore account snapshot…")) { launch("snapshot") }.disabled(
        s.sync.saved[s.identity.key]?.isEmpty != false)
      Button(tr("待同步 · ", "Pending · ") + String(s.sync.waiting.count)) { launch("pending") }
        .disabled(
          s.sync.waiting.isEmpty)
    }.disabled(s.writing || s.editing || s.busy || s.scan == nil)
    Toggle(tr("暂停自动同步", "Pause auto-sync"), isOn: $s.paused)
    Divider()
    Button(tr("快速上手", "Quick tour")) { launch("guide") }.disabled(s.editing || s.writing)
    Button(tr("打开 ThreadGear", "Open ThreadGear")) { launch() }
    Button(tr("重新扫描", "Refresh")) { s.refresh() }.disabled(s.busy || s.writing || s.editing)
    Options(s: s).disabled(s.editing || s.writing)
    Button(tr("退出 ThreadGear", "Quit ThreadGear")) { NSApp.terminate(nil) }.keyboardShortcut("q").disabled(s.writing)
  }
}
extension Main {
  func consume() {
    guard let cmd = s.shortcut else { return }
    s.shortcut = nil
    if cmd.action == "guide" {
      s.guide = 0
      return
    }
    useRule = false
    onlySnapshot = false
    var list = all.filter { $0.interactive && !$0.archived && $0.parent.isEmpty }
    switch cmd.action {
    case "preset": if let p = cmd.preset { draft = p }
    case "normal":
      draft = Profile(name: tr("关闭 Fast", "Disable Fast"), speed: "Normal")
      list = list.filter { $0.speed == "Fast" }
    case "pending":
      list = list.filter { s.sync.waiting[$0.id] != nil }
      useRule = true
    case "snapshot":
      onlySnapshot = true
      list = list.filter { s.sync.saved[s.identity.key]?[$0.id] != nil }
    default: return
    }
    selection = Set(list.map(\.id))
    selectedOnly = true
    if !list.isEmpty { preview = true } else { s.notice = tr("没有匹配的对话", "No matching threads") }
  }
}

// A monochrome template keeps the orbit and switch legible in a 16 pt menu bar.
@MainActor enum MenuMark {
  static let image: NSImage = {
    let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.set()
      let ring = NSBezierPath()
      ring.appendArc(withCenter: NSPoint(x: 8.5, y: 9), radius: 7.25, startAngle: 30, endAngle: 330)
      ring.lineWidth = 2
      ring.lineCapStyle = .round
      ring.stroke()
      let core = NSBezierPath()
      core.move(to: NSPoint(x: 5, y: 9))
      core.line(to: NSPoint(x: 8.5, y: 12.5))
      core.line(to: NSPoint(x: 12, y: 9))
      core.line(to: NSPoint(x: 8.5, y: 5.5))
      core.close()
      core.fill()
      NSBezierPath(roundedRect: NSRect(x: 10, y: 8, width: 7.5, height: 2), xRadius: 1, yRadius: 1).fill()
      return true
    }
    icon.isTemplate = true
    icon.accessibilityDescription = "ThreadGear"
    return icon
  }()
}
