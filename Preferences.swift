import SwiftUI

func tr(_ zh: String, _ en: String) -> String {
  UserDefaults.standard.string(forKey: "language") == "en" ? en : zh
}
let releaseURL = URL(string: "https://github.com/Devin-026/codex-profile-manager/releases/latest")!
extension Store {
  func checkVersion() {
    guard !versionBusy else { return }
    versionBusy = true
    Task {
      defer { versionBusy = false }
      do {
        let url = URL(
          string: "https://api.github.com/repos/Devin-026/codex-profile-manager/releases/latest")!
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("CodexProfileManager", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
          let tag = object(data)["tag_name"] as? String,
          tag.range(of: "^v?[0-9]+[.][0-9]+[.][0-9]+$", options: .regularExpression) != nil
        else { throw Failure("Release unavailable") }
        let current =
          Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let other = tag.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
        update =
          other.compare(current, options: .numeric) == .orderedDescending
          ? tr("新版本 ", "Update ") + tag : tr("已是最新版", "Up to date")
      } catch { update = tr("检查失败", "Check failed") }
    }
  }
  func dailyCheck() {
    let prefs = UserDefaults.standard
    guard daily && Date().timeIntervalSince1970 - prefs.double(forKey: "lastVersionCheck") > 86400
    else { return }
    prefs.set(Date().timeIntervalSince1970, forKey: "lastVersionCheck")
    checkVersion()
  }
  func threadName(_ r: Row) -> String { privacy ? tr("线程 ", "Thread ") + r.id.suffix(5) : r.title }
  func projectName(_ r: Row) -> String {
    privacy ? tr("项目 ", "Project ") + digest(Data(r.pid.utf8)).prefix(4) : r.project
  }
  func presetName(_ p: Profile) -> String {
    privacy ? tr("预设 ", "Preset ") + p.id.uuidString.prefix(4) : p.name
  }
}
struct Options: View {
  @ObservedObject var s: Store
  var body: some View {
    Toggle("English", isOn: $s.english)
    Toggle(tr("隐私模式", "Privacy mode"), isOn: $s.privacy)
    Toggle(tr("每天检查 GitHub 更新", "Check GitHub daily"), isOn: $s.daily)
    Button(s.versionBusy ? tr("检查中…", "Checking…") : tr("检查更新", "Check for updates")) {
      s.checkVersion()
    }.disabled(s.versionBusy)
    if !s.update.isEmpty { Text(s.update) }
    Link("GitHub Releases", destination: releaseURL)
  }
}
