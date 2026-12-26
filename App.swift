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
struct Scan: Decodable {
  let items: [Row], account, plan: String, models: [Model]
  static func read() throws -> Scan {
    let p = Process()
    let out = Pipe()
    guard
      let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node"].first(
        where: FileManager.default.isExecutableFile(atPath:))
    else { throw CocoaError(.fileNoSuchFile) }
    p.executableURL = URL(fileURLWithPath: node)
    p.arguments = ["--no-warnings", Bundle.main.path(forResource: "scan", ofType: "cjs")!]
    p.environment = ["HOME": NSHomeDirectory()]
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    try p.run()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
    return try JSONDecoder().decode(Scan.self, from: data)
  }
}
struct Profile: Codable, Identifiable {
  var id = UUID()
  var name: String
  var model = ""
  var effort = ""
  var speed = ""
  func diff(_ r: Row, _ models: [Model]) -> String {
    if !r.interactive { return "跳过后台记录" }
    if !r.note.isEmpty { return "待核实 · " + r.note }
    let target = model.isEmpty ? r.model : model
    guard let m = models.first(where: { $0.id == target }) else { return "模型未在缓存中" }
    if !m.levels.contains(effort.isEmpty ? r.effort : effort) { return "强度不兼容" }
    if (speed.isEmpty ? r.speed : speed) == "Fast" && !m.fast { return "未确认支持 Fast" }
    let changes = [(r.model, model), (r.effort, effort), (r.speed, speed)].filter {
      !$0.1.isEmpty && $0.0 != $0.1
    }.map { $0.0 + " → " + $0.1 }
    return changes.isEmpty ? "保持原样" : changes.joined(separator: " · ")
  }
}
@MainActor final class Store: ObservableObject {
  var timer: Timer?
  var candidate = ""
  var lastRetry = Date.distantPast, lastPoll = Date.distantPast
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
  @Published var notice = ""
  @Published var error = ""
  @Published var profiles =
    (UserDefaults.standard.data(forKey: "profiles").flatMap {
      try? JSONDecoder().decode([Profile].self, from: $0)
    }) ?? [
      Profile(name: "节省额度", effort: "low", speed: "Normal"), Profile(name: "均衡", effort: "medium"),
      Profile(name: "深度推理", effort: "high"),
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
      do { scan = try await Task.detached { try Scan.read() }.value } catch {
        self.error = "扫描失败，请检查 Node 24、Codex 目录和数据库版本。"
      }
    }
  }
}
#if !TEST
  @main
#endif
struct Manager: App {
  @StateObject var store = Store()
  @Environment(\.openWindow) var open
  var body: some Scene {
    Window("Codex Profile Manager", id: "main") {
      Main(s: store).onAppear {
        store.watch()
        if store.scan == nil { store.refresh() }
      }
    }.defaultSize(width: 1160, height: 720)
    MenuBarExtra("Codex Profile Manager", systemImage: "slider.horizontal.3") {
      MenuContent(s: store)
    }
  }
}
struct Main: View {
  @ObservedObject var s: Store
  @State var scope = 0
  @State var project = ""
  @State var search = ""
  @State var model = ""
  @State var draft = Profile(name: "节省额度", effort: "low", speed: "Normal")
  @State var selection = Set<String>()
  @State var preview = false
  @State var confirm = false
  @State var armed = false
  @State var history = false
  @State var editRule = false
  @State var useRule = false
  @State var onlySnapshot = false
  func target(_ r: Row) -> Profile? {
    if onlySnapshot {
      guard let v = s.sync.saved[s.identity.key]?[r.id] else { return nil }
      return Profile(
        name: "快照", model: v.model, effort: v.effort,
        speed: v.tier == "priority" ? "Fast" : "Normal")
    }
    return useRule ? s.resolve(r) : draft
  }
  func explain(_ r: Row) -> String {
    if s.rules.locked.contains(r.id) { return "已锁定" }
    if r.archived || !r.parent.isEmpty { return "仅查看" }
    if let v = Values(r), !v.allowed(models) { return "无法保证恢复原配置" }
    guard let p = target(r) else { return "未配置预设" }
    return p.name + "  ·  " + p.diff(r, models)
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
    let on = ids.isSubset(of: selection) && !ids.isEmpty
    return Button {
      select(items, !on)
    } label: {
      Image(
        systemName: on
          ? "checkmark.square.fill"
          : selection.isDisjoint(with: ids) ? "square" : "minus.square.fill"
      )
      .foregroundStyle(on ? Color.accentColor : Color.secondary)
    }.buttonStyle(.plain).disabled(ids.isEmpty).accessibilityLabel(on ? "取消选择" : "选择")
  }
  var projects: [Row] {
    Dictionary(grouping: all, by: { $0.pid }).compactMap { $0.value.first }.sorted {
      $0.project.localizedStandardCompare($1.project) == .orderedAscending
    }
  }
  var tree: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 9) {
        Button("全部项目") { project = "" }.buttonStyle(.plain).foregroundColor(
          project.isEmpty ? .accentColor : .primary)
        ForEach(projects) { r in
          let children = filtered.filter { $0.pid == r.pid }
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
              project = r.pid
            } label: {
              Text(r.project).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain).foregroundColor(project == r.pid ? .accentColor : .primary)
            Text(String(children.count)).foregroundStyle(.secondary).monospacedDigit()
          }
          if expanded.contains(r.pid) {
            ForEach(children) { c in
              HStack(spacing: 5) {
                checkbox([c])
                Text((c.pinned ? "★ " : "") + c.title).lineLimit(1).help(c.title).onTapGesture(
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
    ordered.filter { r in
      (scope == 3 || (scope == 2 ? !r.interactive : r.interactive && r.archived == (scope == 1)))
        && r.matches(quick) && (model.isEmpty || r.model == model)
        && (search.isEmpty || r.parent.localizedCaseInsensitiveContains(search)
          || r.title.localizedCaseInsensitiveContains(search)
          || r.project.localizedCaseInsensitiveContains(search))
    }
  }
  var rows: [Row] {
    selectedOnly ? chosen : filtered.filter { project.isEmpty || project == $0.pid }
  }
  var chosen: [Row] { all.filter { selection.contains($0.id) } }
  var body: some View {
    HStack(spacing: 0) {
      sidebar.frame(width: 246).background(.quaternary.opacity(0.35))
      Divider()
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Text("对话配置").font(.title2.bold())
          Button("备份记录") { history = true }
          if s.writing { ProgressView().controlSize(.small) }
          Spacer()
          Text(s.label).font(.callout.monospacedDigit())
          Button("账号规则") { editRule = true }.disabled(s.identity.key.isEmpty)
          Button {
            s.refresh()
          } label: {
            Image(systemName: "arrow.clockwise")
          }.disabled(s.busy).help("重新扫描")
        }
        if !s.notice.isEmpty { Text(s.notice).foregroundStyle(.secondary).textSelection(.enabled) }
        filters
        HStack {
          Picker("筛选", selection: $quick) {
            ForEach(
              Array(["全部", "7 天", "30 天", "Fast", "高强度", "待核实", "置顶", "有父级"].enumerated()),
              id: \.offset
            ) { i, label in Text(label).tag(i) }
          }.labelsHidden().pickerStyle(.segmented).disabled(selectedOnly)
          Toggle("已选 " + String(chosen.count), isOn: $selectedOnly).toggleStyle(.button)
        }
        Table(rows) {
          TableColumn("选") { r in checkbox([r]) }.width(24)
          TableColumn("锁") { r in
            Button {
              s.lock(r)
            } label: {
              Image(systemName: s.rules.locked.contains(r.id) ? "lock.fill" : "lock.open")
                .foregroundStyle(s.rules.locked.contains(r.id) ? Color.orange : Color.secondary)
            }.buttonStyle(.plain).help("锁定或解除保护")
          }.width(23)
          TableColumn("线程名称") { r in
            VStack(alignment: .leading) {
              Text((r.pinned ? "★ " : "") + r.title).lineLimit(1).help(r.title)
              if !r.parent.isEmpty {
                Text("↳ " + r.parent).font(.caption).foregroundStyle(.secondary).lineLimit(1)
              }
            }
            .contentShape(Rectangle()).onTapGesture(count: 2) { r.openThread() }
          }.width(min: 175, ideal: 330)
          TableColumn("项目", value: \.project).width(min: 80, ideal: 116)
          TableColumn("模型", value: \.model).width(min: 100, ideal: 154)
          TableColumn("强度", value: \.effort).width(65)
          TableColumn("速度") { r in
            Text(r.speed).foregroundStyle(r.speed == "Fast" ? Color.orange : Color.secondary).help(
              r.note)
          }.width(65)
        }.overlay {
          if s.busy {
            ProgressView("正在读取本地记录…")
          } else if rows.isEmpty {
            Text(s.error.isEmpty ? "没有匹配的对话" : s.error)
          }
        }
        editor
      }.padding(20)
    }.frame(minWidth: 1080, minHeight: 680)
      .disabled(s.writing)
      .onChange(of: preview || editRule || history) { _, v in s.editing = v }
      .onChange(of: s.identity.key) { _, _ in
        selection = []
        armed = false
      }
      .sheet(isPresented: $history) { History(s: s) }
      .onAppear { if let p = s.profiles.first { draft = p } }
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
          armed = false
        }
      ) { previewView }
      .confirmationDialog("删除本地预设？", isPresented: $confirm) {
        Button("删除", role: .destructive) {
          s.rules.remove(draft.id)
          s.profiles.removeAll { $0.id == draft.id }
          s.save()
          draft = s.profiles.first ?? Profile(name: "新预设")
        }
      }
  }
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label("Profile Manager", systemImage: "slider.horizontal.3").font(.headline)
      Text("对话范围").foregroundStyle(.secondary).padding(.top)
      ForEach(0..<4, id: \.self) { i in
        Button {
          scope = i
          selectedOnly = false
        } label: {
          HStack {
            Text(["未归档", "已归档", "其他记录", "全部记录"][i])
            Spacer()
            Text(
              String(
                [
                  all.filter { $0.interactive && !$0.archived }.count,
                  all.filter { $0.interactive && $0.archived }.count,
                  all.filter { !$0.interactive }.count, all.count,
                ][i])
            ).monospacedDigit()
          }
          .padding(7).background(
            scope == i ? Color.accentColor.opacity(0.16) : Color.clear,
            in: RoundedRectangle(cornerRadius: 7)
          ).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      Divider()
      Text("项目").foregroundStyle(.secondary)
      tree
      Divider()
      HStack {
        Text("本地预设").foregroundStyle(.secondary)
        Spacer()
        Button {
          draft = Profile(name: "新预设")
        } label: {
          Image(systemName: "plus")
        }.help("新建预设")
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(s.profiles) { p in
            Button {
              draft = p
            } label: {
              Label(p.name, systemImage: p.id == draft.id ? "checkmark.circle.fill" : "circle")
                .frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
          }
        }
      }
      Text("模型与强度来自本地数据库。速度取自最近同 ID 设置记录，可能与运行状态不同。").font(.caption).foregroundStyle(.secondary)
    }.padding(16)
  }
  var filters: some View {
    HStack {
      TextField("搜索线程或项目", text: $search)
      Picker("", selection: $project) {
        Text("全部项目").tag("")
        ForEach(
          Dictionary(grouping: all, by: { $0.pid }).compactMap { $0.value.first }.sorted {
            $0.project < $1.project
          }
        ) { r in Text(r.project).tag(r.pid) }
      }.labelsHidden().frame(width: 155)
      Picker("", selection: $model) {
        Text("全部模型").tag("")
        ForEach(Dictionary(grouping: all, by: { $0.model }).sorted { $0.key < $1.key }, id: \.key) {
          k, v in Text(k + " (\(v.count))").tag(k)
        }
      }.labelsHidden().frame(width: 180)
      Button("选择当前 \(rows.filter{$0.interactive}.count)") { select(rows, true) }
      Button("清空") {
        selection = []
        selectedOnly = false
      }
    }
  }
  var editor: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        TextField("预设名称", text: $draft.name).frame(width: 170)
        Button("保存预设") {
          if let i = s.profiles.firstIndex(where: { $0.id == draft.id }) {
            s.profiles[i] = draft
          } else {
            s.profiles.append(draft)
          }
          s.save()
        }.disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button("删除") { confirm = true }.disabled(!s.profiles.contains { $0.id == draft.id })
        Spacer()
        Toggle("按账号规则", isOn: $useRule).disabled(s.identity.key.isEmpty)
        Button("预览 \(chosen.count) 条") { preview = true }.buttonStyle(.borderedProminent).disabled(
          chosen.isEmpty)
      }
      HStack {
        Picker("模型", selection: $draft.model) {
          Text("保持原有").tag("")
          ForEach(models) { Text($0.id).tag($0.id) }
        }
        Picker("强度", selection: $draft.effort) {
          Text("保持原有").tag("")
          ForEach(
            Array(Set(models.flatMap(\.levels) + ["low", "medium", "high"])).sorted(), id: \.self
          ) { Text($0).tag($0) }
        }
        Picker("速度", selection: $draft.speed) {
          Text("保持原有").tag("")
          Text("Normal").tag("Normal")
          Text("Fast").tag("Fast")
        }
      }
      Text("模型来自本机缓存。保存仅影响管理器，切换预设会放弃未保存的编辑。").font(.caption).foregroundStyle(.secondary)
    }
  }
  var previewView: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text((onlySnapshot ? "快照" : useRule ? "账号规则" : draft.name) + " · 差异预览").font(.title2.bold())
      Text("仅处理未归档、原值明确且兼容的对话。备份含敏感数据，仅保存在本机。忙碌或冲突时跳过。")
      applyBar.onDisappear { armed = false }
      List(chosen) { r in
        VStack(alignment: .leading) {
          Text(r.title).lineLimit(1)
          Text(explain(r)).foregroundStyle(.secondary).textSelection(.enabled)
        }
      }
      HStack {
        Text("已选 \(chosen.count) 条 · 待核实 \(chosen.filter{!$0.note.isEmpty}.count) 条")
        Spacer()
        Button("完成") { preview = false }.keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 680, height: 500)
  }
}
