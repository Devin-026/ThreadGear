# Codex Profile Manager

**Preview changes across Codex conversations from the macOS menu bar.**  
[中文说明](#中文说明) · SwiftUI · Local only · Read-only preview v0.3.0

Switching between plans and wondering which old threads still use Fast mode? Filter by project or model, select a group of conversations, and compare a saved preset against each thread’s last known settings.

> This version previews changes only. Bind an account and add project overrides via 账号规则. Locked threads are excluded. It cannot switch accounts, apply settings, estimate quota savings, or restore profiles automatically. The interface is in Chinese.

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
- The helper reads `~/.codex/auth.json` locally to derive a short account fingerprint and a possible plan hint from local login metadata. These claims are unverified. No credentials are saved by the app. It makes no network requests.
- Presets stay in macOS UserDefaults. Thread titles and project names can be sensitive. Please redact screenshots and never attach credentials, session files or databases to issues.
- The scanner targets a specific local layout. Missing files, conflicting records and unsupported models may prevent a preview. Large histories can take time to scan.

## 中文说明

切换套餐前，可以先找出哪些旧对话还在用 Fast，预览统一降低推理强度、关闭 Fast 后的变化。当前版本只读，不会修改 Codex 对话或自动切换账号。

1. 按上方命令编译并打开应用，在菜单栏找到滑杆图标。
2. 选择未归档或已归档对话，按项目、模型筛选，勾选对话或整个项目，使用「已选」查看跨项目选择。
3. 选择「节省额度」或自建预设。模型、推理强度和速度都可以单独保留。
4. 点击「预览」逐条核对。保存预设只影响管理器本身。

扫描器在本机读取会话、模型缓存和登录缓存，生成匿名化账号标识与未经验证的套餐提示。历史记录可能与当前界面不同。反馈问题时请提供 macOS 和 Codex 版本，并移除真实标题、账号和项目路径。

[Report a bug or suggest a workflow / 提交反馈](https://github.com/Devin-026/codex-profile-manager/issues)

Independent community project. Unaffiliated with OpenAI.
