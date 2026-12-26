using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using Microsoft.Win32;

namespace ThreadGear;

record Choice(string Id, string Label);

public partial class ManagerWindow : Window
{
    [STAThread]
    public static int Main(string[] args)
    {
        var app = new Application();
        bool demo = args is ["--ui-test"];
        try
        {
            var window = new ManagerWindow(demo);
            return app.Run(window);
        }
        catch (Exception e)
        {
            if (demo) File.WriteAllText("ui-error.txt", e.ToString());
            else MessageBox.Show("ThreadGear could not start. Check your local settings and try again.", "ThreadGear");
            return 1;
        }
    }

    readonly bool demo;
    readonly string settingsFile = Path.Combine(Local.Folder, "settings.json");
    readonly string historyRoot = Path.Combine(Local.Folder, "History");
    Preferences prefs = new();
    Listing scan = new([], [], false, new());
    List<Item> shown = [];
    string binary = "";
    bool loading, busy, writing, dialog;
    readonly DispatcherTimer ticker = new() { Interval = TimeSpan.FromSeconds(15) };
    string T(string zh, string en) => prefs.English ? en : zh;

    ManagerWindow(bool demo)
    {
        this.demo = demo;
        InitializeComponent();
        using (var input = Application.GetResourceStream(new Uri("Manager.ico", UriKind.Relative)).Stream)
        {
            var icon = new System.Windows.Media.Imaging.IconBitmapDecoder(input,
                System.Windows.Media.Imaging.BitmapCreateOptions.PreservePixelFormat,
                System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);
            Logo.Source = icon.Frames.OrderByDescending(frame => frame.PixelWidth).First();
        }
        if (!demo && File.Exists(settingsFile))
        {
            prefs = JsonSerializer.Deserialize<Preferences>(File.ReadAllBytes(settingsFile)) ??
                throw new InvalidDataException("Unreadable preferences");
        }
        if (demo) prefs.English = true;
        Guide.Click += (_, _) => StartGuide();
        SwitchLanguage.Click += (_, _) => ChangeLanguage();
        Refresh.Click += async (_, _) => await Reload();
        History.Click += (_, _) => ShowHistory();
        RetryLast.Click += async (_, _) => await RetryLastBatch();
        Activated += async (_, _) => { if (IsLoaded) await Recheck(); };
        UndoLast.Click += async (_, _) => { if (lastBatch is { } b) await UndoVerified(b); };
        Projects.SelectionChanged += (_, _) => Filter();
        Scope.SelectionChanged += (_, _) => Filter();
        Quick.SelectionChanged += (_, _) => Filter();
        Models.SelectionChanged += (_, _) => Filter();
        Search.TextChanged += (_, _) => Filter();
        Pick.Click += (_, _) => { foreach (var item in shown.Where(x => x.Eligible && !x.Locked)) item.Pick = true; Filter(); };
        Clear.Click += (_, _) => { foreach (var item in scan.Items) item.Pick = false; Filter(); };
        Presets.SelectionChanged += (_, _) => { if (!loading && Presets.SelectedItem is Preset p) SetPreset(p); };
        Save.Click += (_, _) => SaveProfile();
        Delete.Click += (_, _) => DeleteProfile();
        Bind.Click += (_, _) => BindProfile();
        Preview.Click += (_, _) => Review();
        ChooseCli.Click += (_, _) => SelectCli();
        WireGuide();
        Closing += (_, e) => { if (writing) e.Cancel = true; };
        Closed += (_, _) => ticker.Stop();
        ticker.Tick += async (_, _) =>
        {
            if (busy || dialog || Tour.IsVisible || !IsEnabled) return;
            if (scan.Login.Key != Account.Read(Local.Home).Key) await Reload();
            else if (DateTimeOffset.Now < watchUntil) await Recheck();
        };
        Loaded += async (_, _) =>
        {
            if (demo)
            {
                try { await CheckInterface(); }
                catch (Exception e)
                {
                    File.WriteAllText("ui-error.txt", e.ToString());
                    Application.Current.Shutdown(2);
                }
                return;
            }
            await Reload();
            if (!prefs.Seen) StartGuide();
            ticker.Start();
        };
    }

    void SaveSettings()
    {
        if (demo) return;
        try { Local.Save(settingsFile, prefs); }
        catch { MessageBox.Show(this, T("本机设置保存失败。", "Unable to save local preferences."), Title); }
    }
    void ChangeLanguage()
    {
        var draft = Draft();
        prefs.English = !prefs.English;
        SaveSettings();
        Populate(draft);
        if (Tour.IsVisible) MoveGuide(step);
    }

    void Status(bool failed = false)
    {
        Notice.Text = failed ? T("无法读取本地记录。请检查 CODEX_HOME、state_5.sqlite 和数据库版本。",
            "Cannot read local data. Check CODEX_HOME, state_5.sqlite and your schema.") :
            !scan.CanWrite ? T("仅查看。数据库版本不匹配，已禁用写入。", "Read only. Unsupported database version.") :
            scan.Login.Key == "" ? T("账号待核实，可查看和预览。请先登录 Codex 再刷新。",
                "Account unverified. Sign in to Codex and refresh. Preview is available.") :
            T("手动模式。切换账号时仅载入已绑定的预设，写入前需预览并授权。",
                "Manual mode. Switching accounts loads a linked preset. Review and approve before writing.");
        Login.Text = scan.Login.Key == "" ? T("账号待核实", "Account unknown") : $"{scan.Login.Plan}  ·  {scan.Login.Key[..6]}";
        ChooseCli.Content = binary == "" ? T("选择 codex.exe", "Select codex.exe") : T("重新选择 CLI", "Change CLI");
        ChooseCli.ToolTip = binary == "" ? T("预览无需 CLI。写入需选择可信的官方程序。", "Only needed to apply. Choose the official CLI.") : binary;
        Bind.IsEnabled = scan.Login.Key != "";
        History.IsEnabled = scan.Login.Key != "";
        UpdateUndo();
    }
    void Block(bool on, bool apply = false)
    {
        busy = on;
        writing = on && apply;
        Workspace.IsEnabled = !on;
        Progress.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
        ProgressLabel.Text = apply ? T("正在准备并核对配置，请保持窗口打开…", "Preparing and checking settings…")
            : T("正在只读扫描本地对话…", "Reading local conversations…");
    }

    async Task Reload()
    {
        if (busy || demo) return;
        Block(true);
        var failed = false;
        try
        {
            var home = Local.Home;
            scan = await Task.Run(() => { using var store = new Store(home); return store.Read(); });
            foreach (var item in scan.Items) item.Locked = prefs.Locked.Contains(item.Id);
            checkFailed = false;
            var dbKey = DailyBackup.DatabaseKey(home);
            var current = Batch.History(historyRoot, scan.Login.Key).Where(b => b.DatabaseKey == dbKey)
                .OrderByDescending(b => b.Date).FirstOrDefault();
            lastBatch = current;
        }
        catch { scan = new([], [], false, new()); failed = true; }
        finally { Block(false); }
        Populate();
        Status(failed);
        if (!failed && scan.CanWrite && lastBatch?.Result is ("verified" or "skipped")) ShowCurrent();
    }
    void Populate(Preset? draft = null)
    {
        loading = true;
        Heading.Text = T("对话配置", "Thread settings");
        ProjectLabel.Text = T("项目", "Projects");
        PresetLabel.Text = T("本地预设", "Local presets");
        Guide.Content = T("快速上手", "Quick tour");
        History.Content = T("操作记录", "History");
        SwitchLanguage.Content = T("English", "中文");
        Refresh.Content = T("刷新", "Refresh");
        Pick.Content = T("选中可改项", "Select eligible");
        Clear.Content = T("清空", "Clear");
        Search.ToolTip = SearchHint.Text = T("搜索对话或项目", "Search conversations or projects");
        AutomationProperties.SetName(Search, Search.ToolTip.ToString());
        Search.Text = "";
        Save.Content = T("保存预设", "Save preset");
        Delete.Content = T("删除", "Delete");
        PresetName.ToolTip = T("输入新名称可另存为，使用原名会覆盖同名预设", "A new name saves a copy. Reusing a name replaces that preset.");
        Bind.Content = T("关联当前账号", "Link to account");
        ModelLabel.Text = T("模型", "Model");
        EffortLabel.Text = T("推理强度", "Reasoning effort");
        SpeedLabel.Text = T("速度", "Speed");
        string[] columns = [T("选", "Pick"), T("锁", "Lock"), T("线程名称", "Thread"), T("项目", "Project"),
            ModelLabel.Text, T("强度", "Effort"), SpeedLabel.Text];
        for (int i = 0; i < columns.Length; i++) Table.Columns[i].Header = columns[i];
        Scope.ItemsSource = new[] { T("未归档", "Active"), T("已归档", "Archived"), T("子线程", "Children"), T("全部记录", "All records") };
        Scope.SelectedIndex = 0;
        Quick.ItemsSource = new[] { T("全部", "All"), "Fast", T("高强度", "High+"), T("待核实", "Review"), T("已选", "Selected"),
            T("近 7 天", "Last 7 days"), T("近 30 天", "Last 30 days"), T("置顶", "Pinned") };
        Quick.SelectedIndex = 0;
        Models.ItemsSource = scan.Items.GroupBy(i => i.Model).OrderBy(g => g.Key).Select(g => new Choice(g.Key, $"{g.Key} ({g.Count()})"))
            .Prepend(new Choice("", T("全部模型", "All models"))).ToList();
        Models.SelectedIndex = 0;
        Projects.ItemsSource = scan.Items.GroupBy(i => i.ProjectId).OrderBy(g => g.First().Project)
            .Select(g => new Choice(g.Key, $"{g.First().Project}  ·  {g.Count()}"))
            .Prepend(new Choice("", T("全部项目", "All projects"))).ToList();
        Projects.SelectedIndex = 0;
        string keep = T("保持原有", "Keep current");
        Model.ItemsSource = scan.Models.Select(x => x.Id).Prepend(keep).ToList();
        Effort.ItemsSource = scan.Models.SelectMany(x => x.Efforts).Concat(["low", "medium", "high"]).Distinct().Order().Prepend(keep).ToList();
        Speed.ItemsSource = new[] { keep, "Normal", "Fast" };
        var linked = prefs.Rules.GetValueOrDefault(scan.Login.Key);
        var selected = draft ?? prefs.Profiles.FirstOrDefault(x => x.Name == linked) ?? new Preset(T("自定义", "Custom"));
        Presets.ItemsSource = prefs.Profiles.ToList();
        Presets.SelectedItem = prefs.Profiles.FirstOrDefault(p => p.Name == selected.Name);
        SetPreset(selected);
        loading = false;
        Status();
        Filter();
    }
    void Filter()
    {
        if (loading) return;
        var q = Search.Text.Trim();
        var model = (Models.SelectedItem as Choice)?.Id;
        var pid = (Projects.SelectedItem as Choice)?.Id;
        var now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        bool Display(Item i)
        {
            if (Quick.SelectedIndex == 4) return i.Pick;
            if (Scope.SelectedIndex switch { 0 => !i.Active || i.Archived, 1 => !i.Archived, 2 => i.Parent == "", _ => false }) return false;
            if ((Projects.SelectedIndex > 0 && i.ProjectId != pid) || (Models.SelectedIndex > 0 && i.Model != model) ||
                !(i.Title + " " + i.Project).Contains(q, StringComparison.CurrentCultureIgnoreCase)) return false;
            return Quick.SelectedIndex switch
            {
                1 => i.Speed == "Fast", 2 => i.Effort is "high" or "xhigh" or "max" or "ultra" or "persistent",
                3 => !i.Consistent, 5 => now - i.Updated <= 7 * 86400, 6 => now - i.Updated <= 30 * 86400, 7 => i.Pinned, _ => true
            };
        }
        shown = scan.Items.Where(Display).ToList();
        Table.ItemsSource = shown;
        Empty.Text = shown.Count == 0 ? T("没有匹配的对话", "No matching conversations") : "";
        UpdateCount();
    }
    void UpdateCount()
    {
        int chosen = scan.Items.Count(i => i.Pick);
        Count.Text = T($"显示 {shown.Count} 条  ·  已选 {chosen} 条  ·  锁定和未知速度的对话会跳过",
            $"{shown.Count} visible  ·  {chosen} selected  ·  Locked and unknown speeds are skipped");
        Preview.Content = T($"预览 {chosen} 条", $"Preview {chosen}");
        Preview.IsEnabled = chosen > 0;
    }
    void SelectRow(object sender, RoutedEventArgs e)
    {
        if (Quick.SelectedIndex == 4) Filter(); else UpdateCount();
    }
    void LockRow(object sender, RoutedEventArgs e)
    {
        if (((CheckBox)sender).DataContext is not Item i) return;
        if (i.Locked) prefs.Locked.Add(i.Id); else prefs.Locked.Remove(i.Id);
        SaveSettings();
        UpdateUndo();
    }
    void SetPreset(Preset p)
    {
        PresetName.Text = p.Name;
        foreach (var (picker, value) in new[] { (Model, p.Model), (Effort, p.Effort), (Speed, p.Speed) })
        {
            if (value != "" && !picker.Items.Contains(value))
                picker.ItemsSource = picker.Items.Cast<string>().Append(value).ToList();
            picker.SelectedIndex = value == "" ? 0 : picker.Items.IndexOf(value);
        }
    }
    Preset Draft()
    {
        string Value(ComboBox c) => c.SelectedIndex > 0 ? c.SelectedItem?.ToString() ?? "" : "";
        return new(PresetName.Text.Trim(), Value(Model), Value(Effort), Value(Speed));
    }
    bool Confirm(string text) => MessageBox.Show(this, text, Title, MessageBoxButton.YesNo, MessageBoxImage.Question,
        MessageBoxResult.No) == MessageBoxResult.Yes;
    bool SaveProfile()
    {
        var p = Draft();
        if (p.Name == "") { PresetName.Focus(); return false; }
        int n = prefs.Profiles.FindIndex(x => x.Name == p.Name);
        if (n < 0) prefs.Profiles.Add(p); else prefs.Profiles[n] = p;
        SaveSettings();
        Presets.ItemsSource = prefs.Profiles.ToList();
        Presets.SelectedItem = p;
        Notice.Text = T("已保存本地预设，未修改对话。", "Saved locally. No thread changes.");
        return true;
    }
    void DeleteProfile()
    {
        if (Presets.SelectedItem is not Preset p || !Confirm(T("删除本机预设 ", "Delete local preset ") + p.Name + "?")) return;
        prefs.Profiles.Remove(p);
        foreach (string key in prefs.Rules.Where(x => x.Value == p.Name).Select(x => x.Key).ToList()) prefs.Rules.Remove(key);
        SaveSettings();
        Presets.ItemsSource = prefs.Profiles.ToList();
        SetPreset(new(T("自定义", "Custom")));
    }
    void BindProfile()
    {
        if (scan.Login.Key == "" || Account.Read(Local.Home).Key != scan.Login.Key)
        {
            Notice.Text = T("账号已变化，请刷新后重试。", "Account changed. Refresh and try again.");
            return;
        }
        if (!SaveProfile()) return;
        if (prefs.Rules.GetValueOrDefault(scan.Login.Key) == Draft().Name)
        {
            prefs.Rules.Remove(scan.Login.Key);
            Notice.Text = T("已解除关联。", "Preset unlinked.");
        }
        else
        {
            prefs.Rules[scan.Login.Key] = Draft().Name;
            Notice.Text = T("换回此账号时自动选中该预设。再次点击可解除关联。", "Auto-select on this login. Click again to unlink.");
        }
        SaveSettings();
    }
    void SelectCli()
    {
        var choose = new OpenFileDialog { Title = T("仅选择可信的官方 codex.exe", "Choose the official Codex CLI only"),
            Filter = "Codex CLI|codex.exe", CheckFileExists = true };
        if (choose.ShowDialog(this) == true && Path.GetFileName(choose.FileName).Equals("codex.exe", StringComparison.OrdinalIgnoreCase))
        {
            binary = choose.FileName;
            Status();
        }
    }
}
