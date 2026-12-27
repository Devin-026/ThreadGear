# ThreadGear changes

## 1.4.1 (macOS)

- Fix a launch failure on Apple silicon Macs where the 1.4.0 executable required macOS 27.2 despite advertising macOS 14.0. Explicitly target macOS 14.0 and check the linked binary before signing.
- Windows remains on 1.4.0.

## 1.4.0

- Show what was written at apply time alongside the latest local settings. Tell later overrides apart from busy threads and unverified results. Compare only the fields that the batch changed.
- Retry eligible threads from the latest relevant operation after checking the login, locks, original settings and model support. Windows shows a preview for confirmation.
- On Mac, optionally wait up to 15 minutes for the user to quit Codex and retry once. The wait can be canceled. ThreadGear never closes Codex.
- Test a two-thread Fast change followed by a return to Normal, a busy writer and a selective retry. Check both languages in the packaged Windows app.

## 1.3.0

- Back up the state database once before the first eligible change each day. Verify the snapshot before reusing it across batches, account switches and undo.
- Keep seven local calendar days of daily snapshots. Preserve older operation logs, legacy backups and unrelated files.
- Show the eligible count on Apply. Click once in Preview to confirm, then undo verified settings from the result or History. Skip changed, busy and locked threads.
- Test WAL snapshots, checksum failures, retention across nine dates, undo and account separation on both platforms.

## 1.2.0

- Codex Profile Manager is now **ThreadGear** on macOS and Windows. The project is now [Devin-026/ThreadGear](https://github.com/Devin-026/ThreadGear).
- Use the new name in the window, menus, downloads, update links, screenshots and guided tour examples. The orbital switch remains the app icon.
- Keep the macOS preferences domain and use existing data directories on upgrade. New installations use a ThreadGear directory.
- Add checks for loading previous settings, locks and history. Verify the public downloads and run the packaged Windows UI test.

## 1.1.0

- Add a seven-step macOS spotlight tour with English and Chinese, keyboard navigation, skip and replay.
- Replace the application, sidebar and menu bar icons with an orbital switch. Use the same source artwork for Windows.
- Introduce the Windows x64 portable preview with manual batch updates through the official CLI, local preset linking, locks, history, backups and restore.
- Test the shipped Windows executable with synthetic data, both languages and the minimum window size. Add offline .NET engine tests for compressed sessions, busy writers, stale data, WAL and rollback.

## 1.0.0

- Replace the external Node helper with Swift, SQLite and a bounded streaming Zstandard reader.
- Add English and Chinese controls, privacy mode, release checks and an Apple silicon disk image.
- Add native scanner checks and synthetic screenshots. Limit automatic busy retries.
- Group filtered rows once for the project tree and build the app in optimized mode.

## 0.6.0

- Add menu bar actions, snapshot and retry previews plus opt-in rate-limit checks. Show only returned usage windows.

## 0.5.0

- Add per-account opt-in switching, snapshot restoration, guarded retries and versioned global defaults for new threads.

## 0.4.0

- Add explicit per-batch authorization, SQLite online backup, capability checks, guarded updates, verification after reopening and conditional rollback. Include an offline integration test.

## 0.3.0

- Bind saved presets to a local account fingerprint and override by project. Protect individual conversations with a persistent lock. Rules affect previews only.

## 0.2.0

- Expand projects, select across filters, view pins and open threads in Codex. Filter by recent activity, speed, effort, missing records or parent. Background jobs stay view-only.

## 0.1.1

- Display sidebar names and parent threads without exposing opening messages.
- Match projects by assignment, parent and directory. Retain standalone status.
- Find Node in the Homebrew and official installer locations.
