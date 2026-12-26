import Foundation

private final class Event {
  let id: String
  var last: Object?
  var invalid = false
  init(_ id: String) { self.id = id }
  func consume(_ data: Data) {
    let doc = object(data)
    if doc.isEmpty {
      invalid = true
      return
    }
    guard doc["type"] as? String == "event_msg", let p = doc["payload"] as? Object,
      p["type"] as? String == "thread_settings_applied", p["thread_id"] as? String == id
    else { return }
    last = p["thread_settings"] as? Object
  }
  func settings(_ path: String, dir: URL) -> Object? {
    let raw = FileManager.default.fileExists(atPath: path) ? path : path + ".zst"
    let file = URL(fileURLWithPath: raw).resolvingSymlinksInPath().path
    let base = dir.resolvingSymlinksInPath().path
    guard file.hasPrefix(base + "/sessions/") || file.hasPrefix(base + "/archived_sessions/"),
      file.hasSuffix(".jsonl") || file.hasSuffix(".jsonl.zst")
    else {
      invalid = true
      return nil
    }
    let success = readSettings(
      file, file.hasSuffix(".zst") ? 1 : 0, Unmanaged.passUnretained(self).toOpaque()
    ) { ptr, bytes, length in
      guard let ptr, let bytes else { return }
      Unmanaged<Event>.fromOpaque(ptr).takeUnretainedValue().consume(
        Data(bytes: bytes, count: length))
    }
    if success != 1 { invalid = true }
    return invalid ? nil : last
  }
}
extension Scan {
  static func read(_ dir: URL = home, only ids: Set<String>? = nil) throws -> Scan {
    let db = try Database(dir)
    let items = try db.query(
      """
      SELECT id,name,updated_at,is_pinned,cwd,attached_thread_parent_id AS parent,model,
        reasoning_effort AS effort,archived,rollout_path,project_id,
        (preview<>'' AND attached_thread_parent_id IS NULL AND
         source IN ('cli','vscode','{"custom":"atlas"}','{"custom":"chatgpt"}')) AS interactive
      FROM threads ORDER BY updated_at_ms DESC
      """)
    let g = fileObject(dir.appendingPathComponent(".codex-global-state.json"))
    let projects = g["local-projects"] as? [String: Object] ?? [:]
    let assignments = g["thread-project-assignments"] as? [String: Object] ?? [:]
    let standalone = Set(g["projectless-thread-ids"] as? [String] ?? [])
    let pins = Set(g["pinned-thread-ids"] as? [String] ?? [])
    let parents = try db.query(
      "SELECT child_thread_id AS c,parent_thread_id AS p FROM thread_spawn_edges")
    var edges = [String: String]()
    var names = [String: String]()
    for edge in parents { if let id = edge["c"] { edges[id] = edge["p"] } }
    if let data = try? Data(contentsOf: dir.appendingPathComponent("session_index.jsonl")) {
      for line in data.split(separator: 10) {
        let record = object(Data(line))
        if let id = record["id"] as? String { names[id] = record["thread_name"] as? String }
      }
    }
    for row in items {
      guard let id = row["id"] else { continue }
      if let name = row["name"], !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        names[id] = name
      }
      if names[id]?.isEmpty != false { names[id] = tr("未命名 · ", "Untitled · ") + id.suffix(6) }
    }
    var roots = [(String, String)]()
    for (pid, p) in projects {
      for root in p["rootPaths"] as? [String] ?? [] where root.hasPrefix("/") && root != "/" {
        roots.append((URL(fileURLWithPath: root).standardizedFileURL.path, pid))
      }
    }
    roots.sort { $0.0.count > $1.0.count }
    func project(_ id: String, _ parent: String, _ r: [String: String]) -> String {
      if let p = assignments[id]?["projectId"] as? String ?? r["project_id"] { return p }
      if standalone.contains(id) { return "-" }
      if let p = assignments[parent]?["projectId"] as? String { return p }
      let cwd = r["cwd"] ?? ""
      let possible = roots.filter { cwd == $0.0 || cwd.hasPrefix($0.0 + "/") }
      guard let top = possible.first, possible.dropFirst().first?.0 != top.0 else { return "-" }
      return top.1
    }
    var rows = [Row]()
    for r in items {
      guard let id = r["id"] else { continue }
      if let ids, !ids.contains(id) { continue }
      let parent = r["parent"] ?? edges[id] ?? ""
      let pid = project(id, parent, r)
      let event = Event(id)
      let last = autoreleasepool { event.settings(r["rollout_path"] ?? "", dir: dir) }
      let speed =
        ["priority": "Fast", "default": "Normal"][last?["service_tier"] as? String ?? ""] ?? "未知"
      var note = ""
      if event.invalid {
        note = tr("会话不可读或超限", "Session unavailable or too large")
      } else if let last {
        if last["model"] as? String != r["model"]
          || last["reasoning_effort"] as? String != r["effort"]
        {
          note = tr("库与设置记录不一致", "Settings conflict")
        } else if speed == "未知" {
          note = tr("速度未知", "Unknown speed")
        }
      } else {
        note = tr("无同 ID 设置记录", "No matching settings event")
      }
      rows.append(
        Row(
          id: id, title: names[id] ?? tr("未命名", "Untitled"),
          parent: parent.isEmpty ? "" : names[parent] ?? tr("未命名父线程", "Untitled parent"),
          model: r["model"] ?? "未知", effort: r["effort"] ?? "未知", speed: speed, note: note,
          project: projects[pid]?["name"] as? String ?? tr("未匹配项目", "Unassigned"), pid: pid,
          interactive: r["interactive"] == "1",
          archived: r["archived"] == "1", pinned: r["is_pinned"] == "1" || pins.contains(id),
          updated: Double(r["updated_at"] ?? "") ?? 0))
    }
    let cache =
      fileObject(dir.appendingPathComponent("models_cache.json"))["models"] as? [Object] ?? []
    var models = [Model]()
    for m in cache {
      guard let slug = m["slug"] as? String, !models.contains(where: { $0.id == slug }) else {
        continue
      }
      let levels = (m["supported_reasoning_levels"] as? [Object] ?? []).compactMap {
        $0["effort"] as? String
      }
      models.append(
        Model(
          id: slug, levels: levels,
          fast: (m["service_tiers"] as? [Object] ?? []).contains {
            $0["id"] as? String == "priority"
          }))
    }
    return Scan(items: rows, models: models)
  }
}
