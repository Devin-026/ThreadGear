using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace ThreadGear;

public partial class ManagerWindow
{
    Batch? lastBatch;
    void UpdateUndo()
    {
        if (lastBatch?.AccountKey != scan.Login.Key) lastBatch = null;
        var n = lastBatch?.VerifiedUndo(prefs.Locked).Count ?? 0;
        UndoLast.Visibility = n > 0 ? Visibility.Visible : Visibility.Collapsed;
        UndoLast.Content = T($"撤销 {n} 条", $"Undo {n}");
    }

    async Task UndoVerified(Batch batch)
    {
        if (busy || demo || batch.AccountKey != scan.Login.Key ||
            (batch.DatabaseKey != null && batch.DatabaseKey != DailyBackup.DatabaseKey(Local.Home))) return;
        await ApplyChanges(scan.Login, batch.VerifiedUndo(prefs.Locked), true);
    }
    (List<Change> changes, List<string> notes) Plan()
    {
        var changes = new List<Change>();
        var notes = new List<string>();
        var p = Draft();
        foreach (var item in scan.Items.Where(x => x.Pick))
        {
            var after = item.Current.With(p);
            var why = item.Locked ? T("已锁定", "Locked") :
                !item.Active || item.Archived ? T("仅查看", "View only") :
                !item.Eligible ? T("设置不全或冲突", "Unknown or conflicting settings") :
                item.Current == after ? T("保持原样", "Unchanged") :
                !item.Current.Allowed(scan.Models) || !after.Allowed(scan.Models)
                    ? T("缓存未确认支持或无法还原", "Compatibility or restore unavailable") : "";
            if (why == "") changes.Add(new(item.Id, item.Fingerprint, item.Current, after));
            notes.Add(item.Title + Environment.NewLine +
                (why == "" ? item.Current.Label + "   →   " + after.Label : "— " + why));
        }
        return (changes, notes);
    }
    string Describe(string code) => code switch
    {
        "busy" => T("占用中", "Busy"),
        "conflict" => T("配置已变化", "Conflict"),
        "unsupported" => T("不支持", "Unsupported"),
        "planned" => T("未处理", "Not attempted"),
        "verified" => T("已回读核实", "Verified"),
        "failed" => T("失败，请核对记录", "Failed. Review the log."),
        "backup failed" => T("备份未通过，未写入", "Backup failed. No changes."),
        "reverted" => T("已撤销", "Reverted"),
        "skipped" => T("包含跳过项", "Skipped items"),
        _ => T("待核实", "Uncertain")
    };
    string Summary(Batch b) => $"{b.Date.LocalDateTime:g}    {Describe(b.Result)}    {b.Items.Count(c => c.Status == "verified")}/{b.Items.Count}"
        + (b.CleanupPending ? T(" · 清理待重试", " · Cleanup pending") : "");

    async void ShowHistory()
    {
        if (busy || demo || dialog || scan.Login.Key == "") return;
        List<Batch> logs;
        string key = DailyBackup.DatabaseKey(Local.Home);
        try { logs = Batch.History(historyRoot, scan.Login.Key).Where(b => b.DatabaseKey == null || b.DatabaseKey == key)
            .OrderByDescending(x => x.Date).ToList(); }
        catch { MessageBox.Show(this, T("无法加载操作记录。", "Cannot load history.")); return; }
        if (logs.Count == 0) { MessageBox.Show(this, T("当前账号暂无操作记录。", "No history for this account."), Title); return; }
        var pick = new ComboBox { ItemsSource = logs.Select(Summary).ToList(), SelectedIndex = 0 };
        var details = new ListBox();
        var undo = new Button { Style = (Style)FindResource("Action") };
        bool ReviewNeeded(Batch b) => b.Items.Any(c => c.Status is "sent" or "uncertain");
        void Show()
        {
            var b = logs[pick.SelectedIndex];
            details.ItemsSource = b.Items.Select(c => (scan.Items.FirstOrDefault(i => i.Id == c.Id)?.Title ?? c.Id)
                + "   ·   " + Describe(c.Status) + Environment.NewLine + c.Before.Label + "  →  " + c.After.Label).ToList();
            int n = b.Undo().Count(c => !prefs.Locked.Contains(c.Id));
            undo.Content = ReviewNeeded(b) ? T("核对恢复…", "Review…") : T($"撤销 {n} 条", $"Undo {n}");
            undo.IsEnabled = n > 0;
        }
        pick.SelectionChanged += (_, _) => Show();
        Show();
        var top = new StackPanel();
        top.Children.Add(new TextBlock { Text = T("完整备份保留 7 天。撤销只改配置，跳过锁定或已变化的对话。",
            "Backups last 7 days. Undo skips locked or changed threads."), Margin = new Thickness(0,0,0,8) });
        top.Children.Add(pick);
        var d = Dialog(T("操作记录", "History"), top, details, undo);
        undo.Click += (_, _) => d.DialogResult = true;
        dialog = true;
        bool accepted;
        try { accepted = d.ShowDialog() == true; }
        finally { dialog = false; }
        if (accepted)
        {
            if (!ReviewNeeded(logs[pick.SelectedIndex])) { await UndoVerified(logs[pick.SelectedIndex]); return; }
            var changes = logs[pick.SelectedIndex].Undo().Where(c => !prefs.Locked.Contains(c.Id)).ToList();
            var text = changes.Select(c => (scan.Items.FirstOrDefault(i => i.Id == c.Id)?.Title ?? c.Id) +
                Environment.NewLine + c.Before.Label + "   →   " + c.After.Label).ToList();
            await Authorize(changes, text, true);
        }
    }
    Window Dialog(string title, FrameworkElement top, ListBox list, FrameworkElement controls)
    {
        var d = new Window { Title = title, Owner = this, Width = 690, Height = 480, MinWidth = 540, MinHeight = 360,
            FontSize = 14, WindowStartupLocation = WindowStartupLocation.CenterOwner, Resources = { MergedDictionaries = { Resources } } };
        var root = new DockPanel();
        var exit = new Button { Content = T("关闭", "Close"), IsCancel = true };
        var footer = new DockPanel { LastChildFill = false };
        DockPanel.SetDock(exit, Dock.Right);
        footer.Children.Add(exit);
        footer.Children.Add(controls);
        DockPanel.SetDock(footer, Dock.Bottom);
        DockPanel.SetDock(top, Dock.Top);
        list.Margin = new Thickness(0, 12, 0, 12);
        ScrollViewer.SetHorizontalScrollBarVisibility(list, ScrollBarVisibility.Auto);
        root.Children.Add(top); root.Children.Add(footer); root.Children.Add(list);
        d.Content = new Border { Background = Brushes.White, Padding = new Thickness(20), Child = root };
        return d;
    }

    async void Review()
    {
        if (busy) return;
        var (changes, notes) = Plan();
        await Authorize(changes, notes, false);
    }

    async Task Authorize(List<Change> changes, List<string> notes, bool undo)
    {
        var account = scan.Login;
        bool canWrite = scan.CanWrite && account.Key != "" && changes.Count > 0 && File.Exists(binary);
        var explanation = !scan.CanWrite ? T("数据库版本不兼容。", "Unsupported database.") :
            account.Key == "" ? T("账号待核实。", "Verify your login first.") :
            changes.Count == 0 ? T("没有可应用的改动。", "No eligible changes.") :
            !File.Exists(binary) ? T("仅预览。请先在左下角选择可信的官方 codex.exe。", "Preview only. Choose a trusted official codex.exe first.") :
            T("点击按钮确认修改。每天首次修改自动备份，保留 7 天。备份仅存本机。忙碌或已变化的对话会跳过。",
              "Click to confirm. Daily backups stay on this device for 7 days. Busy or changed threads are skipped.");
        var header = new TextBlock { Text = explanation, TextWrapping = TextWrapping.Wrap, ToolTip = binary };
        var apply = new Button { Content = undo ? T($"恢复 {changes.Count} 条", $"Restore {changes.Count}") :
            T($"应用 {changes.Count} 条", $"Apply {changes.Count}"), Style = (Style)FindResource("Action"), IsEnabled = canWrite };
        var d = Dialog(undo ? T("恢复预览", "Restore preview") : T("差异预览", "Preview"), header,
            new ListBox { ItemsSource = notes }, apply);
        apply.Click += (_, _) => d.DialogResult = true;
        if (demo)
        {
            d.ContentRendered += (_, _) =>
            {
                if (apply.IsEnabled || notes.Count != 4 || (string)apply.Content != T("应用 3 条", "Apply 3"))
                    throw new Exception("Preview must be read only without a CLI");
                Capture((FrameworkElement)d.Content, "preview");
                d.Close();
            };
        }
        dialog = true;
        bool accepted;
        try { accepted = d.ShowDialog() == true; }
        finally { dialog = false; }
        if (!accepted || !canWrite || demo) return;
        await ApplyChanges(account, changes, undo);
    }

    async Task ApplyChanges(Account account, List<Change> changes, bool undo)
    {
        if (busy || demo || !scan.CanWrite || changes.Count == 0 || account.Key == "" || scan.Login.Key != account.Key) return;
        if (!File.Exists(binary))
        {
            MessageBox.Show(this, T("请先在左下角选择可信的官方 codex.exe。", "Choose the official codex.exe first."));
            return;
        }
        if (Account.Read(Local.Home).Key != account.Key)
        {
            MessageBox.Show(this, T("账号已变化，请刷新后重新预览。", "Login changed. Refresh and review again."));
            return;
        }
        var local = Local.Home;
        var runner = new Engine(local, historyRoot, account, () => new Service(local, binary));
        var locked = prefs.Locked.ToHashSet();
        string message;
        lastBatch = null;
        UpdateUndo();
        Block(true, true);
        try
        {
            var result = await Task.Run(() => runner.Run(changes, locked));
            message = (undo ? T("撤销 · ", "Undo · ") : "") + Summary(result);
            if (!undo && result.Result is "verified" or "skipped") lastBatch = result;
            if (result.Result == "failed")
                message += T("  ·  请在操作记录中检查逐条结果及 CLI 兼容性。", "  ·  Review History and CLI compatibility.");
        }
        catch { message = T("未能核实结果，请核对操作记录后再操作。", "Unverified result. Inspect History before retrying."); }
        finally { Block(false); }
        await Reload();
        Notice.Text = message;
    }
}
