using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace ThreadGear;

public partial class ManagerWindow
{
    int step;
    (FrameworkElement element, string title, string body)[] Pages() =>
    [
        (Projects, T("从一个项目开始", "Start with one project"),
            T("点击项目名缩小范围。上方可切换未归档、归档、子线程或全部记录。引导不会修改对话。",
                "Pick a project. Use the menu above to browse active, archived or child threads. This tour makes no changes.")),
        (Filters, T("找出高消耗配置", "Find settings to review"),
            T("搜索名称，或按 Fast、高强度、模型筛选。跨项目保留选择，用「已选」检查完整列表。",
                "Search names or filter by Fast, effort or model. Picks survive project changes. Choose Selected to see them all.")),
        (Table, T("选择和保护对话", "Pick and protect"),
            T("勾选第一列选择对话，第二列可锁定。速度为问号代表缺少记录，无法确认的对话会跳过。",
                "Pick threads in the first column. Lock important ones in the second. A question mark means unknown speed. Unverified threads are skipped.")),
        (Editor, T("只改你需要的项目", "Change just one setting"),
            T("只换模型就把强度和速度设为「保持原有」。只关 Fast 就只把速度改为 Normal。输入新名称保存为新预设。",
                "For a lighter model, keep effort and speed unchanged. To turn off Fast, only set speed to Normal. A new name saves a separate preset.")),
        (Bind, T("为不同账号关联预设", "Link a preset to a login"),
            T("给 Plus 账号关联节省预设，切换账号时自动选中，写入需要手动确认。再次关联相同预设可解除。",
                "Link Economy to your Plus login. Switching accounts selects the preset without applying it. Link the same preset again to unlink.")),
        (Preview, T("先预览，再确认", "Review before applying"),
            T("先预览一条测试对话。写入前选择官方 codex.exe，核对差异后点「应用」。每天首次修改自动备份，保留 7 天。",
                "Preview one test thread. Select the official codex.exe, review the changes and click Apply. Daily backups last 7 days.")),
        (History, T("核对结果和恢复", "Check results and undo"),
            T("应用后可直接点「撤销」，也可以在「操作记录」按批次撤销。锁定或已经变化的对话会跳过。点击「快速上手」可重看。",
                "Use Undo after applying, or open History to undo an older batch. Locked or changed threads are skipped. Use Quick tour to replay."))
    ];

    void WireGuide()
    {
        Back.Click += (_, _) => MoveGuide(step - 1);
        Next.Click += (_, _) => { if (step + 1 >= Pages().Length) FinishGuide(); else MoveGuide(step + 1); };
        Skip.Click += (_, _) => FinishGuide();
        TourLanguage.Click += (_, _) => ChangeLanguage();
        SizeChanged += (_, _) => { if (Tour.IsVisible) PositionGuide(); };
        PreviewKeyDown += (_, e) =>
        {
            if (!Tour.IsVisible) return;
            if (e.Key == Key.Escape) { FinishGuide(); e.Handled = true; }
            if (e.Key == Key.Right) { Next.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); e.Handled = true; }
            if (e.Key == Key.Left && step > 0) { MoveGuide(step - 1); e.Handled = true; }
        };
    }
    void StartGuide()
    {
        if (busy || dialog) return;
        Workspace.IsHitTestVisible = false;
        KeyboardNavigation.SetTabNavigation(Workspace, KeyboardNavigationMode.None);
        Tour.Visibility = Visibility.Visible;
        MoveGuide(0);
    }
    void MoveGuide(int next)
    {
        var pages = Pages();
        step = Math.Clamp(next, 0, pages.Length - 1);
        Stage.Text = T("快速上手", "Quick tour") + $"   ·   {step + 1} / {pages.Length}";
        TitleText.Text = pages[step].title;
        Detail.Text = pages[step].body;
        TourLanguage.Content = T("English", "中文");
        Skip.Content = T("跳过", "Skip");
        Back.Content = T("上一步", "Back");
        Back.Visibility = step == 0 ? Visibility.Collapsed : Visibility.Visible;
        Next.Content = step == pages.Length - 1 ? T("开始使用", "Get started") : T("下一步", "Next");
        PositionGuide();
        Next.Focus();
    }
    void PositionGuide()
    {
        Surface.UpdateLayout();
        var target = Pages()[step].element;
        var box = target.TransformToAncestor(Surface).TransformBounds(new Rect(target.RenderSize));
        if (target == Table) box.Width = 109;
        box.Inflate(5, 5);
        var outline = new RectangleGeometry(box, 8, 8);
        Shade.Data = new CombinedGeometry(GeometryCombineMode.Exclude, new RectangleGeometry(new Rect(Surface.RenderSize)), outline);
        FocusRing.Data = outline;
        var width = Coach.ActualWidth;
        var height = Coach.ActualHeight;
        double x = box.Left + (box.Width - width) / 2;
        double y = box.Top - height - 18;
        if (step is 0 or 2) { x = box.Right + 24; y = (Surface.ActualHeight - height) / 2; }
        else if (box.Top < Surface.ActualHeight / 2) y = box.Bottom + 18;
        Coach.Margin = new Thickness(Math.Max(12, Math.Min(x, Surface.ActualWidth - width - 12)),
            Math.Max(12, Math.Min(y, Surface.ActualHeight - height - 12)), 0, 0);
    }
    void FinishGuide()
    {
        Tour.Visibility = Visibility.Collapsed;
        Workspace.IsHitTestVisible = true;
        KeyboardNavigation.SetTabNavigation(Workspace, KeyboardNavigationMode.Continue);
        prefs.Seen = true;
        SaveSettings();
        Guide.Focus();
    }

    void Capture(FrameworkElement surface, string name)
    {
        surface.UpdateLayout();
        var image = new RenderTargetBitmap((int)surface.ActualWidth, (int)surface.ActualHeight, 96, 96, PixelFormats.Pbgra32);
        image.Render(surface);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(image));
        Directory.CreateDirectory("win-test");
        using var file = File.Create(System.IO.Path.Combine("win-test", name + ".png"));
        encoder.Save(file);
    }

    // CI exercises the packaged WPF window with synthetic rows and no scanner, credentials or subprocess.
    async Task CheckInterface()
    {
        if (!demo) throw new InvalidOperationException();
        if (Title != "ThreadGear" || Logo.Source == null) throw new Exception("Missing ThreadGear branding");
        Width = 1080;
        Height = 700;
        WindowStartupLocation = WindowStartupLocation.Manual;
        var rows = new List<Item>();
        string[] titles = ["Review onboarding", "Plan offline migration", "Write release notes", "Polish the crop tool",
            "Improve menu navigation", "Test the sync worker", "Review pricing", "Fix keyboard focus", "Benchmark previews"];
        for (int i = 0; i < titles.Length; i++)
        {
            var project = new[] { "Atlas", "Studio", "Website" }[i % 3];
            var v = new Values(i % 3 == 0 ? "Model A" : "Model B", i % 2 == 0 ? "high" : "medium",
                i % 2 == 0 ? "priority" : "default");
            rows.Add(new(Guid.NewGuid().ToString(), titles[i], "", project, project, true, false, i == 0, 0, v, true, "demo")
                { Pick = i < 4, Locked = i == 2 });
        }
        scan = new(rows, [new("Model A", ["low", "high", "medium"], true), new("Model B", ["low", "high", "medium"], true)],
            true, new("DEMO01", "", "Plus"));
        Populate(prefs.Profiles[0]);
        if (Plan().changes.Count != 3) throw new Exception("Lock or preset");
        Quick.SelectedIndex = 1;
        if (shown.Count != 5) throw new Exception("Filter");
        Quick.SelectedIndex = 0;
        await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
        void Click(Button b) => b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Capture(Surface, "window");
        Click(Preview);
        if (!File.Exists(System.IO.Path.Combine("win-test", "preview.png"))) throw new Exception("Missing preview");
        var completed = Plan().changes;
        foreach (var change in completed) change.Status = "verified";
        var original = scan;
        lastBatch = new Batch(scan.Login.Key, DateTimeOffset.Now, completed) { DatabaseKey = DailyBackup.DatabaseKey(Local.Home) };
        UpdateUndo();
        if (RetryLast.Visibility != Visibility.Visible || (string)RetryLast.Content != "Retry 3")
            throw new Exception("Overwritten result missing retry");
        scan = scan with { Items = scan.Items.Select(x => completed.FirstOrDefault(c => c.Id == x.Id) is { } c
            ? x with { Current = c.After } : x).ToList() };
        UpdateUndo();
        if (RetryLast.Visibility != Visibility.Collapsed || UndoLast.Visibility != Visibility.Visible || (string)UndoLast.Content != "Undo 3")
            throw new Exception("Missing quick undo");
        prefs.Locked.Add(completed[0].Id);
        UpdateUndo();
        if ((string)UndoLast.Content != "Undo 2") throw new Exception("Undo includes protected conversation");
        prefs.Locked.Remove(completed[0].Id);
        lastBatch = lastBatch with { AccountKey = "OTHER" };
        UpdateUndo();
        if (UndoLast.Visibility != Visibility.Collapsed || lastBatch != null) throw new Exception("Cross-account undo");
        scan = original;
        Filter();
        Click(Guide);
        Click(Next);
        Click(Back);
        if (step != 0) throw new Exception("Back");
        Click(Skip);
        if (Tour.IsVisible) throw new Exception("Skip");
        for (int language = 0; language < 2; language++)
        {
            if (language == 1)
            {
                Width = MinWidth;
                Height = MinHeight;
                await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
            }
            Click(Guide);
            if (language == 1) Click(TourLanguage);
            for (int i = 0; i < Pages().Length; i++)
            {
                await Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
                Surface.UpdateLayout();
                var panel = Coach.TransformToAncestor(Surface).TransformBounds(new Rect(Coach.RenderSize));
                if (!Tour.IsVisible || step != i || panel.IntersectsWith(FocusRing.Data.Bounds) ||
                    !(new Rect(Surface.RenderSize)).Contains(panel)) throw new Exception($"Guide layout {i} {panel} {FocusRing.Data.Bounds}");
                if (i == 0 || i == 5) Capture(Surface, $"tour-{language}-{i}");
                Click(Next);
            }
            if (Tour.IsVisible || !prefs.Seen) throw new Exception("Finish");
        }
        Application.Current.Shutdown(0);
    }
}
