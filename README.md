# Codex Profile Manager

**Preview changes across Codex conversations from the macOS menu bar.**  
[中文说明](#中文说明) · SwiftUI · Local only · Preview and apply · v0.6.0

Switching between plans and wondering which old threads still use Fast mode? Filter by project or model, select a group of conversations, and compare a saved preset against each thread’s last known settings.

> Start in read-only mode. Bind an account via 账号规则. Authorize a batch in the preview or explicitly opt into account automation. Locked, archived and busy threads are excluded. The interface is in Chinese.

### Example · a lower-usage preset

Keep the model, set reasoning effort to low, and request Normal speed. Illustrative results with fictional threads:

| Thread | Current effort | Recorded speed | Preview |
| --- | --- | --- | --- |
| Draft release notes | high | Fast | high → low · Fast → Normal |
| Review docs | low | Normal | Unchanged |
| Explore an idea | medium | Unknown | Needs verification |

Model, reasoning effort and speed are independent. An unknown speed is never interpreted as Normal.

## Build on macOS

Use macOS 14 or later with a recent Xcode and Node.js 24 at `/opt/homebrew/bin/node` or `/usr/local/bin/node`. No npm packages are required. Tested locally on Apple silicon with macOS 27.2.1 and Swift 6.4.4. Compatibility depends on the local Codex schema.

```sh
git clone https://github.com/Devin-026/codex-profile-manager.git
cd codex-profile-manager
bash build.sh
open "Codex Profile Manager.app"
```

The build is signed locally with an ad hoc signature. Use the sliders icon in the menu bar to reopen the window or quit.

## Privacy and limitations

- The scanner opens `~/.codex/state_5.sqlite` read-only. It reads local project mappings, the model cache and JSONL or Zstandard session files. It looks for the last matching `thread_settings_applied` event. Local records can differ from live settings.
- The helper reads `~/.codex/auth.json` locally to derive a short account fingerprint and a possible plan hint from local login metadata. These claims are unverified. No credentials are saved by the app. Applying changes launches the installed Codex app-server which may use its normal network connections.
- Presets stay in macOS UserDefaults. Thread titles and project names can be sensitive. Please redact screenshots and never attach credentials, session files or databases to issues.
- The scanner targets a specific local layout. Missing files, conflicting records and unsupported models may prevent a preview. Large histories can take time to scan.

## 中文说明

切换套餐前，可以先找出哪些旧对话还在用 Fast，预览统一降低推理强度、关闭 Fast 后的变化。默认只读，预览中明确授权后才会调用 Codex 接口写入。

1. 按上方命令编译并打开应用，在菜单栏找到滑杆图标。
2. 选择未归档或已归档对话，按项目、模型筛选，勾选对话或整个项目，使用「已选」查看跨项目选择。
3. 选择「节省额度」或自建预设。模型、推理强度和速度都可以单独保留。
4. 点击「预览」逐条核对。保存预设只影响管理器本身。写入前请核对所有跨项目选择，备份记录中可以按批次恢复。

扫描器在本机读取会话、模型缓存和登录缓存，生成匿名化账号标识与未经验证的套餐提示。历史记录可能与当前界面不同。反馈问题时请提供 macOS 和 Codex 版本，并移除真实标题、账号和项目路径。

[Report a bug or suggest a workflow / 提交反馈](https://github.com/Devin-026/codex-profile-manager/issues)

Independent community project. Unaffiliated with OpenAI.


## Applying a batch

Requires the local experimental Codex app-server with schema migration 64 and a matching ChatGPT login. Use a disposable test thread first. The app takes a WAL-aware backup of the state database and records reversible settings under ~/Library/Application Support/Codex Profile Manager/History. Keep this private. It contains sensitive data. No full-database replacement is performed. Check individual results in History. This is a sequence of guarded API calls with compensating updates, without an atomic transaction across threads. Busy threads, conflicts, schema changes and missing capabilities can prevent updates. Interrupted batches may require manual review.

Run `bash test.sh` for unit tests or `bash test.sh --integration` to exercise an installed compatible Codex with synthetic local threads and outbound networking blocked.

## Account switching

Bind your original account first. In 账号规则 select restore, enable automation and save while the original settings are still available. Then bind a lower-usage preset on the other account. Each account opts in separately. Snapshot tracking happens while the app runs. Newly observed conversations use the relevant project rule or the account default. Unknown settings remain untouched. A busy item can be retried after 15 minutes if its original values still match. Pause automation from the menu bar.

「同步全局默认值」需要单独勾选。它会通过 Codex 配置接口更改共享 config.toml 中已有的三个默认值，可能影响其他客户端。未绑定账号不触发操作，也不会自动撤销共享默认值。仅同步对话时，新对话需要先产生可核对的设置记录。切换账号前请先为原账号建立快照。账号识别和在线额度取决于本机客户端与登录方式。

The menu bar has shortcuts for presets, disabling Fast, saved snapshots and pending threads. Each opens a preview. Remaining quota is optional and comes from Codex account/rateLimits/read. Refresh manually or opt into 15-minute checks. A missing response means unavailable.
