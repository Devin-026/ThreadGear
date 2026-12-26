import SwiftUI

struct Row: Decodable, Identifiable {
  let id, title, parent, model, effort, speed, note, project, pid: String
  let interactive, archived, pinned: Bool
  let updated: TimeInterval
  func matches(_ filter: Int, now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
    switch filter {
    case 1, 2: return now - updated <= (filter == 1 ? 7 : 30) * 86400
    case 3: return speed == "Fast"
    case 4: return ["high", "xhigh", "max", "ultra", "persistent"].contains(effort)
    case 5: return !note.isEmpty
    case 6: return pinned
    case 7: return !parent.isEmpty
    default: return true
    }
  }
  func openThread() {
    guard UUID(uuidString: id) != nil, let url = URL(string: "codex://threads/" + id) else {
      return
    }
    NSWorkspace.shared.open(url)
  }
}
struct Model: Decodable, Identifiable {
  let id: String
  let levels: [String]
  let fast: Bool
}
struct Scan {
  let items: [Row], models: [Model], projects: [Row]
  let byID: [String: Row]
  init(items: [Row], models: [Model]) {
    self.items = items
    byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    self.models = models
    projects = Dictionary(grouping: items, by: \.pid).compactMap { $0.value.first }.sorted {
      $0.project.localizedStandardCompare($1.project) == .orderedAscending
    }
  }
}
struct Profile: Codable, Identifiable {
  var id = UUID()
  var name: String
  var model = ""
  var effort = ""
  var speed = ""
  func diff(_ r: Row, _ models: [Model]) -> String {
    if !r.interactive { return tr("跳过后台记录", "Skip background task") }
    if !r.note.isEmpty { return tr("待核实 · ", "Review · ") + r.note }
    let target = model.isEmpty ? r.model : model
    guard let m = models.first(where: { $0.id == target }) else {
      return tr("模型未在缓存中", "Model not cached")
    }
    if !m.levels.contains(effort.isEmpty ? r.effort : effort) {
      return tr("强度不兼容", "Unsupported effort")
    }
    if (speed.isEmpty ? r.speed : speed) == "Fast" && !m.fast {
      return tr("未确认支持 Fast", "Fast unavailable")
    }
    let changes = [(r.model, model), (r.effort, effort), (r.speed, speed)].filter {
      !$0.1.isEmpty && $0.0 != $0.1
    }.map { $0.0 + " → " + $0.1 }
    return changes.isEmpty ? tr("保持原样", "Unchanged") : changes.joined(separator: " · ")
  }
}
@MainActor final class Store: ObservableObject {
  var timer: Timer?
  var candidate = ""
  var lastRetry = Date.distantPast, lastPoll = Date.distantPast
  @Published var guide: Int?
  @Published var editing = false
  @Published var paused = UserDefaults.standard.bool(forKey: "paused") {
    didSet { UserDefaults.standard.set(paused, forKey: "paused") }
  }
  @Published var sync =
    (UserDefaults.standard.data(forKey: "syncState").flatMap {
      try? JSONDecoder().decode(SyncState.self, from: $0)
    }) ?? SyncState()
  {
    didSet { UserDefaults.standard.set(try? JSONEncoder().encode(sync), forKey: "syncState") }
  }
  @Published var shortcut: Shortcut?
  @Published var windows = [Allowance]()
  @Published var checking = false
  @Published var monitor = UserDefaults.standard.bool(forKey: "monitor") {
    didSet { UserDefaults.standard.set(monitor, forKey: "monitor") }
  }
  @Published var quotaNote = ""
  @Published var quotaPlan = ""
  var lastQuota = Date.distantPast
  @Published var scan: Scan?
  @Published var versionBusy = false
  @Published var update = ""
  @Published var english = UserDefaults.standard.string(forKey: "language") == "en" {
    didSet {
      UserDefaults.standard.set(english ? "en" : "zh", forKey: "language")
      if !writing {
        for i in profiles.indices {
          for (a, b) in [("节省额度", "Economy"), ("均衡", "Balanced"), ("深度推理", "Deep reasoning")]
          where [a, b].contains(profiles[i].name) { profiles[i].name = tr(a, b) }
        }
        #if !DEMO
          if !editing || guide != nil { refresh() }
        #endif
      }
    }
  }
  @Published var daily = UserDefaults.standard.bool(forKey: "daily") {
    didSet {
      UserDefaults.standard.set(daily, forKey: "daily")
      dailyCheck()
    }
  }
  @Published var privacy = UserDefaults.standard.bool(forKey: "privacy") {
    didSet { UserDefaults.standard.set(privacy, forKey: "privacy") }
  }
  @Published var identity = Identity()
  @Published var rules =
    (UserDefaults.standard.data(forKey: "rules").flatMap {
      try? JSONDecoder().decode(Rules.self, from: $0)
    }) ?? Rules()
  {
    didSet { UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: "rules") }
  }
  @Published var busy = false
  @Published var writing = false
  @Published var receipts = [Batch]()
  @Published var showResult = false
  @Published var reviewDate: Date?
  @Published var checkingRecords = false
  @Published var reviewFailed = false
  @Published var afterQuit: PendingRetry?
  var reviewStamps = [String: ReviewStamp]()
  @Published var notice = ""
  @Published var error = ""
  @Published var profiles =
    (UserDefaults.standard.data(forKey: "profiles").flatMap {
      try? JSONDecoder().decode([Profile].self, from: $0)
    }) ?? [
      Profile(name: tr("节省额度", "Economy"), effort: "low", speed: "Normal"),
      Profile(name: tr("均衡", "Balanced"), effort: "medium"),
      Profile(name: tr("深度推理", "Deep reasoning"), effort: "high"),
    ]
  func save() { UserDefaults.standard.set(try? JSONEncoder().encode(profiles), forKey: "profiles") }
  func refresh(automatic: Bool = false) {
    guard !busy, !writing else { return }
    let next = Identity.read()
    if !identity.key.isEmpty && identity.key != next.key {
      sync.last = ""
      sync.waiting = [:]
    }
    if next.key != identity.key {
      receipts = []
      reviewStamps = [:]
      afterQuit = nil
      reviewDate = nil
      showResult = false
      notice = ""
      windows = []
      quotaNote = ""
      quotaPlan = ""
      lastQuota = .distantPast
    }
    identity = next
    busy = true
    error = ""
    if !automatic { scan = nil }
    Task {
      defer {
        busy = false
        if automatic, error.isEmpty, let data = scan { synchronize(data) }
      }
      do {
        let key = next.key
        let result = try await Task.detached {
          (try Scan.read(), key.isEmpty ? [] : Batch.history().filter { $0.key == key })
        }.value
        guard Identity.read().key == key else {
          scan = nil
          receipts = []
          afterQuit = nil
          error = tr("账号已变化，请刷新。", "Login changed. Refresh.")
          return
        }
        scan = result.0
        receipts = result.1
        reviewDate = Date()
        reviewFailed = false
        if let b = receipts.first, review(b).attention { showResult = true }
      } catch {
        reviewFailed = true
        self.error = tr("扫描失败，请检查 Codex 目录和数据库版本。", "Check your Codex folder and database version.")
      }
    }
  }
}
#if !TEST
  @main
#endif
struct ThreadGearApp: App {
  @StateObject var store = Store()
  @Environment(\.openWindow) var open
  var body: some Scene {
    Window("ThreadGear", id: "main") {
      Main(s: store).onAppear {
        store.watch()
        if store.scan == nil { store.refresh() }
      }
    }.defaultSize(width: 1180, height: 760)
    MenuBarExtra {
      MenuContent(s: store)
    } label: {
      Image(nsImage: MenuMark.image).accessibilityLabel("ThreadGear")
    }
  }
}
struct Main: View {
  @ObservedObject var s: Store
  @State var scope = 0
  @State var project = ""
  @State var search = ""
  @State var model = ""
  @State var draft = Profile(name: tr("节省额度", "Economy"), effort: "low", speed: "Normal")
  @State var selection = Set<String>()
  @State var preview = false
  @State var confirm = false
  @State var history = false
  @State var editRule = false
  @State var useRule = false
  @State var onlySnapshot = false
  func target(_ r: Row) -> Profile? {
    if onlySnapshot {
      guard let v = s.sync.saved[s.identity.key]?[r.id] else { return nil }
      return Profile(
        name: tr("快照", "Snapshot"), model: v.model, effort: v.effort,
        speed: v.tier == "priority" ? "Fast" : "Normal")
    }
    return useRule ? s.resolve(r) : draft
  }
  func explain(_ r: Row) -> String {
    if s.rules.locked.contains(r.id) { return tr("已锁定", "Locked") }
    if r.archived || !r.parent.isEmpty { return tr("仅查看", "View only") }
    if let v = Values(r), !v.allowed(models) {
      return tr("无法保证恢复原配置", "Original settings unavailable")
    }
    guard let p = target(r) else { return tr("未配置预设", "No preset") }
    return s.presetName(p) + "  ·  " + p.diff(r, models)
  }
  @State var quick = 0
  @State var expanded = Set<String>()
  @State var selectedOnly = false
  var all: [Row] { s.scan?.items ?? [] }
  var ordered: [Row] { all.filter { $0.pinned } + all.filter { !$0.pinned } }
  func select(_ items: [Row], _ enabled: Bool) {
    let ids = items.filter { $0.interactive }.map(\.id)
    if enabled { selection.formUnion(ids) } else { selection.subtract(ids) }
  }
  func checkbox(_ items: [Row]) -> some View {
    let ids = Set(items.filter { $0.interactive }.map(\.id))
    let checked = selection
    let on = ids.isSubset(of: checked) && !ids.isEmpty
    return Button {
      select(items, !on)
    } label: {
      Image(
        systemName: on
          ? "checkmark.square.fill"
          : checked.isDisjoint(with: ids) ? "square" : "minus.square.fill"
      )
      .foregroundStyle(on ? Color.teal : Color.secondary)
    }.buttonStyle(.plain).disabled(ids.isEmpty).accessibilityLabel(
      on ? tr("取消选择", "Deselect") : tr("选择", "Select"))
  }
  var projects: [Row] { s.scan?.projects ?? [] }
  var tree: some View {
    let groups = Dictionary(grouping: filtered, by: \.pid)
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 9) {
        Button(tr("全部项目", "All projects")) {
          selectedOnly = false
          project = ""
        }.buttonStyle(.plain).foregroundColor(
          project.isEmpty ? .teal : .primary)
        ForEach(projects) { r in
          let children = groups[r.pid] ?? []
          HStack(spacing: 6) {
            Button {
              if !expanded.insert(r.pid).inserted { expanded.remove(r.pid) }
            } label: {
              Image(systemName: expanded.contains(r.pid) ? "chevron.down" : "chevron.right").font(
                .caption
              ).frame(width: 12)
            }.buttonStyle(.plain)
            checkbox(children)
            Button {
              selectedOnly = false
              project = r.pid
            } label: {
              Text(s.projectName(r)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain).foregroundColor(project == r.pid ? .teal : .primary)
            Text(String(children.count)).foregroundStyle(.secondary).monospacedDigit()
          }
          if expanded.contains(r.pid) {
            ForEach(children) { c in
              HStack(spacing: 5) {
                checkbox([c])
                Text((c.pinned ? "★ " : "") + s.threadName(c)).lineLimit(1).help(s.threadName(c))
                  .onTapGesture(
                    count: 2
                  ) { c.openThread() }
              }.padding(.leading, 20)
            }
          }
        }
      }
    }.frame(minHeight: 135)
  }
  var models: [Model] { s.scan?.models ?? [] }
  var filtered: [Row] {
    let scope = self.scope
    let quick = self.quick
    let search = self.search
    let model = self.model
    return ordered.filter { r in
      (scope == 3 || (scope == 2 ? !r.interactive : r.interactive && r.archived == (scope == 1)))
        && r.matches(quick) && (model.isEmpty || r.model == model)
        && (search.isEmpty || r.parent.localizedCaseInsensitiveContains(search)
          || r.title.localizedCaseInsensitiveContains(search)
          || r.project.localizedCaseInsensitiveContains(search))
    }
  }
  var rows: [Row] {
    let project = self.project
    return selectedOnly ? chosen : filtered.filter { project.isEmpty || project == $0.pid }
  }
  var chosen: [Row] {
    let ids = selection
    return all.filter { ids.contains($0.id) }
  }
  var body: some View {
    HStack(spacing: 0) {
      sidebar.frame(width: 246).background(.quaternary.opacity(0.35))
      Divider()
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          VStack(alignment: .leading, spacing: 3) {
            Text(tr("对话配置", "Thread settings")).font(.title2.bold())
            Text(
              (s.sync.enabled.contains(s.identity.key) && !s.paused
                ? tr("自动同步", "Auto-sync") : tr("手动模式", "Manual")) + "  ·  " + String(rows.count)
                + tr(" 条记录", " records")
            ).foregroundStyle(.secondary).font(.caption)
          }
          Button(tr("操作记录", "History")) { history = true; s.verifyRecords(force: true, history: true) }.spot(6)
          Button {
            s.guide = 0
          } label: {
            Image(systemName: "questionmark.circle")
          }.help(tr("快速上手", "Quick tour")).accessibilityLabel(tr("快速上手", "Quick tour"))
          if s.writing { ProgressView().controlSize(.small) }
          Spacer()
          Menu {
            Options(s: s)
          } label: {
            Image(systemName: "gearshape")
          }.menuStyle(.borderlessButton).fixedSize()
          Button {
            s.privacy.toggle()
          } label: {
            Image(systemName: s.privacy ? "eye.slash.fill" : "eye")
          }.help(tr("隐私模式", "Privacy mode"))
          Text(s.label).lineLimit(1).font(.callout.monospacedDigit())
          Button(tr("账号规则", "Rules")) { editRule = true }.disabled(
            s.identity.key.isEmpty || s.privacy
          ).spot(5)
          Button {
            s.refresh()
          } label: {
            Image(systemName: "arrow.clockwise")
          }.disabled(s.busy).help(tr("重新扫描", "Refresh"))
        }
        if !s.notice.isEmpty {
          Text(s.notice).foregroundStyle(.secondary).textSelection(.enabled)
        }
        if let b = s.receipts.first, s.showResult, !s.writing, s.scan != nil {
          ResultBar(s: s, batch: b, history: $history)
        }
        VStack(spacing: 10) {
          filters
          HStack {
            Picker(tr("筛选", "Filter"), selection: $quick) {
              ForEach(
                Array(
                  [
                    tr("全部", "All"), tr("7 天", "7 days"), tr("30 天", "30 days"), "Fast",
                    tr("高强度", "High+"), tr("待核实", "Review"), tr("置顶", "Pinned"),
                    tr("有父级", "Children"),
                  ].enumerated()),
                id: \.offset
              ) { i, label in Text(label).tag(i) }
            }.labelsHidden().pickerStyle(.segmented).disabled(selectedOnly)
            Toggle(tr("已选 ", "Selected ") + String(chosen.count), isOn: $selectedOnly).toggleStyle(
              .button)
          }
        }.spot(1)
        Table(rows) {
          TableColumn(tr("选", "Pick")) { r in checkbox([r]) }.width(31)
          TableColumn(tr("锁", "Lock")) { r in
            Button {
              s.lock(r)
            } label: {
              Image(systemName: s.rules.locked.contains(r.id) ? "lock.fill" : "lock.open")
                .foregroundStyle(s.rules.locked.contains(r.id) ? Color.orange : Color.secondary)
            }.buttonStyle(.plain).help(tr("锁定或解除保护", "Lock or unlock"))
          }.width(31)
          TableColumn(tr("线程名称", "Thread")) { r in
            VStack(alignment: .leading) {
              Text((r.pinned ? "★ " : "") + s.threadName(r)).lineLimit(1).help(s.threadName(r))
              if !r.parent.isEmpty {
                Text("↳ " + (s.privacy ? "•••" : r.parent)).font(.caption).foregroundStyle(
                  .secondary
                ).lineLimit(1)
              }
            }
            .contentShape(Rectangle()).onTapGesture(count: 2) { r.openThread() }
          }.width(min: 150, ideal: 210)
          TableColumn(tr("项目", "Project")) { r in Text(s.projectName(r)).lineLimit(1) }.width(
            min: 72, ideal: 95)
          TableColumn(tr("模型", "Model")) { r in
            Text(r.model == "未知" ? tr("未知", "Unknown") : r.model).lineLimit(1)
          }.width(min: 100, ideal: 142)
          TableColumn(tr("强度", "Effort")) { r in
            Text(r.effort == "未知" ? tr("未知", "Unknown") : r.effort)
          }.width(78)
          TableColumn(tr("速度", "Speed")) { r in
            Text(r.speed == "未知" ? tr("未知", "Unknown") : r.speed).foregroundStyle(
              r.speed == "Fast" ? Color.orange : Color.secondary
            ).help(
              r.note)
          }.width(74)
        }.overlay(alignment: .leading) {
          Color.clear.frame(width: 112).spot(2).allowsHitTesting(false)
        }.overlay {
          if s.busy {
            ProgressView(tr("正在读取本地记录…", "Reading local data…"))
          } else if rows.isEmpty {
            Text(s.error.isEmpty ? tr("没有匹配的对话", "No matching threads") : s.error)
          }
        }
        Divider()
        editor.spot(3)
      }.padding(20)
    }.frame(minWidth: 1080, minHeight: 680)
      .tint(Color(red: 0.03, green: 0.45, blue: 0.43))
      .disabled(s.writing || s.guide != nil)
      .allowsHitTesting(s.guide == nil)
      .accessibilityHidden(s.guide != nil)
      .overlayPreferenceValue(TourTarget.self) { targets in
        if let n = s.guide {
          GeometryReader { proxy in
            let area = targets[n].map { proxy[$0] } ?? CGRect(x: 10, y: 10, width: 1, height: 1)
            TourPanel(index: $s.guide, store: s, area: area, size: proxy.size)
          }
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
        if !s.editing { s.verifyRecords(force: true) }
      }
      .onChange(of: preview || editRule || history || s.guide != nil, initial: true) { _, v in
        s.editing = v
      }
      .onDisappear {
        s.guide = nil
        s.editing = false
      }
      .onChange(of: s.english) { _, _ in
        if let p = s.profiles.first(where: { $0.id == draft.id }),
          ["节省额度", "Economy", "均衡", "Balanced", "深度推理", "Deep reasoning"].contains(draft.name)
        { draft.name = p.name }
      }
      .onChange(of: s.privacy) { _, _ in search = "" }
      .onChange(of: s.identity.key) { _, _ in
        selection = []
      }
      .sheet(isPresented: $history) { History(s: s) }
      .onAppear {
        if let p = s.profiles.first { draft = p }
        #if !DEMO
          if !UserDefaults.standard.bool(forKey: "guideSeen1") && s.shortcut == nil { s.guide = 0 }
        #endif
        #if DEMO
          expanded = ["atlas"]
          selection = s.receipts.first.map { Set($0.changes.map(\.id)) } ?? ["a1", "a2", "d1", "b2", "c2"]
        #endif
      }
      .onChange(of: s.busy) { _, busy in if !busy { selection.formIntersection(all.map(\.id)) } }
      .onChange(of: quick) { _, q in if q == 7 { scope = 3 } }
      .sheet(isPresented: $editRule) {
        RuleEditor(
          s: s, rule: s.current, account: s.identity.key, projects: projects,
          automatic: s.sync.enabled.contains(s.identity.key),
          global: s.sync.global.contains(s.identity.key))
      }
      .onChange(of: s.shortcut?.id, initial: true) { _, _ in consume() }
      .sheet(
        isPresented: $preview,
        onDismiss: {
          onlySnapshot = false
        }
      ) { previewView }
      .confirmationDialog(tr("删除本地预设？", "Delete this local preset?"), isPresented: $confirm) {
        Button(tr("删除", "Delete"), role: .destructive) {
          s.rules.remove(draft.id)
          s.profiles.removeAll { $0.id == draft.id }
          s.save()
          draft = s.profiles.first ?? Profile(name: tr("新预设", "New preset"))
        }
      }
  }
  var sidebar: some View {
    var counts = [0, 0, 0, all.count]
    for r in all { counts[r.interactive ? (r.archived ? 1 : 0) : 2] += 1 }
    let totals = counts
    return VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 31, height: 31)
        Text("ThreadGear").font(.system(size: 16, weight: .semibold))
      }
      Text(tr("对话范围", "Threads")).foregroundStyle(.secondary).padding(.top)
      ForEach(0..<4, id: \.self) { i in
        Button {
          scope = i
          selectedOnly = false
        } label: {
          HStack {
            Text(
              [
                tr("未归档", "Active"), tr("已归档", "Archived"), tr("其他记录", "Other records"),
                tr("全部记录", "All records"),
              ][i])
            Spacer()
            Text(String(totals[i])).monospacedDigit()
          }
          .padding(7).background(
            scope == i ? Color.teal.opacity(0.16) : Color.clear,
            in: RoundedRectangle(cornerRadius: 7)
          ).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      Divider()
      Text(tr("项目", "Project")).foregroundStyle(.secondary)
      tree.spot(0)
      Divider()
      HStack {
        Text(tr("本地预设", "Presets")).foregroundStyle(.secondary)
        Spacer()
        Button {
          draft = Profile(name: tr("新预设", "New preset"))
        } label: {
          Image(systemName: "plus")
        }.help(tr("新建预设", "New preset"))
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(s.profiles) { p in
            Button {
              draft = p
            } label: {
              Label(
                s.presetName(p), systemImage: p.id == draft.id ? "checkmark.circle.fill" : "circle"
              )
              .frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
          }
        }
      }
      Text(
        tr(
          "模型与强度来自本地数据库。速度取自最近同 ID 设置记录，可能与运行状态不同。",
          "Last recorded settings may differ from the running session.")
      ).font(.caption).foregroundStyle(.secondary)
    }.padding(16)
  }
  var filters: some View {
    HStack {
      TextField(tr("搜索线程或项目", "Search threads"), text: $search).disabled(s.privacy)
      Picker("", selection: $project) {
        Text(tr("全部项目", "All projects")).tag("")
        ForEach(
          Dictionary(grouping: all, by: { $0.pid }).compactMap { $0.value.first }.sorted {
            $0.project < $1.project
          }
        ) { r in Text(s.projectName(r)).tag(r.pid) }
      }.labelsHidden().frame(width: 155)
      Picker("", selection: $model) {
        Text(tr("全部模型", "All models")).tag("")
        ForEach(Dictionary(grouping: all, by: { $0.model }).sorted { $0.key < $1.key }, id: \.key) {
          k, v in Text(k + " (\(v.count))").tag(k)
        }
      }.labelsHidden().frame(width: 180)
      Button(
        tr(
          "选择当前 \(rows.filter{$0.interactive}.count)", "Select \(rows.filter{$0.interactive}.count)"
        )
      ) { select(rows, true) }
      Button(tr("清空", "Clear")) {
        selection = []
        selectedOnly = false
      }
    }
  }
  var editor: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Group {
          if s.privacy {
            Text(s.presetName(draft))
          } else {
            TextField(tr("预设名称", "Preset name"), text: $draft.name)
          }
        }.frame(width: 155)
        Button(tr("保存预设", "Save preset")) {
          if let i = s.profiles.firstIndex(where: { $0.id == draft.id }) {
            s.profiles[i] = draft
          } else {
            s.profiles.append(draft)
          }
          s.save()
        }.disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button(tr("删除", "Delete")) { confirm = true }.disabled(
          !s.profiles.contains { $0.id == draft.id })
        Spacer()
        Toggle(tr("按账号规则", "Use rules"), isOn: $useRule).disabled(s.identity.key.isEmpty)
        Button(tr("预览 \(chosen.count) 条", "Preview \(chosen.count)")) { preview = true }
          .buttonStyle(.borderedProminent).disabled(
            chosen.isEmpty
          ).spot(4)
      }
      HStack {
        Picker(tr("模型", "Model"), selection: $draft.model) {
          Text(tr("保持原有", "Keep current")).tag("")
          ForEach(models) { Text($0.id).tag($0.id) }
        }
        Picker(tr("强度", "Effort"), selection: $draft.effort) {
          Text(tr("保持原有", "Keep current")).tag("")
          ForEach(
            Array(Set(models.flatMap(\.levels) + ["low", "medium", "high"])).sorted(), id: \.self
          ) { Text($0).tag($0) }
        }
        Picker(tr("速度", "Speed"), selection: $draft.speed) {
          Text(tr("保持原有", "Keep current")).tag("")
          Text("Normal").tag("Normal")
          Text("Fast").tag("Fast")
        }
      }
      Text(
        tr(
          "模型来自本机缓存。保存仅影响 ThreadGear，切换预设会放弃未保存的编辑。",
          "Cached models. Save presets locally before switching to keep your edits.")
      ).font(.caption).foregroundStyle(.secondary)
    }
  }
  var previewView: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(
        (onlySnapshot ? tr("快照", "Snapshot") : useRule ? tr("账号规则", "Rules") : s.presetName(draft))
          + tr(" · 差异预览", " · Preview")
      ).font(.title2.bold())
      Text(
        tr(
          "点击「应用」确认修改。只改配置，跳过锁定、忙碌或已变化的对话。备份含敏感信息，仅保存在本机。",
          "Apply confirms these settings. Locked, busy or changed threads are skipped. Backups contain sensitive data and stay on this device."
        ))
      applyBar
      List(chosen) { r in
        VStack(alignment: .leading) {
          Text(s.threadName(r)).lineLimit(1)
          Text(explain(r)).foregroundStyle(.secondary).textSelection(.enabled)
        }
      }
      HStack {
        Text(
          tr(
            "已选 \(chosen.count) 条 · 待核实 \(chosen.filter{!$0.note.isEmpty}.count) 条",
            "Selected \(chosen.count) · Review \(chosen.filter{!$0.note.isEmpty}.count)"))
        Spacer()
        Button(tr("完成", "Done")) { preview = false }.keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 680, height: 500)
  }
}
