<a name="中文指南"></a>

**English** · [简体中文](README.zh-CN.md) · [Quick start](#how-to-use-threadgear) · [Switch accounts](#switching-accounts)

<p align="center">
  <img src="ThreadGear.jpg" width="620" alt="ThreadGear for Codex on macOS and Windows">
</p>

# ThreadGear for Codex

## Switching from Pro to Plus

You planned a migration on Pro. Now you’re on Plus with less quota to spare. You want a lighter model for everyday edits and high reasoning effort for the migration. When you switch back to Pro, you want every thread back the way you left it.

## Why changing the default falls short

Existing Codex threads can keep their own model, reasoning effort and speed. Changing the default for new threads leaves you opening old ones one by one. It’s easy to miss a thread with Fast enabled, change the wrong project or forget which settings to restore.

## Change only what you choose

**ThreadGear lets you update existing Codex threads in one batch.** Filter by project, lock exceptions and preview the difference for each thread. Set any field to **Keep current** to preserve each thread’s own value.

| Goal | Model | Reasoning effort | Speed |
| --- | --- | --- | --- |
| Use a lighter model | Pick an available model | Keep current | Keep current |
| Lower reasoning effort | Keep current | `low` | Keep current |
| Turn off Fast | Keep current | Keep current | Normal |
| Reuse a complete setup | Pick a model | Pick a supported level | Normal or Fast |

**Fast is a speed setting.** Turning it off leaves reasoning effort alone. The built-in **Economy** preset sets effort to `low` and speed to Normal. To switch models too, choose one your account supports. Actual usage varies by task.

## How to use ThreadGear

### 1. Download and open the app

[Download for Mac](https://github.com/Devin-026/ThreadGear/releases/download/v1.4.1/ThreadGear-1.4.1-arm64.dmg) · [Download for Windows](https://github.com/Devin-026/ThreadGear/releases/download/v1.4.0/ThreadGear-1.4.0-windows-x64.exe) · [All releases](https://github.com/Devin-026/ThreadGear/releases) · [Changelog](CHANGELOG.md)

| Mac 1.4.1 · Windows 1.4.0 | First launch |
| --- | --- |
| **macOS 14+ · Apple silicon** | Open the DMG, drag **ThreadGear** to **Applications** and launch it from Spotlight. Click the orbit icon in the menu bar and choose **Open ThreadGear**. The app has no permanent Dock icon. |
| **Windows 11 x64 · Preview** | Run the portable EXE. It includes .NET 10. You can scan and preview without the Codex CLI. This build reads local Windows data only. WSL and remote sessions are outside the preview. |

The Mac build is locally signed without Apple notarization. The Windows build is unsigned. If your system blocks the app, you can [build from source](#build-and-test).

On first launch, the app scans in read-only mode. **Quick tour** highlights seven areas of the window without making changes. Replay it from **?** on Mac or **Quick tour** on Windows. You can switch languages during the tour.

<details>
<summary>See the tour on Mac and Windows</summary>

**macOS** · The tour highlights the button that opens the preview.

![Mac tour highlighting Preview 5 in the bottom right](tour.png)

**Windows** · Start with a project in the left sidebar.

![Windows tour highlighting the project list](windows-tour-en.png)

</details>

### 2. Try one thread, then select a batch

Start with a test thread. If you want to restore your Pro settings later on Mac, [save them before switching accounts](#switching-accounts).

1. Pick a project on the left, filter by **Fast** if needed and select threads in the table. Click the lock next to any thread you want to protect. Selections carry across projects and filters, so check the full list in the preview.
2. If you want to save a new preset, click **+** on Mac or enter a new name on Windows. Leave **Use rules** off on Mac for this manual change.
3. **To switch models only**, pick a lighter model at the bottom and leave effort and speed on **Keep current**. **To turn off Fast only**, leave model and effort on **Keep current** and set **Speed** to **Normal**.
4. To reuse these settings, name the preset **Plus daily** and click **Save preset**. Saving alone leaves Codex unchanged.

In this Mac example, five threads use Fast. **Plan an offline migration** is selected and locked. **Disable Fast** is a custom preset. All screenshots and animations use sample data.

![Five selected threads across four projects, with a lock on Plan an offline migration](preview.png)

### 3. Review, apply and undo

In the example, click **Preview 5**. The four editable threads show `Fast → Normal`. The migration is marked **Locked**, so the button says **Apply 4**. Closing the preview makes no changes.

![Preview showing four speed changes and one locked thread](apply-en.png)

- **On Windows**, before applying, click **Select codex.exe** at the bottom left and choose the trusted official Codex CLI executable. Choose it again each time you launch ThreadGear. Avoid desktop launchers and shell wrappers. Without a compatible CLI, stay in preview.
- **Click Apply** to confirm the batch. ThreadGear checks the settings again and prepares the daily backup in the background before writing. A thread that has changed or is busy may still be skipped. Check the result and the next turn in Codex.
- **To revert**, click **Undo** next to the result or open **History** under the same account and pick an earlier batch. Locked threads and later edits are protected.

<details>
<summary>Watch the selection turn into a preview</summary>

![The five selected threads open in a preview with four proposed changes](walkthrough.gif)

On Mac, **Preview disabling Fast** in the menu bar opens this preview for active threads with Fast enabled. Check the full selection before applying.

</details>

### 4. Check whether Fast stayed on

Suppose you set two threads to Fast. Both read back as Fast when you click **Apply**, then Codex restores one to Normal when it reopens the thread. ThreadGear now shows **2/2 written, 1 matching, 1 overridden**. A busy thread that skipped the write has a separate status. A model upgrade alone does not invalidate a speed change.

Open **History** to compare the request with the latest local records. Use **Check again** on Mac or **Refresh** in the Windows main window. A running turn may still use different settings.

- **Retry 1** targets only the thread that still needs the change. Wait for its task to finish. If the account, lock or original settings have changed, review a fresh preview. On Windows, confirm the retry in the preview.
- **On Mac**, if Codex is still holding the thread, choose **After quit…** and confirm. Leave ThreadGear running and quit Codex yourself when your tasks finish. ThreadGear waits up to 15 minutes and tries once. You can cancel the wait. Check again after reopening Codex.

<details>
<summary>See a batch where one of two threads reverted to Normal</summary>

![Mac result showing two initial writes, one matching thread, one override and Retry 1](retry-en.png)

</details>

## Switching accounts

Switch accounts in Codex itself. ThreadGear detects the local login. You decide which rules to apply.

### macOS

1. **Before leaving Pro**, open **Rules**, select **Prefer this account’s saved thread settings** and click **Save locally**. The first save records settings ThreadGear can verify for eligible, unlocked threads.
2. **After signing in to Plus**, check the account shown in ThreadGear. Open **Rules** and choose a default preset. For example, use **Economy** for most projects and **Balanced** for Atlas. Click **Save locally**, select threads in the main window, check **Use rules** and preview the changes.
3. **Back on Pro**, choose **Restore account snapshot…** in the menu bar to preview the saved values. With **Use rules**, saved settings take priority when restoration is enabled. Threads without saved settings fall back to the project rule, then the account default.

<details>
<summary>See the Plus setup with a project exception and automatic changes turned off</summary>

![Plus uses Economy by default and Balanced for Atlas. Automatic changes and global defaults are off.](rules-en.png)

</details>

**Automatic changes are optional.** Once you have tested a manual batch, you can enable **Apply automatically on login changes and new threads** for a specific account. This can update eligible threads as soon as the login is stable. Leave ThreadGear running to detect switches. Use **Pause auto-sync** in the menu bar to stop automatic writes.

**Global defaults affect other accounts.** The separate **Also update global defaults for new threads** option updates existing values in the shared `config.toml` when the account activates. Switching to an unlinked account leaves those values in place. Leave this off if you only want to change existing threads.

### Windows

Choose a preset and click **Link to account**. When that login returns, ThreadGear selects the preset. Click again with the same preset to unlink it. Windows asks you to approve each batch and leaves shared defaults unchanged.

## Backups and recovery

- **Before the first eligible change each day**, ThreadGear backs up the full SQLite state database, including committed WAL data. Each Codex data directory gets one snapshot per local calendar day. Later changes, account switches and undo reuse it after verification. A failed backup or checksum stops the write.
- **Retention covers today and the previous six calendar days.** Rotation happens on an eligible operation. Previewing or leaving the app idle creates no snapshot. Old-format backups and operation logs are kept separately.
- **Undo uses the operation log.** It records the original and requested settings, thread and account identifiers and verification results, without message text. Undo can work after the daily snapshot expires. It restores settings through Codex without replacing the live database. Unverified changes and shared defaults need extra review.

The database backup can contain sensitive information. It excludes session files and credentials. Keep your own full backup and protect the history folder.

| New installation | Local history and backups |
| --- | --- |
| macOS | `~/Library/Application Support/ThreadGear/History` |
| Windows | `%LOCALAPPDATA%\ThreadGear\History` |

<details>
<summary>Upgrading from Codex Profile Manager</summary>

Quit the old utility before opening ThreadGear. You can leave Codex running. Keep the original `Codex Profile Manager` data directory to retain presets, rules, locks and backup history. If both directories exist, ThreadGear uses the new one.

</details>

## Compatibility and privacy

<details>
<summary>Why did a thread get skipped, or why does Codex still show its old settings?</summary>

- Archived threads, child threads and background records are view-only. Missing speed data, unsupported models or effort levels, locks and conflicting edits can prevent changes. If Codex is busy, let it finish and refresh. ThreadGear never force-quits Desktop. An open session may still show its old settings until reopened.
- Writes require a matching ChatGPT login, database migration 64 and a compatible experimental Codex `app-server`. ThreadGear checks the result with a fresh service process. If a batch fails, it attempts to reverse changes where safe. A batch can partially succeed. Check **History** after any interruption.
- The 1.4.1 DMG launched successfully on macOS 15.7.7. Its deployment target is 14.0, which has not been tested on a Mac running 14. Earlier Mac testing used macOS 27.2.1 and CLI `0.180.0-alpha.5.1` bundled with ChatGPT for Mac. Windows tests used synthetic data and the packaged app. The .NET engine was also tested against a CLI in a temporary home on macOS. Live Windows Desktop writes and real account switching on Windows remain unverified.

</details>

<details>
<summary>What does ThreadGear read, store and send?</summary>

- ThreadGear reads `~/.codex` on Mac and `%USERPROFILE%\.codex` or `CODEX_HOME` on Windows. It reads model and effort from SQLite, speed from recorded JSONL or Zstandard-compressed session events, and project assignments and available models from local metadata. Recorded speed can differ from a running turn.
- Local sign-in metadata produces a hashed account identifier. ThreadGear stores no tokens. It asks Codex to update settings only. It leaves messages, titles and project paths alone. The Codex service may use the network.
- On Mac, local preferences hold rules, locks and account snapshots. Privacy mode hides names in the main window. When enabled, auto-sync checks for new threads roughly once a minute and can retry busy threads up to three times at roughly 15-minute intervals while the original settings still match. Unknown accounts never trigger a batch.
- **Check Codex quota** uses the official account API. Periodic quota refresh and daily GitHub release checks are opt-in.

</details>

## Build and test

<details>
<summary>macOS with Xcode and Command Line Tools</summary>

The first build downloads Zstandard 1.5.7, verifies the archive hash and links it statically. The app includes its BSD notice. No Node.js runtime is required.

```sh
git clone https://github.com/Devin-026/ThreadGear.git
cd ThreadGear
bash build.sh
open ThreadGear.app
```

- `bash test.sh` checks filtering, account separation, snapshots, quota windows and previews.
- `bash test.sh --integration` requires a compatible installed CLI and supported models. It uses a temporary Codex home, two synthetic threads and blocked outbound networking. It checks later speed overrides, selective retries, conflicts, busy threads, rollback, original message preservation and new-thread defaults.
- `bash package.sh` builds the DMG and prints its SHA-256 checksum.

</details>

<details>
<summary>Windows with the .NET 10 SDK</summary>

Run `./windows-build.ps1` in PowerShell from the repository root. It tests WAL handling, compressed sessions, conflicts and undo on synthetic data, publishes the x64 EXE to `dist/` and tests both tour languages in the packaged app. Test screenshots go to `win-test/`.

The Windows build uses [Microsoft.Data.Sqlite](https://www.nuget.org/packages/Microsoft.Data.Sqlite/10.0.16), SQLitePCLRaw and [ZstdSharp.Port](https://www.nuget.org/packages/ZstdSharp.Port/0.9.1). See [third-party notices](THIRD-PARTY.md).

</details>

[Report an issue](https://github.com/Devin-026/ThreadGear/issues) with your OS and Codex versions. Redact personal information and never attach databases, session files, login files or raw logs.

ThreadGear is an independent community project unaffiliated with OpenAI.
