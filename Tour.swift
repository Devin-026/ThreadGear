import SwiftUI

struct TourTarget: PreferenceKey {
  static let defaultValue: [Int: Anchor<CGRect>] = [:]
  static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}
extension View {
  func spot(_ index: Int) -> some View {
    transformAnchorPreference(key: TourTarget.self, value: .bounds) { $0[index] = $1 }
  }
}
struct TourStep {
  let symbol: String, title: String, detail: String
  static var guide: [Self] {
    [
      Self(
        symbol: "folder", title: tr("从一个项目开始", "Start with a project"),
        detail: tr(
          "点项目名，右侧只显示该项目的对话。点箭头展开列表，勾选方框可选中符合筛选条件的对话。引导期间不会写入。",
          "Choose a project to see its threads. Expand the arrow to browse or tick the box to select matching conversations. This tour makes no changes."
        )),
      Self(
        symbol: "line.3.horizontal.decrease", title: tr("找出可能更耗额度的对话", "Find threads to review"),
        detail: tr(
          "试试「Fast」或「高强度」。切换筛选和项目会保留已选对话。点击「已选」核对全部选择，避免遗漏其他项目。",
          "Try Fast or High+. Selections survive filter and project changes. Open Selected to check your full list before applying a preset."
        )),
      Self(
        symbol: "lock", title: tr("保护重要对话", "Protect important threads"),
        detail: tr(
          "在「选」列勾选对话。点锁可以让重要线程跳过批量修改。未知速度不代表普通模式，信息不全时会跳过。",
          "Check a thread in the Pick column. Click its lock to exclude it from changes. Unknown speed is not Normal. Incomplete records are skipped."
        )),
      Self(
        symbol: "slider.horizontal.3", title: tr("决定要改哪几项", "Choose what changes"),
        detail: tr(
          "可分开设置模型、强度和速度。只想换轻量模型，就把强度和速度设为「保持原有」。只想关闭 Fast，就只改速度为 Normal。保存预设仅影响本机。",
          "Model, effort and speed are independent. To switch off Fast, keep the first two fields unchanged and set speed to Normal. Saving a preset only saves it here."
        )),
      Self(
        symbol: "checkmark.shield", title: tr("先看差异，再决定是否写入", "Review before applying"),
        detail: tr(
          "「预览」会列出差异和跳过原因。第一次建议只选一条测试对话。手动写入需要勾选授权，再点「备份并应用」。",
          "Preview shows changes and skipped threads. Start with a disposable test thread. Manual changes require Allow this batch followed by Back up and apply."
        )),
      Self(
        symbol: "person.crop.circle", title: tr("换号前先保存原配置", "Save before switching"),
        detail: tr(
          "在原账号的「账号规则」中勾选优先恢复并保存，再为另一个账号绑定节省预设。自动同步和更改共享默认值需分别授权。",
          "On your original login, open Rules and save with snapshot restoration enabled. Bind Economy on your other login. Automatic writes and shared defaults need separate permission."
        )),
      Self(
        symbol: "clock.arrow.circlepath", title: tr("回到这里查看修改结果", "Review results and undo"),
        detail: tr(
          "「备份记录」可查看结果并按批次恢复配置。右上角的眼睛能隐藏名称，问号可以重新打开本引导。引导期间不会写入对话。",
          "History shows results and lets you restore settings. The eye masks names. Open the question mark to replay this guide. This tour makes no thread changes."
        )),
    ]
  }
}
struct TourPanel: View {
  @Binding var index: Int?
  @ObservedObject var store: Store
  let area: CGRect
  let size: CGSize
  var step: Int { index ?? 0 }
  func done() {
    UserDefaults.standard.set(true, forKey: "guideSeen1")
    index = nil
  }
  var body: some View {
    let steps = TourStep.guide
    let page = steps[step]
    let area = area.insetBy(dx: -5, dy: -5).intersection(
      CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4))
    let x =
      step == 0
      ? area.maxX + 240 : step == 2 ? size.width - 235 : min(size.width - 236, max(236, area.midX))
    let y =
      step == 0 || step == 2
      ? size.height / 2 : (area.midY < size.height / 2 ? area.maxY + 162 : area.minY - 162)
    ZStack(alignment: .topLeading) {
      Path { p in
        p.addRect(CGRect(origin: .zero, size: size))
        p.addRoundedRect(in: area, cornerSize: CGSize(width: 10, height: 10))
      }.fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
      RoundedRectangle(cornerRadius: 10).stroke(Color.cyan, lineWidth: 3).frame(
        width: area.width, height: area.height
      ).position(x: area.midX, y: area.midY)
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Image(systemName: page.symbol).foregroundStyle(.teal)
          Text(tr("快速上手", "Quick tour") + "  ·  " + String(step + 1) + " / " + String(steps.count))
            .font(.subheadline.bold())
          Spacer()
          Button(store.english ? "中文" : "English") { store.english.toggle() }.buttonStyle(.link)
          Button(tr("跳过", "Skip")) { done() }.keyboardShortcut(.cancelAction).buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        Text(page.title).font(.title2.bold())
        Text(page.detail).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 5) {
          ForEach(0..<steps.count, id: \.self) { i in
            Capsule().fill(i <= step ? Color.teal : Color.secondary.opacity(0.2)).frame(
              width: 18, height: 4)
          }
          Spacer()
          if step > 0 { Button(tr("上一步", "Back")) { index = step - 1 } }
          Button(step == steps.count - 1 ? tr("开始使用", "Get started") : tr("下一步", "Next")) {
            if step == steps.count - 1 { done() } else { index = step + 1 }
          }.buttonStyle(.borderedProminent).tint(Color(red: 0.02, green: 0.42, blue: 0.42)).keyboardShortcut(.defaultAction)
        }.padding(.top, 4)
      }.padding(22).frame(width: 432, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 16)).shadow(
          color: .black.opacity(0.18), radius: 24, y: 8
        )
        .position(x: x, y: min(size.height - 144, max(144, y)))
    }.frame(width: size.width, height: size.height).contentShape(Rectangle()).accessibilityElement(
      children: .contain)
  }
}
