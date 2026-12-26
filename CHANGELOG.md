# Changes

## 0.1.1

- Display sidebar names and parent threads without exposing opening messages.
- Match projects by assignment, parent and directory. Retain standalone status.
- Find Node in the Homebrew and official installer locations.

## 0.2.0

- Expand projects, select across filters, view pins and open threads in Codex. Filter by recent activity, speed, effort, missing records or parent. Background jobs stay view-only.

## 0.3.0

- Bind saved presets to a local account fingerprint and override by project. Protect individual conversations with a persistent lock. Rules affect previews only.

## 0.4.0

- Add explicit per-batch authorization, SQLite online backup, capability checks, guarded updates, verification after reopening and conditional rollback. Include an offline integration test.

## 0.5.0

- Add per-account opt-in switching, snapshot restoration, guarded retries and versioned global defaults for new threads.

## 0.6.0

- Add menu bar actions, snapshot and retry previews plus opt-in rate-limit checks. Show only returned usage windows.

## 1.0.0

- Replace the external Node helper with Swift, SQLite and a bounded streaming Zstandard reader.
- Add English and Chinese controls, privacy mode, release checks and an Apple silicon disk image.
- Add native scanner checks and synthetic screenshots. Limit automatic busy retries.

- Group filtered rows once for the project tree and build the app in optimized mode.

## 1.1.0

- Add a seven-step macOS spotlight tour with English and Chinese, keyboard navigation, skip and replay.
- Replace the application, sidebar and menu bar icons with an orbital switch. Use the same source artwork for Windows.
- Introduce the Windows x64 portable preview with manual batch updates through the official CLI, local preset linking, locks, history, backups and restore.
- Test the shipped Windows executable with synthetic data, both languages and the minimum window size. Add offline .NET engine tests for compressed sessions, busy writers, stale data, WAL and rollback.
