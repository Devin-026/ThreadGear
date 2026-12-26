import CryptoKit
import SwiftUI

typealias Object = [String: Any]
func digest(_ bytes: Data) -> String {
  SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
}
func object(_ data: Data) -> Object {
  (try? JSONSerialization.jsonObject(with: data)) as? Object ?? [:]
}
func fileObject(_ url: URL) -> Object { object((try? Data(contentsOf: url)) ?? Data()) }
let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
struct Identity: Equatable {
  var key = "", plan = "", subject = ""
  static func read(_ dir: URL = home) -> Self {
    guard let tokens = fileObject(dir.appendingPathComponent("auth.json"))["tokens"] as? Object
    else { return Self() }
    for field in ["access_token", "id_token"] {
      guard let token = tokens[field] as? String else { continue }
      let parts = token.split(separator: ".")
      guard parts.count == 3 else { continue }
      var s = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(
        of: "_", with: "/")
      while s.count % 4 != 0 { s += "=" }
      guard let data = Data(base64Encoded: s) else { continue }
      let body = object(data)
      guard (body["exp"] as? Double ?? 0) > Date().timeIntervalSince1970 + 30,
        let meta = body["https://api.openai.com/auth"] as? Object,
        let u = meta["chatgpt_user_id"] as? String,
        let a = meta["chatgpt_account_id"] as? String, !u.isEmpty, !a.isEmpty,
        tokens["account_id"] as? String == a
      else { continue }
      let plan = meta["chatgpt_plan_type"] as? String ?? ""
      return Self(
        key: digest(Data((u + "|" + a).utf8)),
        plan: ["free", "pro", "plus", "team", "enterprise", "business", "prolite", "promax", "go"]
          .contains(plan.lowercased()) ? plan : "", subject: digest(Data(u.utf8)))
    }
    return Self()
  }
}
struct BindingRule: Codable {
  var alias = "", fallback: UUID?, projects: [String: UUID] = [:]
  var restore = false
  func preset(_ pid: String) -> UUID? { projects[pid] ?? fallback }
}
struct Rules: Codable {
  var accounts: [String: BindingRule] = [:], locked = Set<String>()
  func profile(_ account: String, _ pid: String, _ profiles: [Profile]) -> Profile? {
    let id = accounts[account]?.preset(pid)
    return profiles.first { $0.id == id }
  }
  mutating func remove(_ id: UUID) {
    for k in Array(accounts.keys) {
      if accounts[k]?.fallback == id { accounts[k]?.fallback = nil }
      let remaining = accounts[k]!.projects.filter { $0.value != id }
      accounts[k]?.projects = remaining
    }
  }
}
extension Store {
  var current: BindingRule { rules.accounts[identity.key] ?? BindingRule() }
  var label: String {
    if privacy { return "••••" }
    if identity.key.isEmpty { return tr("账号待核实", "Account unknown") }
    return (current.alias.isEmpty ? tr("本地账号", "Local account") : current.alias) + " · "
      + identity.key.prefix(6)
  }
  func resolve(_ r: Row) -> Profile? {
    sync.profile(r, key: identity.key, rules: rules, profiles: profiles)
  }
  func lock(_ row: Row) {
    if !rules.locked.insert(row.id).inserted { rules.locked.remove(row.id) }
    if afterQuit?.changes.contains(where: { $0.id == row.id }) == true {
      afterQuit = nil
      notice = tr("锁定状态已变化，已取消等待重试。", "Lock changed. Queued retry canceled.")
    }
  }
}
struct RuleEditor: View {
  @ObservedObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var rule: BindingRule
  let account: String
  let projects: [Row]
  @State var automatic: Bool
  @State var global: Bool
  @State var confirmAuto = false
  func choose(_ label: String, _ selection: Binding<UUID?>, inherit: Bool = false) -> some View {
    Picker(label, selection: selection) {
      Text(inherit ? tr("跟随账号", "Use account rule") : tr("不应用", "No preset")).tag(nil as UUID?)
      ForEach(s.profiles) { p in Text(p.name).tag(Optional(p.id)) }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Text(tr("账号与项目规则", "Account and project rules")).font(.title2.bold())
      Text(
        tr("本机标识 ", "Local ID ") + account.prefix(8) + " · "
          + (!s.quotaPlan.isEmpty
            ? s.quotaPlan : s.identity.plan.isEmpty ? tr("套餐待核实", "Unknown plan") : s.identity.plan)
      )
      TextField(tr("账号别名，例如日常 Plus", "Account label, e.g. Personal Plus"), text: $rule.alias)
      choose(tr("默认预设", "Default preset"), $rule.fallback)
      Toggle(
        tr("优先恢复此账号保存的逐线程配置", "Prefer this account’s saved thread settings"), isOn: $rule.restore)
      Toggle(
        tr("允许本账号换号及新对话自动写入", "Apply automatically on login changes and new threads"),
        isOn: $automatic)
      Toggle(tr("同步全局默认值（影响之后的新对话）", "Also update global defaults for new threads"), isOn: $global)
        .disabled(!automatic)
      Text(
        tr(
          "项目规则优先于默认预设。锁定的对话不参与批量修改。",
          "Project rules override the default. Locked threads are skipped.")
      ).foregroundStyle(.secondary)
      List(projects.filter { $0.pid != "-" }) { r in
        choose(
          r.project, Binding(get: { rule.projects[r.pid] }, set: { rule.projects[r.pid] = $0 }),
          inherit: true)
      }
      HStack {
        Button(tr("取消", "Cancel")) { dismiss() }
        Spacer()
        Button(tr("保存到本机", "Save locally")) {
          if automatic {
            confirmAuto = true
          } else {
            s.bind(rule, key: account, automatic: false, global: false)
            dismiss()
          }
        }.disabled(account.isEmpty || account != s.identity.key).keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 560, height: 620)
      .alert(tr("授权自动写入？", "Allow automatic changes?"), isPresented: $confirmAuto) {
        Button(tr("取消", "Cancel"), role: .cancel) {}
        Button(tr("保存并启用", "Save and enable")) {
          s.bind(rule, key: account, automatic: true, global: global)
          dismiss()
        }
      } message: {
        Text(
          global
            ? tr(
              "将按规则更改未锁定对话，并写入共享 config.toml 默认值。切换到未绑定账号时不自动撤销全局值。",
              "Updates unlocked threads and shared config.toml defaults. Unbound accounts inherit these defaults."
            )
            : tr(
              "将按规则更改未锁定的未归档对话，并在账号切换后自动同步。",
              "Update eligible unlocked conversations now and after account switches."))
      }
  }
}
