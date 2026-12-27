[English](README.md) · **简体中文** · [快速上手](#如何使用-threadgear) · [切换账号](#切换账号时怎么保留原配置)

<p align="center">
  <img src="ThreadGear-zh.jpg" width="620" alt="ThreadGear 适用于 macOS 和 Windows 上的 Codex">
</p>

# ThreadGear · 批量管理 Codex 对话配置

## 从 Pro 切到 Plus，手头的对话怎么办？

你在 Pro 上用高强度推理做迁移方案。换到 Plus 后，额度更紧了。你想用轻量模型写文档、改样式，同时保留迁移方案那条对话的原配置。过几天切回 Pro，又希望每条对话都能恢复到换号前的状态。

## 只改默认值，旧对话还得逐条检查

Codex 的旧对话可以各自保留模型、推理强度和速度。改了新对话的默认值，还是得一条条打开旧对话，找出哪些开着 Fast、哪些要保留高强度。项目一多，换回原账号时就很难记清每条对话原来用的配置。

## 批量修改，只动你选的配置

**ThreadGear 把已有对话的配置放在同一个窗口里。** 按项目筛选，锁定要保留的对话，再逐条预览差异。任何一项选「保持原有」，每条对话就会保留自己原来的值。

| 你想做什么 | 模型 | 推理强度 | 速度 |
| --- | --- | --- | --- |
| 只换轻量模型 | 选择账号可用的模型 | 保持原有 | 保持原有 |
| 只降低推理强度 | 保持原有 | `low` | 保持原有 |
| 只关闭 Fast | 保持原有 | 保持原有 | Normal |
| 套用整套配置 | 选择模型 | 选择支持的强度 | Normal 或 Fast |

**Fast 是速度选项。** 单独关闭 Fast 会保留推理强度。内置的「节省额度」预设（Windows 上叫 Economy）只把强度设为 `low`、速度设为 Normal。要同时换模型，请从当前账号支持的模型里选择。实际用量取决于任务。

## 如何使用 ThreadGear

### 1. 下载并打开

[下载 Mac 版](https://github.com/Devin-026/ThreadGear/releases/download/v1.4.1/ThreadGear-1.4.1-arm64.dmg) · [下载 Windows 版](https://github.com/Devin-026/ThreadGear/releases/download/v1.4.0/ThreadGear-1.4.0-windows-x64.exe) · [全部版本](https://github.com/Devin-026/ThreadGear/releases) · [更新记录](CHANGELOG.md)

| Mac 1.4.1 · Windows 1.4.0 | 首次打开 |
| --- | --- |
| **macOS 14 及以上 · Apple 芯片** | 打开 DMG，把 **ThreadGear** 拖到「应用程序」，按 ⌘ + 空格搜索 ThreadGear 并启动。点击屏幕顶部菜单栏的轨道图标，选「打开 ThreadGear」。程序没有常驻 Dock 图标。 |
| **Windows 11 x64 · 预览版** | 下载便携版 EXE 后直接运行，内含 .NET 10。扫描和预览无需安装 Codex CLI。目前只读取本机 Windows 数据，暂不支持 WSL 和远程会话。 |

Mac 版采用本地签名，尚未经过 Apple 公证。Windows 版尚未签名。如果系统阻止运行，可以[从源码构建](#构建与测试)。

首次启动只读扫描。「快速上手」会分七步高亮各个操作区，全程不会修改对话。Mac 点窗口上方的问号，Windows 点「快速上手」即可重看。引导中也可以切换语言。

<details>
<summary>查看 Mac 和 Windows 的操作引导</summary>

**macOS** · 引导高亮右下角的预览按钮。

![Mac 引导第 5 步，高亮「预览 5 条」按钮](tour-zh.png)

**Windows** · 从左侧项目列表缩小范围。

![Windows 引导第 1 步，高亮项目列表](windows-tour.png)

</details>

### 2. 先试一条，再批量选择

第一次建议用一条测试对话。如果你在 Mac 上想保留 Pro 的原配置，请在换号前[先保存当前账号的配置](#切换账号时怎么保留原配置)。

1. 在左侧选项目，按需筛选 Fast，再勾选对话。点锁图标保护要保留原配置的对话。切换项目或筛选条件会保留勾选，预览时请核对完整范围。
2. 如果想新建预设，Mac 点「本地预设」旁的 **+**，Windows 输入新的预设名称。这次手动操作时，Mac 上先不要勾选「按账号规则」。
3. **只换轻量模型**，在底部选择模型，把推理强度和速度都设为「保持原有」。**只关 Fast**，把模型和推理强度设为「保持原有」，速度选 Normal。
4. 想复用这套配置，可以给预设取名「Plus 日常」，点「保存预设」。单独保存预设不会修改 Codex 对话。

下面的 Mac 示例里，选中的 5 条对话都开着 Fast，其中「规划离线迁移」已锁定。「关闭 Fast」是这次新建的预设。文中的截图和动图都使用演示数据。

![勾选跨项目的 5 条对话，橙色锁标出了需要保留原配置的「规划离线迁移」](preview-zh.png)

### 3. 核对差异、应用和撤销

点「预览 5 条」后，4 条显示 `Fast → Normal`，另 1 条显示「已锁定」。右上角的按钮因此显示「**应用 4 条**」。直接关掉预览，配置不会改变。

![差异预览中有 4 条只改速度，1 条已锁定，右上角显示「应用 4 条」](apply-zh.png)

- **Windows 写入前**，先在主窗口左下角点「选择 codex.exe」，选择可信的官方 Codex CLI 可执行文件。每次启动 ThreadGear 都要重新选择。不要选桌面应用启动器或命令行包装脚本。没有兼容的 CLI 时，请只使用预览。
- **确认修改时**，点「应用」即可。ThreadGear 会再次核对配置，在后台完成当天的备份检查后才写入。如果对话已变化或正在执行任务，实际修改数可能更少。请查看结果，并在 Codex 下一轮对话里核实。
- **想改回去**，点结果旁的「撤销」，或用同一账号打开「操作记录」，找到之前的批次再撤销。已锁定或后来又改过的对话会跳过。

<details>
<summary>看动图，从选中 5 条到预览 4 条改动</summary>

![主界面选中 5 条对话，打开预览后显示 4 条速度改动](walkthrough-zh.gif)

在 Mac 菜单栏点「预览关闭所有 Fast」，可以直接预览哪些未归档的主对话会从 Fast 切到 Normal。应用前请核对选择范围。

</details>

### 4. 确认 Fast 有没有保留下来

比如你把两条对话调到 Fast，应用时两条都回读成功。随后 Codex 重新打开其中一条，又把它改回 Normal。此时结果会显示「当时已写入 2/2」「当前相符 1」「被覆盖 1」。如果因对话被占用而未能写入，会单独显示「占用，未写入」。只改速度时，模型自动升级不会被误报为速度变化。

打开「操作记录」可以逐条对照目标值和本机最新记录。Mac 可点「重新核对」，Windows 可回到主窗口点「刷新」。正在执行的这一轮仍可能沿用其他配置。

- **重试 1 条**只会重试仍需修改的那一条。请等任务结束后再点。如果账号、锁定状态或原配置有变化，请重新预览。Windows 需要在预览里再次确认。
- **Mac 上仍被占用时**，可点「等退出后重试…」并确认。保持 ThreadGear 运行，等任务完成后自行退出 Codex。ThreadGear 最多等 15 分钟，只重试一次，期间可取消等待。重新打开 Codex 后请再核对一次。

<details>
<summary>查看两条对话中有一条回到 Normal 时的结果</summary>

![Mac 结果栏显示当时写入两条，当前相符一条，被覆盖一条，可重试一条](retry-zh.png)

</details>

## 切换账号时怎么保留原配置

请在 Codex 里切换登录账号。ThreadGear 根据本机登录信息识别账号，按你授权的规则处理配置。

### macOS

1. **离开 Pro 前**，打开「账号规则」，勾选「优先恢复此账号保存的逐线程配置」，点「保存到本机」。首次保存时，ThreadGear 会记录符合条件、未锁定且能核实的对话配置。
2. **切到 Plus 后**，先确认窗口显示的账号。打开「账号规则」，选一个默认预设。比如大部分项目用「节省额度」，只有「客户端」用「均衡」。点「保存到本机」后，回到主窗口选中对话，勾选「按账号规则」再预览。
3. **切回 Pro 后**，从菜单栏点「恢复账号快照…」预览原来的配置。使用「按账号规则」且勾选了优先恢复时，已有快照的对话优先恢复各自的配置。没有快照的对话先看项目规则，再用账号默认预设。

<details>
<summary>查看 Plus 的账号规则示例，保留一个项目例外，关闭自动写入</summary>

![Plus 默认使用「节省额度」，「客户端」项目使用「均衡」，自动写入和同步全局默认值均未开启](rules-zh.png)

</details>

**按需开启自动同步。** 手动验证后，可以为指定账号勾选「允许本账号换号及新对话自动写入」。开启后，账号一旦识别稳定，符合条件的对话就可能立即更新。保持 ThreadGear 运行即可识别换号，菜单栏里可以「暂停自动同步」。

**全局默认值会影响其他账号。** 单独勾选「同步全局默认值」后，账号启用时会更新共享 `config.toml` 中已有的默认配置。切换到未绑定的账号不会自动还原。只想改已有对话时，请保持关闭。

### Windows

选择预设，点「关联当前账号」。下次切回这个账号，ThreadGear 会自动选中该预设。对同一个预设再点一次即可解除关联。Windows 每批都需要手动确认，共享默认值保持不变。

## 备份与恢复

- **每天首次有可执行的改动时**，ThreadGear 会先完整备份 SQLite 状态数据库，包含已提交的 WAL 数据。每个 Codex 数据目录按本机日期每天最多一份，当天再次修改、换号或撤销时校验后复用。备份或校验失败会停止写入。
- **保留当天及前 6 个自然日的每日备份。** 有可执行的操作时才清理过期快照。只看预览或没有改动的日子不会创建快照。旧版备份和操作日志单独保留。
- **撤销依靠操作日志。** 日志记录修改前的配置、目标配置、对话和账号标识以及核验结果，不复制消息正文。每日快照过期后仍可按日志撤销。撤销通过 Codex 恢复配置，不覆盖当前数据库。未核实的改动和共享默认值需要额外确认。

数据库备份可能包含敏感信息，范围不包括会话文件和登录凭据。请妥善保管下列目录，并另行保存自己的完整备份。

| 全新安装 | 操作记录与备份目录 |
| --- | --- |
| macOS | `~/Library/Application Support/ThreadGear/History` |
| Windows | `%LOCALAPPDATA%\ThreadGear\History` |

<details>
<summary>从 Codex Profile Manager 升级</summary>

请先退出旧版管理器，再打开 ThreadGear。Codex 可以继续运行。保留原来的 `Codex Profile Manager` 数据目录，以便沿用预设、账号规则、锁定记录和历史备份。新旧目录都存在时，优先使用新目录。

</details>

## 兼容性与隐私

<details>
<summary>为什么有的对话被跳过，或者 Codex 还显示旧配置？</summary>

- 归档对话、子线程和后台记录仅供查看。速度未知、模型或强度不兼容、已锁定或配置发生冲突时，可能无法修改。遇到占用请等任务完成后刷新。ThreadGear 不会强制退出 Codex。已经打开的对话可能要重新打开才能看到新设置。
- 写入需要匹配的 ChatGPT 登录账号、迁移版本为 64 的数据库，以及兼容的 Codex 实验性 `app-server` 接口。ThreadGear 会重新启动独立的服务进程回读配置。失败时会尝试在安全条件下撤销已写入的改动。一个批次可能只有部分成功，操作中断后请核对「操作记录」。
- 1.4.1 安装包已在 macOS 15.7.7 上验证启动，最低系统版本为 14.0，尚未在 macOS 14 上实测。此前 Mac 版测试环境为 macOS 27.2.1 和 ChatGPT for Mac 内置的 CLI `0.180.0-alpha.5.1`。Windows 版已用模拟数据测试打包后的程序，.NET 引擎也在 Mac 的临时目录中对接过 CLI。尚未用真实 Windows Desktop 账号验证换号和写入。

</details>

<details>
<summary>ThreadGear 会读取、保存和发送哪些数据？</summary>

- Mac 扫描 `~/.codex`，Windows 扫描 `%USERPROFILE%\.codex` 或 `CODEX_HOME`。模型和强度来自只读 SQLite 查询，速度来自 JSONL 或 Zstandard 压缩会话中的设置记录，项目归属和可选模型来自本地元数据。记录的速度可能与运行中的任务不同。
- 程序在本机根据登录信息计算账号标识，不保存令牌。它只请求 Codex 更新配置，保留消息、标题和项目路径。Codex 服务自身可能联网。
- Mac 将规则、锁定记录和账号快照保存在本机偏好设置中。隐私模式可以隐藏主窗口中的名称。开启自动同步后，程序约每分钟检查一次新对话。对话被占用且原配置未变化时，约每 15 分钟重试一次，最多重试 3 次。账号不明时不会触发自动写入。
- 「查询 Codex 额度」使用官方账号接口。定时刷新额度和每天检查 GitHub 更新都要手动开启。

</details>

## 构建与测试

<details>
<summary>macOS 需要 Xcode 和命令行工具</summary>

首次构建会下载 Zstandard 1.5.7，校验压缩包摘要并静态链接。应用内附 BSD 许可说明，无需 Node.js 运行时。

```sh
git clone https://github.com/Devin-026/ThreadGear.git
cd ThreadGear
bash build.sh
open ThreadGear.app
```

- `bash test.sh` 检查筛选、账号隔离、快照、额度周期和预览。
- `bash test.sh --integration` 需要本机兼容的 CLI 和受支持的模型。测试使用临时 Codex 目录和两条模拟对话，禁止出站网络连接，覆盖速度被改回、单条重试、冲突、占用、回滚、原消息保留与新对话默认值。
- `bash package.sh` 生成 DMG 并输出 SHA-256 摘要。

</details>

<details>
<summary>Windows 需要 .NET 10 SDK</summary>

在仓库根目录用 PowerShell 运行 `./windows-build.ps1`。脚本用模拟数据测试 WAL、压缩会话、冲突和撤销，将 x64 EXE 发布到 `dist/`，再启动打包后的程序测试中英文引导。测试截图保存在 `win-test/`。

Windows 版使用 [Microsoft.Data.Sqlite](https://www.nuget.org/packages/Microsoft.Data.Sqlite/10.0.16)、SQLitePCLRaw 和 [ZstdSharp.Port](https://www.nuget.org/packages/ZstdSharp.Port/0.9.1)。详见[第三方许可说明](THIRD-PARTY.md)。

</details>

[反馈问题](https://github.com/Devin-026/ThreadGear/issues)时请提供系统和 Codex 版本，隐去个人信息。请勿上传数据库、会话文件、登录文件或原始日志。

ThreadGear 是独立的社区项目，与 OpenAI 无隶属关系。
