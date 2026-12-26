<img src="Logo.png" width="90" alt="Codex Profile Manager">

# Codex Profile Manager

**Manage model, reasoning effort and Fast mode across your Codex threads from the macOS menu bar.**

[Download for Apple silicon](https://github.com/Devin-026/codex-profile-manager/releases/latest) · [中文指南](#中文指南) · [Changes](CHANGELOG.md) · [Feedback](https://github.com/Devin-026/codex-profile-manager/issues)

Switching accounts? Keep your original thread settings, apply a lighter preset on the other account and restore individual settings when you come back. You choose when to enable writes. English and Chinese are available from the gear menu.

![Project tree, filters, locked threads and preset controls with synthetic data](preview.png)

## Five minutes to a first preview

1. Open the disk image and drag **Codex Profile Manager** to Applications. The release is locally signed and **not Apple-notarized**. macOS may block opening it. You can also [build from source](#build-and-test).
2. Open the orbit icon in the menu bar. The guided tour highlights each part of the window. Use **?** or **Quick tour** to replay it. In **Settings**, toggle **English** if needed. Select a project, or filter by Fast, activity or reasoning effort. Selections carry across projects.
3. Choose a preset. Set any field to **Keep current** to leave it alone. The Economy preset lowers effort and requests Normal speed. Choose a lighter model yourself if your account offers one. Usage savings vary.
4. Select **Preview**. Check the number eligible for changes. A lock excludes a conversation even if selected. To test a write, start with a disposable thread. Check **Allow this batch** and then **Back up and apply**.
5. Open **History** to review individual results or restore a batch. A changed value, an unknown tier, an unavailable model or a busy writer can prevent a change. Verify the next turn in Codex before enabling automation.

<details>
<summary>See a Fast-mode preview with a protected conversation</summary>

![A simulated account, five selected threads, four proposed changes and one protected thread](walkthrough.gif)

</details>

<details>
<summary>See the guided tour in the app</summary>

![The tour highlights the Preview button and explains when writes can occur](tour.png)

</details>

## Switching accounts

| When | Suggested setup |
| --- | --- |
| On the original account | Open **Rules**, label the account and select **Prefer this account’s saved thread settings**. Save while your original settings are still available. |
| On a second account | Pick a lighter preset, then override it for selected projects. Turn on automatic writes only for the accounts you want to manage. |
| On return | Saved thread values take priority in restore mode. Threads without a snapshot fall back to the project or account rule. |

Switch logins in your usual client. Leave this utility running to observe changes. It checks the local identity periodically and waits for a stable reading. Unknown accounts never trigger a batch. Eligible new conversations are scanned about once a minute. A busy writer is retried up to three times at roughly 15-minute intervals if the original settings still match. Use **Pause auto-sync** to stop automatic writes.

**Shared defaults are separate.** Enabling this option allows changes to the existing model, effort and service tier in the shared user config on activation. Other clients can inherit them, including unbound accounts. Project overrides apply to recorded threads. Loaded sessions may retain their previous defaults.

## Compatibility and data

- The packaged build targets Apple silicon on macOS 14+. Tested on macOS 27.2.1 with the CLI bundled in ChatGPT for Mac, version 0.180.0-alpha.5.1. Other builds may differ. The experimental API can change. Writes require a compatible Codex installation, a matching ChatGPT login and schema migration 64.
- Scanning uses read-only SQLite, local project assignments, model metadata and streamed JSONL/Zstandard settings events under `~/.codex`. Recorded speed can differ from a running turn. Archived and background conversations are for inspection only. A thread held by Desktop may stay unavailable until the client releases it. The utility never force-quits Desktop.
- The utility reads local login metadata to derive a hashed account key. It does not store tokens. Rules, locks and snapshots use local preferences. Authorized changes run through the installed Codex app-server, which may use its own network connections. Quota checks use the official account API. Daily GitHub release checks and periodic quota refresh are opt-in.
- Each write batch backs up the state database through SQLite’s online backup API and verifies its integrity. Logs and backups live in `~/Library/Application Support/Codex Profile Manager/History`. **These files can contain sensitive data.** Protect this directory. No automatic retention cleanup is performed.
- The manager verifies changes after reopening the service. Failed writes trigger conditional compensating updates. There is no atomic transaction across conversations. Review interrupted or uncertain entries. History restores settings and never replaces your live database. Keep your own full backup.
- Privacy mode masks names in the main UI. Never publish session files, databases, login files or raw diagnostic logs. No usage savings or immediate refresh in an already-open desktop thread are guaranteed.

## Build and test

Install Xcode with macOS SDK and Command Line Tools. The initial build downloads Zstandard 1.5.7 from its upstream release tag, checks the archive hash and links it statically. No Node.js runtime or package manager is required. The Zstandard BSD notice ships in the app bundle.

```sh
git clone https://github.com/Devin-026/codex-profile-manager.git
cd codex-profile-manager
bash build.sh
open "Codex Profile Manager.app"
```

- `bash test.sh` checks filtering, account separation, snapshot rules, quota windows and previews.
- `bash test.sh --integration` uses a temporary Codex home, two synthetic threads and blocked outbound networking. Requires the compatible installed CLI and supported test models. Tests include a busy writer, stale updates, fault injection, restoring the original message prefix and new-thread defaults.
- `bash package.sh` builds the DMG and prints its SHA-256 checksum.

## 中文指南

在菜单栏统一管理 Codex 对话的模型、推理强度和 Fast。首次启动只读，按七步引导了解各操作区。可随时跳过，点击窗口问号或菜单栏轨道图标中的「快速上手」可重看。齿轮菜单可切换中英文和隐私模式。安装包面向 Apple 芯片 Mac，采用本地签名，尚未经过 Apple 公证。若系统阻止运行，可按上方步骤从源码构建。

1. **先看预览。** 选择项目、勾选对话，或按最近 7 天、30 天、Fast、高强度筛选。跨项目保留选择。双击线程名称可请求 Codex 打开。重要对话先点锁。
2. **保存原账号配置。** 在原账号打开「账号规则」，设置别名，勾选优先恢复逐线程配置并保存。首次保存会记录可核实的配置。自动同步需单独授权。
3. **再切换到另一个账号。** 设置节省预设和项目例外。默认节省预设只降低推理强度、关闭 Fast，轻量模型请按当前账号可用范围选择。新对话有记录后才可套用项目规则。
4. **核对结果。** 手动修改要在预览中允许本次写入，再点击备份并应用。先用测试对话验证。已归档、受保护、状态不明或正在使用的对话可能跳过。打开「备份记录」可逐条查看并按原值恢复。多线程操作无法保证跨线程原子性，失败后请核对日志。
5. **注意全局默认值。** 该选项单独授权，可能影响共用配置的其他账号。切换到未绑定账号不会自动还原全局值。菜单栏可暂停自动同步，按需查询真实额度或启用定时查询。

截图和动图均为虚构数据。反馈时请注明客户端及 macOS 版本并隐去个人信息。

Independent community project. Unaffiliated with OpenAI.
