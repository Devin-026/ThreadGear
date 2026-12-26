using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading;

namespace ThreadGear;

record Change(string Id, string Fingerprint, Values Before, Values After)
{
    public string Status { get; set; } = "planned";
    public Change Reverse() => new(Id, Fingerprint, After, Before);
}
record Batch(string AccountKey, DateTimeOffset Date, List<Change> Items)
{
    public string Result { get; set; } = "prepared";
    public DateTimeOffset? RetryOf { get; set; }
    public bool IsUndo { get; set; }
    public string? BackupDay { get; set; }
    public string? DatabaseKey { get; set; }
    public bool CleanupPending { get; set; }
    public List<Change> VerifiedUndo(HashSet<string> locked) => Items.AsEnumerable().Reverse()
        .Where(c => c.Status == "verified" && !locked.Contains(c.Id)).Select(c => c.Reverse()).ToList();
    public IEnumerable<Change> Undo() => Items.AsEnumerable().Reverse()
        .Where(c => c.Status is "verified" or "uncertain" or "sent").Select(c => c.Reverse());
    public static IEnumerable<Batch> History(string root, string? key)
    {
        if (key == "" || !Directory.Exists(root)) yield break;
        foreach (var dir in Directory.EnumerateDirectories(root))
        {
            if (Path.GetFileName(dir).StartsWith("Daily-", StringComparison.Ordinal)) continue;
            Batch? b;
            try { b = JsonSerializer.Deserialize<Batch>(File.ReadAllBytes(Path.Combine(dir, "batch.json"))); }
            catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException) { continue; }
            if (b != null && (key == null || b.AccountKey == key) && b.Items != null) yield return b;
        }
    }
}

// Recheck only the fields the original request changed. A retry, in contrast,
// requires the complete original tuple, identity, fingerprint and capabilities.
enum CurrentResult { Matches, Overridden, Busy, Conflict, Review, Other }

static class FollowUp
{
    public static CurrentResult Check(this Change c, Item? row)
    {
        if (row is not { Eligible: true } || row.Id != c.Id) return CurrentResult.Review;
        if (c.Status is not ("busy" or "verified"))
            return c.Status switch
            {
                "conflict" => CurrentResult.Conflict,
                "sent" or "uncertain" or "planned" => CurrentResult.Review,
                _ => CurrentResult.Other
            };
        var live = row.Current;
        if ((c.Before.Model == c.After.Model || live.Model == c.After.Model) &&
            (c.Before.Effort == c.After.Effort || live.Effort == c.After.Effort) &&
            (c.Before.Tier == c.After.Tier || live.Tier == c.After.Tier)) return CurrentResult.Matches;
        if (c.Status == "verified") return CurrentResult.Overridden;
        return live == c.Before ? CurrentResult.Busy : CurrentResult.Conflict;
    }

    public static List<Change> Retry(this Batch b, Listing scan, HashSet<string> locked, string dbKey)
    {
        if (!scan.CanWrite || string.IsNullOrEmpty(b.AccountKey) || b.AccountKey != scan.Login.Key ||
            b.DatabaseKey != dbKey) return [];
        var result = new List<Change>();
        foreach (var c in b.Items)
        {
            var row = scan.Items.FirstOrDefault(r => r.Id == c.Id);
            if (row is not { Eligible: true } || row.Locked || locked.Contains(c.Id) ||
                row.Fingerprint != c.Fingerprint || row.Current != c.Before ||
                c.Check(row) is not (CurrentResult.Busy or CurrentResult.Overridden) ||
                !c.Before.Allowed(scan.Models) || !c.After.Allowed(scan.Models)) continue;
            result.Add(new(c.Id, c.Fingerprint, c.Before, c.After));
        }
        return result;
    }
}

interface IService : IDisposable
{
    void Verify(Account expected);
    List<Option> Capabilities();
    Values Settings(string id);
    void Apply(Change c);
}

// One private child per session. Only the user's explicitly selected Codex executable is launched.
sealed class Service : IService
{
    readonly string home;
    readonly Process process;
    int counter;
    bool closed;
    public Service(string home, string binary)
    {
        this.home = home;
        if (!Path.IsPathFullyQualified(binary) || !File.Exists(binary) ||
            !Path.GetFileName(binary).Equals(OperatingSystem.IsWindows() ? "codex.exe" : "codex",
                StringComparison.OrdinalIgnoreCase)) throw new ArgumentException("Select the Codex CLI");
        var info = new ProcessStartInfo(binary)
        {
            WorkingDirectory = home, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true,
            StandardOutputEncoding = new UTF8Encoding(false), StandardInputEncoding = new UTF8Encoding(false)
        };
        info.ArgumentList.Add("app-server");
        info.ArgumentList.Add("--stdio");
        info.Environment.Clear();
        foreach (var key in new[] { "SystemRoot", "TEMP", "TMP", "TMPDIR", "USERPROFILE", "LOCALAPPDATA", "APPDATA", "PATH" })
            if (Environment.GetEnvironmentVariable(key) is string value) info.Environment[key] = value;
        info.Environment["CODEX_HOME"] = home;
        info.Environment["HOME"] = OperatingSystem.IsWindows() ? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) : home;
        process = Process.Start(info) ?? throw new IOException("Unable to launch Codex");
        try
        {
            process.BeginErrorReadLine();
            Call("initialize", new { clientInfo = new { name = "threadgear", version = "1.4.0" },
                capabilities = new { experimentalApi = true } });
            Send(new { method = "initialized" });
        }
        catch { Dispose(); throw; }
    }
    void Send(object value)
    {
        process.StandardInput.WriteLine(JsonSerializer.Serialize(value));
        process.StandardInput.Flush();
    }
    internal JsonObject Call(string method, object? payload = null)
    {
        int id = ++counter;
        Send(new { method, id, @params = payload ?? new { } });
        using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(30));
        while (true)
        {
            var line = process.StandardOutput.ReadLineAsync(limit.Token).AsTask().GetAwaiter().GetResult();
            if (line == null || line.Length > 32 * 1024 * 1024) throw new IOException("Service closed");
            if (JsonNode.Parse(line) is not JsonObject msg) continue;
            if (msg["method"] != null)
            {
                if (msg["id"] != null) Send(new { id = msg["id"], error = new { code = -32601, message = "Unsupported request" } });
                continue;
            }
            if (msg["id"]?.ToString() != id.ToString()) continue;
            if (msg["error"] is JsonObject error)
            {
                var text = error.Text("message").ToLowerInvariant();
                if (text.Contains("active writer") || text.Contains("already loaded")) throw new BusyException();
                throw new InvalidDataException("Rejected " + method);
            }
            return msg["result"] as JsonObject ?? throw new InvalidDataException("Malformed service response");
        }
    }
    public void Verify(Account expected)
    {
        if (expected.Key == "" || Account.Read(home).Key != expected.Key) throw new InvalidOperationException("Account changed");
        string user = Call("account/read", new { refreshToken = false }).Text("userId");
        if (user == "" || Local.Hash(user) != expected.User) throw new InvalidOperationException("Account mismatch");
    }
    public Values Settings(string id)
    {
        var result = Call("thread/resume", new { threadId = id, excludeTurns = true });
        if (result["thread"].Text("id") != id || result["thread"]?["status"].Text("type") != "idle")
            throw new BusyException();
        return new(result.Text("model"), result.Text("reasoningEffort"), result.Text("serviceTier"));
    }
    public List<Option> Capabilities()
    {
        var list = new List<Option>();
        var args = new JsonObject { ["limit"] = 100 };
        for (int page = 0; page < 8; page++)
        {
            var response = Call("model/list", args);
            list.AddRange(response.Array("data").Where(v => v?["hidden"]?.GetValue<bool>() != true)
                .Select(v => Option.Parse(v, true)));
            if (response.Text("nextCursor") == "") break;
            args["cursor"] = response.Text("nextCursor");
        }
        return list;
    }
    public void Apply(Change c)
    {
        var patch = new JsonObject { ["threadId"] = c.Id };
        if (c.After.Model != c.Before.Model) patch["model"] = c.After.Model;
        if (c.After.Effort != c.Before.Effort) patch["effort"] = c.After.Effort;
        if (c.After.Tier != c.Before.Tier) patch["serviceTier"] = c.After.Tier;
        Call("thread/settings/update", patch);
    }
    public void Dispose()
    {
        if (closed) return;
        closed = true;
        try
        {
            process.StandardInput.Close();
            if (!process.WaitForExit(3000)) process.Kill();
        }
        catch (InvalidOperationException) { }
        finally { process.Dispose(); }
    }
}
sealed class BusyException : Exception { }

sealed class Engine(string home, string root, Account account, Func<IService> open)
{
    static bool Matches(Store db, Change change, Values expected)
    {
        var row = db.Read(change.Id).Items.SingleOrDefault();
        return row is { Eligible: true } && row.Fingerprint == change.Fingerprint && row.Current == expected;
    }

    public Batch Run(List<Change> items, HashSet<string> locked, DateTimeOffset? retryOf = null, bool undo = false)
    {
        if (account.Key == "" || items.Count == 0 || items.Select(c => c.Id).Distinct().Count() != items.Count ||
            items.Any(c => !Guid.TryParseExact(c.Id, "D", out _) || locked.Contains(c.Id) ||
                c.Status != "planned" || c.Before == c.After)) throw new InvalidOperationException("Invalid batch");
        Directory.CreateDirectory(root);
        using var guard = File.Open(Path.Combine(root, "engine.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None);
        using var db = new Store(home);
        if (!db.Compatible()) throw new InvalidOperationException("Unsupported schema");
        if (retryOf != null)
        {
            string key = DailyBackup.DatabaseKey(home);
            var previous = Batch.History(root, null).Where(b => b.DatabaseKey == key)
                .OrderByDescending(b => b.Date).FirstOrDefault();
            if (previous == null || previous.AccountKey != account.Key || previous.Date != retryOf)
                throw new InvalidOperationException("More recent batch found");
            var allowed = previous.Retry(db.Read(subset: items.Select(c => c.Id).ToHashSet()), locked, key);
            if (!items.All(c => allowed.Contains(c))) throw new InvalidOperationException("Stale retry");
        }
        var folder = Path.Combine(root, Guid.NewGuid().ToString());
        Directory.CreateDirectory(folder);
        var batch = new Batch(account.Key, DateTimeOffset.Now, items) { DatabaseKey = DailyBackup.DatabaseKey(home), RetryOf = retryOf, IsUndo = undo };
        void Save() => Local.Save(Path.Combine(folder, "batch.json"), batch);
        Save();
        var sent = new List<Change>();
        try
        {
            using (var api = open())
            {
                api.Verify(account);
                var caps = api.Capabilities();
                foreach (var c in items)
                {
                    if (!c.Before.Allowed(caps) || !c.After.Allowed(caps)) { c.Status = "unsupported"; continue; }
                    if (!Matches(db, c, c.Before)) { c.Status = "conflict"; continue; }
                    api.Verify(account);
                    Values live;
                    try { live = api.Settings(c.Id); }
                    catch (BusyException) { c.Status = "busy"; continue; }
                    if (live != c.Before || !Matches(db, c, c.Before)) { c.Status = "conflict"; continue; }
                    if (batch.BackupDay == null)
                    {
                        var backup = new DailyBackup(root, home, DateOnly.FromDateTime(DateTime.Now));
                        try { backup.Ensure(db); }
                        catch { batch.Result = "backup failed"; throw; }
                        batch.BackupDay = backup.Day;
                        try { backup.Prune(); }
                        catch { batch.CleanupPending = true; }
                        try { live = api.Settings(c.Id); }
                        catch (BusyException) { c.Status = "busy"; continue; }
                        if (live != c.Before || !Matches(db, c, c.Before)) { c.Status = "conflict"; continue; }
                    }
                    api.Verify(account);
                    c.Status = "sent";
                    Save();
                    sent.Add(c);
                    api.Apply(c);
                    if (api.Settings(c.Id) != c.After) throw new InvalidDataException("Live mismatch");
                }
            }
            if (sent.Count > 0)
            {
                using var check = open();
                foreach (var c in sent)
                {
                    check.Verify(account);
                    if (check.Settings(c.Id) != c.After || !Matches(db, c, c.After)) throw new InvalidDataException("Readback mismatch");
                    c.Status = "verified";
                }
            }
            batch.Result = sent.Count == items.Count ? "verified" : "skipped";
        }
        catch
        {
            if (batch.Result != "backup failed") batch.Result = "failed";
            foreach (var c in sent.AsEnumerable().Reverse())
            {
                c.Status = "uncertain";
                try
                {
                    using (var restore = open())
                    {
                        restore.Verify(account);
                        var live = restore.Settings(c.Id);
                        if (live != c.Before)
                        {
                            if (live != c.After || !Matches(db, c, c.After)) continue;
                            restore.Verify(account);
                            restore.Apply(c.Reverse());
                        }
                    }
                    using var check = open();
                    check.Verify(account);
                    if (check.Settings(c.Id) == c.Before && Matches(db, c, c.Before)) c.Status = "reverted";
                }
                catch { /* Leave uncertain for manual review. Never overwrite a third value. */ }
            }
        }
        Save();
        return batch;
    }
}
