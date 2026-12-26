<p align="center">
  <img src="ThreadGear.jpg" width="730" alt="ThreadGear for Codex · One switch. Every thread.">
</p>

# ThreadGear for Codex

**换个账号，选中的对话一起换挡。** 为 Pro 和 Plus 分别保存预设，批量切换模型、推理强度和速度。

Switching between Pro and Plus? Give each login its own preset and adjust the model, reasoning effort or Fast mode across selected conversations. Review what will change and lock the threads you want to keep.

[Windows x64 EXE](https://github.com/Devin-026/ThreadGear/releases/download/v1.3.0/ThreadGear-1.3.0-windows-x64.exe) · [Apple silicon DMG](https://github.com/Devin-026/ThreadGear/releases/download/v1.3.0/ThreadGear-1.3.0-arm64.dmg) · [All releases](https://github.com/Devin-026/ThreadGear/releases)

[中文指南](#中文指南) · [Changes](CHANGELOG.md) · [Feedback](https://github.com/Devin-026/ThreadGear/issues)

**Upgrading from Codex Profile Manager?** Quit the old utility before opening ThreadGear. You can leave Codex running. Keep the original `Codex Profile Manager` data directory to retain presets, account rules, locks and backup history. If both data directories exist, ThreadGear uses the new one. The paths below are for new installations.

Start with **Quick tour** in either language. It highlights seven areas in the actual window. Go back, skip or replay at any time. The tour never edits a conversation.

| Platform | What is included |
| --- | --- |
| Windows x64 · preview | Portable WPF app. Filter, lock, save presets, link a preset to each login, preview, apply manually, verify and restore. A login change only selects the linked preset. |
| macOS 14+ · Apple silicon | SwiftUI menu bar app. Also includes per-project rules, optional automatic changes, account snapshots, shared defaults, privacy mode and quota checks. |

Both downloads are community builds. Windows is unsigned. The Mac build uses a local signature without Apple notarization. Your system may warn or block them. Review the source and build locally if you prefer.

## Windows quick start

1. Run the **x64 EXE** on Windows 11 x64. The .NET runtime is bundled. The app scans the Windows user’s `%USERPROFILE%\.codex` or `CODEX_HOME`. WSL-only data and remote accounts are outside this preview.
2. Choose a project. Filter by **Fast**, then use **Select eligible**. To turn off Fast, set **Speed** to **Normal** and leave model and effort on **Keep current**. Open **Preview** to check what would change. This works without starting a CLI.
3. To write, use **Select codex.exe** and choose a trusted official Codex CLI executable on this computer. ThreadGear starts it only after you authorize the batch. The selection lasts for this launch. A Desktop launcher, a PowerShell shim or an arbitrary EXE is unsuitable. If no compatible CLI is available, keep using preview.
4. Start with one disposable conversation. Confirm the eligible count in **Preview** and click **Apply**. Use **Undo** beside the result, or open **History** for earlier batches. History and local preferences are under `%LOCALAPPDATA%\ThreadGear`. Protect this folder.
5. Use **Link to account** to auto-select a saved preset when this login returns. Link the same preset again to unlink. Windows always asks before applying. For lower effort and Normal speed, select **Economy**. Choose the lighter model from the available list yourself.

The Windows build requires the same schema, local login metadata and experimental CLI methods as the Mac version for writes. It has been tested on a Windows runner with synthetic data. The .NET engine also passed a separate temporary-home CLI test on macOS. Real Windows Desktop account switching and live writes remain unverified.

![Windows thread settings with synthetic data](windows.png)

## macOS quick start

![Project tree, filters, locked threads and preset controls with synthetic data](preview.png)

1. Open the disk image and drag **ThreadGear** to Applications. The release is locally signed and **not Apple-notarized**. macOS may block opening it. You can also [build from source](#build-and-test).
2. Open the orbit icon in the menu bar. The guided tour highlights each part of the window. Use **?** or **Quick tour** to replay it. In **Settings**, toggle **English** if needed. Select a project, or filter by Fast, activity or reasoning effort. Selections carry across projects.
3. Choose a preset. Set any field to **Keep current** to leave it alone. The Economy preset lowers effort and requests Normal speed. Choose a lighter model yourself if your account offers one. Usage savings vary.
4. Select **Preview**. Check the number eligible for changes. A lock excludes a conversation even if selected. To test a write, start with a disposable thread. Click **Apply 4** to confirm four eligible changes. The number excludes unchanged and locked conversations.
5. Click **Undo** beside the result, or open **History** to undo an older batch. A changed value, an unknown tier, an unavailable model or a busy writer can prevent a change. Verify the next turn in Codex before enabling automation.

<details>
<summary>See a Fast-mode preview with a protected conversation</summary>

![A simulated account, five selected threads, four proposed changes and one protected thread](walkthrough.gif)

</details>

<details>
<summary>See the guided tour in the app</summary>

![The tour highlights the Preview button and explains when writes can occur](tour.png)

</details>

## Switching accounts on macOS

| When | Suggested setup |
| --- | --- |
| On the original account | Open **Rules**, label the account and select **Prefer this account’s saved thread settings**. Save while your original settings are still available. |
| On a second account | Pick a lighter preset, then override it for selected projects. Turn on automatic writes only for the accounts you want to manage. |
| On return | Saved thread values take priority in restore mode. Threads without a snapshot fall back to the project or account rule. |

Switch logins in your usual client. Leave this utility running to observe changes. It checks the local identity periodically and waits for a stable reading. Unknown accounts never trigger a batch. Eligible new conversations are scanned about once a minute. A busy writer is retried up to three times at roughly 15-minute intervals if the original settings still match. Use **Pause auto-sync** to stop automatic writes.

**Shared defaults are separate.** Enabling this option allows changes to the existing model, effort and service tier in the shared user config on activation. Other clients can inherit them, including unbound accounts. Project overrides apply to recorded threads. Loaded sessions may retain their previous defaults.

## Daily backups and undo

- The first eligible change per local calendar day creates one full SQLite snapshot per Codex data directory, including committed WAL data. It runs in the background before settings change. ThreadGear checks database integrity and verifies the saved checksum on reuse. A failed backup or checksum blocks the write.
- Later batches that day reuse the same snapshot across logins. Previewing and idle days create no backups. On the next eligible operation, ThreadGear keeps today and the preceding six calendar days. It only rotates its own daily snapshots. Legacy backups and operation logs stay in place.
- Each batch records the original and requested model, reasoning effort and speed, plus thread IDs, account and verification metadata. Logs contain no conversation text. **Undo** works from the log after a snapshot expires. It checks current settings and skips locked, busy or changed conversations. Unverified writes and shared defaults require a separate review.
- The snapshot covers the state database. It does not back up session files or credentials. Undo changes settings through Codex and never replaces the live database.

## Compatibility and data

- The packaged Mac build targets Apple silicon on macOS 14+. Tested on macOS 27.2.1 with the CLI bundled in ChatGPT for Mac, version 0.180.0-alpha.5.1. Other builds may differ. The experimental API can change. Writes require a compatible Codex installation, a matching ChatGPT login and schema migration 64.
- Scanning uses read-only SQLite, local project assignments, model metadata and streamed JSONL/Zstandard settings events in the local Codex home. Recorded speed can differ from a running turn. Archived and background conversations are for inspection only. A thread held by Desktop may stay unavailable until the client releases it. The utility never force-quits Desktop.
- The utility reads local login metadata to derive a hashed account key. It does not store tokens. The Mac version stores rules, locks and snapshots in local preferences. Authorized changes run through the installed Codex app-server, which may use its own network connections. Quota checks use the official account API. Daily GitHub release checks and periodic quota refresh are opt-in.
- On macOS, logs and backups live in `~/Library/Application Support/ThreadGear/History`. **These files can contain sensitive data.** Protect this directory.
- ThreadGear verifies changes after reopening the service. Failed writes trigger conditional compensating updates. There is no atomic transaction across conversations. Review interrupted or uncertain entries. History restores settings and never replaces your live database. Keep your own full backup.
- Privacy mode masks names in the main UI. Never publish session files, databases, login files or raw diagnostic logs. No usage savings or immediate refresh in an already-open desktop thread are guaranteed.

## Build and test

### Windows

Install the .NET 10 SDK. In PowerShell from the repository root run `./windows-build.ps1`. The script checks synthetic data including WAL, compressed sessions, conflicts and undo. It launches the packaged app in a separate UI test mode, verifies both tour languages and saves synthetic screenshots to `win-test/`. The single x64 executable is in `dist/`. Only the test project contains fixture SQL writes.

Windows uses [Microsoft.Data.Sqlite](https://www.nuget.org/packages/Microsoft.Data.Sqlite/10.0.16), SQLitePCLRaw and [ZstdSharp.Port](https://www.nuget.org/packages/ZstdSharp.Port/0.9.1). See [third-party notices](THIRD-PARTY.md).

### macOS

Install Xcode with macOS SDK and Command Line Tools. The initial build downloads Zstandard 1.5.7 from its upstream release tag, checks the archive hash and links it statically. No Node.js runtime or package manager is required. The Zstandard BSD notice ships in the app bundle.

```sh
git clone https://github.com/Devin-026/ThreadGear.git
cd ThreadGear
bash build.sh
open "ThreadGear.app"
```

- `bash test.sh` checks filtering, account separation, snapshot rules, quota windows and previews.
- `bash test.sh --integration` uses a temporary Codex home, two synthetic threads and blocked outbound networking. Requires the compatible installed CLI and supported test models. Tests include a busy writer, stale updates, fault injection, restoring the original message prefix and new-thread defaults.
- `bash package.sh` builds the DMG and prints its SHA-256 checksum.

## 中文指南

**ThreadGear 让你在切换 Pro 和 Plus 时批量调整对话配置。** 模型、推理强度和速度可以分别设置。只想换模型时，强度和速度都选「保持原有」。先预览差异，重要对话可以单独锁定。

[下载 Windows x64 便携版](https://github.com/Devin-026/ThreadGear/releases/download/v1.3.0/ThreadGear-1.3.0-windows-x64.exe) · [下载 Apple 芯片 Mac 版](https://github.com/Devin-026/ThreadGear/releases/download/v1.3.0/ThreadGear-1.3.0-arm64.dmg)

**从 Codex Profile Manager 升级**时，请先退出旧版管理器，再打开 ThreadGear。无需退出 Codex。请保留原有的 `Codex Profile Manager` 数据目录，以便沿用预设、账号关联、锁定记录及备份。如果新旧数据目录都存在，软件会优先使用新目录。下文列出全新安装的路径。

两个版本首次打开都会高亮七个操作区。可前进、返回、跳过，点「快速上手」重看。第一次建议用一条测试对话熟悉预览和恢复。

### 每日备份与一键撤销

- 选中 5 条、锁定 1 条，其余 4 条都需要且能修改时，预览按钮会显示「应用 4 条」。点击即确认本批修改，单独打开预览不会写入。
- 按本机日期，每个 Codex 数据目录每天首次有可执行的修改时，在后台完整备份一次状态数据库，包含已提交的 WAL 数据。校验通过才继续写入。同一天换号、自动同步或撤销都复用这一份。备份失败或校验不通过时停止修改。
- 没有改动的日子不生成备份。下次有可执行的修改时，保留当天及前 6 个自然日的每日备份。旧版备份、操作日志和其他文件不参与轮换。
- 每批仅记录修改前后的模型、推理强度、速度和必要的线程标识、账号标识及核验状态，不复制消息正文。即使完整备份过期，仍可从日志撤销。撤销会跳过已锁定、忙碌或后来又改过的对话。共享默认值及未核实的改动需另行确认。
- 完整备份仅涵盖状态数据库，不包含会话文件或登录凭据。撤销通过 Codex 接口恢复配置，不覆盖当前数据库。

![预览示例，5 条中有 1 条受保护](apply-zh.png)

### Windows x64 预览版

下载未签名的 EXE 后直接运行，内含 .NET 运行时。支持本机 Windows 版 Codex 的用户目录或 `CODEX_HOME`。WSL 和远程会话暂不支持。

1. 选项目，按 Fast 筛选，点击「选中可改项」。只换模型时，将强度和速度设为「保持原有」。想关 Fast 就只改速度为 Normal。点「预览」不会启动 CLI。
2. 换到 Plus 后可选 Economy，再按账号可用范围选轻量模型。点「关联当前账号」，以后切回来会自动选中预设。再次关联同一预设可解除。Windows 暂不自动写入，不改共享默认值。
3. 写入前点左下角「选择 codex.exe」，选择可信的官方 Codex CLI 程序。不要选择桌面应用启动器或来源不明的同名程序。每次打开 ThreadGear 需要重新选择。找不到兼容的 CLI 时请仅使用预览。
4. 核对差异，点「应用」确认本批修改。点结果旁的「撤销」即可还原，也可从「操作记录」选择以前的批次。备份目录为 `%LOCALAPPDATA%\ThreadGear\History`，含敏感数据，请妥善保管。
5. Windows 自动测试覆盖合成数据和打包程序的操作引导。尚未使用真实 Windows Desktop 账号验证写入和换号。账号不明、架构不符、接口不兼容或对话忙碌时，写入会被阻止或跳过。

![Windows 引导高亮项目区域](windows-tour.png)

### macOS

在菜单栏统一管理 Codex 对话的模型、推理强度和 Fast。首次启动只读，按七步引导了解各操作区。可随时跳过，点击窗口问号或菜单栏轨道图标中的「快速上手」可重看。齿轮菜单可切换中英文和隐私模式。安装包面向 Apple 芯片 Mac，采用本地签名，尚未经过 Apple 公证。若系统阻止运行，可按上方步骤从源码构建。

1. **先看预览。** 选择项目、勾选对话，或按最近 7 天、30 天、Fast、高强度筛选。跨项目保留选择。双击线程名称可请求 Codex 打开。重要对话先点锁。
2. **保存原账号配置。** 在原账号打开「账号规则」，设置别名，勾选优先恢复逐线程配置并保存。首次保存会记录可核实的配置。自动同步需单独授权。
3. **再切换到另一个账号。** 设置节省预设和项目例外。默认节省预设只降低推理强度、关闭 Fast，轻量模型请按当前账号可用范围选择。新对话有记录后才可套用项目规则。
4. **核对结果。** 在预览中点「应用」确认本批修改。先用测试对话验证。已归档、受保护、状态不明或正在使用的对话可能跳过。点结果旁的「撤销」或在「操作记录」里按批次撤销。多线程操作无法保证跨线程原子性，失败后请核对日志。
5. **注意全局默认值。** 该选项单独授权，可能影响共用配置的其他账号。切换到未绑定账号不会自动还原全局值。菜单栏可暂停自动同步，按需查询真实额度或启用定时查询。

截图和动图均为虚构数据。反馈时请注明客户端及系统版本并隐去个人信息。

Independent community project. Unaffiliated with OpenAI.
