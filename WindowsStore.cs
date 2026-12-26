// Local scanner. This is the only class that opens the live SQLite database.
using Microsoft.Data.Sqlite;
using System;
using System.Collections.Generic;
using System.IO;
using System.Globalization;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using ZstdSharp;

namespace ThreadGear;

sealed class Preferences
{
    public bool English { get; set; } = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName != "zh";
    public bool Seen { get; set; }
    public List<Preset> Profiles { get; set; } =
        [new("Economy", Effort: "low", Speed: "Normal"), new("Balanced", Effort: "medium"), new("Deep", Effort: "high")];
    public Dictionary<string, string> Rules { get; set; } = [];
    public HashSet<string> Locked { get; set; } = [];
}
static class Local
{
    public static string Text(this JsonNode? value, string name) =>
        value?[name] is JsonValue v && v.TryGetValue<string>(out var s) ? s : "";
    public static JsonArray Array(this JsonNode? value, string name) => value?[name] as JsonArray ?? [];
    public static JsonObject Object(string path)
    {
        try
        {
            if (new FileInfo(path).Length < 64 * 1024 * 1024)
                return JsonNode.Parse(File.ReadAllBytes(path)) as JsonObject ?? new();
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
        return new();
    }
    public static void Save<T>(string path, T value)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        using (var fs = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            JsonSerializer.Serialize(fs, value);
            fs.Flush(true);
        }
        File.Move(temp, path, true);
    }
    public static string Hash(string text) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(text)));
    public static string Home => Path.GetFullPath(Environment.GetEnvironmentVariable("CODEX_HOME") is { Length: > 0 } s
        ? s : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".codex"));
    // Use one folder for settings, history and the writer lock. Never move live user data.
    public static string ResolveFolder(string root)
    {
        var current = Path.Combine(root, "ThreadGear");
        var legacy = Path.Combine(root, "Codex Profile Manager");
        return !Directory.Exists(current) && Directory.Exists(legacy) ? legacy : current;
    }
    public static string Folder { get; } = ResolveFolder(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData));
}

record Account(string Key = "", string User = "", string Plan = "")
{
    public static Account Read(string home)
    {
        var tokens = Local.Object(Path.Combine(home, "auth.json"))["tokens"] as JsonObject;
        foreach (var name in new[] { "access_token", "id_token" })
        {
            try
            {
                var parts = tokens.Text(name).Split('.');
                if (parts.Length != 3) continue;
                var part = parts[1].Replace('-', '+').Replace('_', '/');
                var doc = JsonNode.Parse(Convert.FromBase64String(part.PadRight((part.Length + 3) / 4 * 4, '=')));
                if (doc?["exp"]?.GetValue<long>() is not long exp ||
                    exp <= DateTimeOffset.UtcNow.ToUnixTimeSeconds() + 30) continue;
                var meta = doc["https://api.openai.com/auth"];
                string user = meta.Text("chatgpt_user_id"), team = meta.Text("chatgpt_account_id");
                if (user == "" || team == "" || team != tokens.Text("account_id")) continue;
                return new(Local.Hash(user + "|" + team), Local.Hash(user), meta.Text("chatgpt_plan_type"));
            }
            catch (Exception e) when (e is FormatException or JsonException or InvalidOperationException) { }
        }
        return new();
    }
}

record Option(string Id, string[] Efforts, bool Fast)
{
    public static Option Parse(JsonNode? node, bool api) =>
        new(node.Text(api ? "model" : "slug"),
            node.Array(api ? "supportedReasoningEfforts" : "supported_reasoning_levels")
                .Select(x => x.Text(api ? "reasoningEffort" : "effort")).Where(x => x != "").ToArray(),
            node.Array(api ? "serviceTiers" : "service_tiers").Any(x => x.Text("id") == "priority"));
}

record Preset(string Name, string Model = "", string Effort = "", string Speed = "");
record Values(string Model, string Effort, string Tier)
{
    [JsonIgnore]
    public string Speed => Tier switch { "priority" => "Fast", "default" => "Normal", _ => "?" };
    [JsonIgnore]
    public string Label => $"{Model} · {Effort} · {Speed}";
    public Values With(Preset p) => new(p.Model == "" ? Model : p.Model, p.Effort == "" ? Effort : p.Effort,
        p.Speed switch { "Fast" => "priority", "Normal" => "default", "" => Tier, _ => "" });
    public bool Allowed(IEnumerable<Option> models) => models.Any(o =>
        Model != "" && o.Id == Model && o.Efforts.Contains(Effort) &&
        (Tier == "default" || (Tier == "priority" && o.Fast)));
}

record Item(string Id, string Name, string Parent, string ProjectId, string Project, bool Active, bool Archived,
    bool Pinned, long Updated, Values Current, bool Consistent, string Fingerprint)
{
    public bool Eligible => Active && !Archived && Parent == "" && Consistent && Guid.TryParseExact(Id, "D", out _);
    public bool Pick { get; set; }
    public bool Locked { get; set; }
    public string Title => (Pinned ? "★ " : "") + Name + (Parent.Length == 0 ? "" : "  ↳ " + Parent);
    public string Model => Current.Model;
    public string Effort => Current.Effort;
    public string Speed => Current.Speed;
}

record Listing(List<Item> Items, List<Option> Models, bool CanWrite, Account Login);

sealed class Store : IDisposable
{
    readonly string home;
    readonly SqliteConnection db;
    public Store(string folder)
    {
        home = Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder));
        db = Connect(Path.Combine(home, "state_5.sqlite"), SqliteOpenMode.ReadOnly);
    }
    static SqliteConnection Connect(string path, SqliteOpenMode mode)
    {
        var con = new SqliteConnection(new SqliteConnectionStringBuilder
        {
            DataSource = path, Mode = mode, Pooling = false, DefaultTimeout = 3
        }.ToString());
        con.Open();
        return con;
    }
    public void Dispose() => db.Dispose();
    public bool Compatible()
    {
        try
        {
            using var cmd = db.CreateCommand();
            cmd.CommandText = "SELECT max(version)=64 AND min(success)=1 FROM _sqlx_migrations";
            return cmd.ExecuteScalar() is long n && n == 1;
        }
        catch (SqliteException) { return false; }
    }
    public void Backup(string file)
    {
        if (!Compatible() || File.Exists(file)) throw new InvalidOperationException("Backup refused");
        using var dest = Connect(file, SqliteOpenMode.ReadWriteCreate);
        db.BackupDatabase(dest);
        using var check = dest.CreateCommand();
        check.CommandText = "PRAGMA journal_mode=DELETE";
        if (check.ExecuteScalar() as string != "delete") throw new InvalidDataException("Snapshot journal mode");
        check.CommandText = "PRAGMA integrity_check";
        if (check.ExecuteScalar() as string != "ok") throw new InvalidDataException("Backup integrity");
    }

    // Never follow a rollout reference to another directory, junction or network share.
    Values? LastEvent(string id, string file)
    {
        try
        {
            if (!Path.IsPathFullyQualified(file)) return null;
            file = Path.GetFullPath(file);
            if (file.StartsWith(@"\\?\", StringComparison.Ordinal)) file = file[4..];
            if (file.StartsWith(@"\\") || !file.StartsWith(home + Path.DirectorySeparatorChar,
                    StringComparison.OrdinalIgnoreCase)) return null;
            var rel = Path.GetRelativePath(home, file);
            var parts = rel.Split(Path.DirectorySeparatorChar);
            if (parts.Length < 2 || parts[0] is not ("sessions" or "archived_sessions") || rel.Contains(':')) return null;
            var parent = home;
            foreach (var piece in parts.SkipLast(1))
            {
                parent = Path.Combine(parent, piece);
                if (File.GetAttributes(parent).HasFlag(FileAttributes.ReparsePoint)) return null;
            }
            if (!File.Exists(file)) file += ".zst";
            bool compressed = file.EndsWith(".jsonl.zst", StringComparison.Ordinal);
            if (!compressed && !file.EndsWith(".jsonl", StringComparison.Ordinal)) return null;
            const long limit = 512L << 20;
            if (File.GetAttributes(file).HasFlag(FileAttributes.ReparsePoint)) return null;
            using var raw = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            if (raw.Length > limit) return null;
            using Stream input = compressed ? new DecompressionStream(raw) : raw;
            Values? last = null;
            var line = System.Buffers.ArrayPool<byte>.Shared.Rent(1024 * 1024);
            var block = System.Buffers.ArrayPool<byte>.Shared.Rent(65536);
            try
            {
                int length = 0;
                long total = 0;
                bool skip = false;
                void Process()
                {
                    if (skip || length == 0) return;
                    var bytes = line.AsSpan(0, length);
                    if (bytes.IndexOf("\"thread_settings_applied\""u8) < 0) return;
                    var doc = JsonNode.Parse(bytes);
                    var p = doc?["payload"];
                    if (doc.Text("type") != "event_msg" || p.Text("type") != "thread_settings_applied" ||
                        p.Text("thread_id") != id) return;
                    var s = p?["thread_settings"];
                    last = new(s.Text("model"), s.Text("reasoning_effort"), s.Text("service_tier"));
                }
                int n;
                while ((n = input.Read(block)) != 0)
                {
                    total += n;
                    if (total > limit) return null;
                    int pos = 0;
                    while (pos < n)
                    {
                        int end = Array.IndexOf(block, (byte)10, pos, n - pos);
                        int count = (end < 0 ? n : end) - pos;
                        if (!skip)
                        {
                            int take = Math.Min(line.Length - length, count);
                            Buffer.BlockCopy(block, pos, line, length, take);
                            length += take;
                            if (length >= 240 && line.AsSpan(0, 240).IndexOf("\"thread_settings_applied\""u8) < 0) skip = true;
                            if (!skip && take != count) return null;
                        }
                        if (end < 0) break;
                        Process();
                        skip = false;
                        length = 0;
                        pos = end + 1;
                    }
                }
                Process();
            }
            finally
            {
                System.Buffers.ArrayPool<byte>.Shared.Return(line, true);
                System.Buffers.ArrayPool<byte>.Shared.Return(block, true);
            }
            return last;
        }
        catch (Exception e) when (e is not OutOfMemoryException) { return null; }
    }

    public Listing Read(string? only = null, HashSet<string>? subset = null)
    {
        var names = new Dictionary<string, string>();
        var edges = new Dictionary<string, string>();
        var info = Local.Object(Path.Combine(home, ".codex-global-state.json"));
        var projects = info["local-projects"] as JsonObject ?? new();
        var assignments = info["thread-project-assignments"] as JsonObject ?? new();
        var pinned = info.Array("pinned-thread-ids").Select(p => p?.ToString()).ToHashSet();
        var standalone = info.Array("projectless-thread-ids").Select(p => p?.ToString()).ToHashSet();
        var index = Path.Combine(home, "session_index.jsonl");
        if (only == null && File.Exists(index))
            foreach (var line in File.ReadLines(index))
            {
                try
                {
                    var entry = JsonNode.Parse(line);
                    if (entry.Text("thread_name").Trim() != "") names[entry.Text("id")] = entry.Text("thread_name");
                }
                catch (JsonException) { }
            }
        using var cmd = db.CreateCommand();
        cmd.CommandText = "SELECT child_thread_id,parent_thread_id FROM thread_spawn_edges";
        using (var edge = cmd.ExecuteReader())
            while (edge.Read()) edges[edge.GetString(0)] = edge.GetString(1);
        cmd.CommandText = """
            SELECT id,name,attached_thread_parent_id,project_id,cwd,archived,is_pinned,updated_at,model,
                   reasoning_effort,rollout_path,source,model_provider,
                   preview <> '' AND source IN ('cli','vscode','{"custom":"atlas"}','{"custom":"chatgpt"}') AS active
              FROM threads
            """ + (only == null ? " ORDER BY updated_at_ms DESC" : " WHERE id=$id");
        if (only != null) cmd.Parameters.AddWithValue("$id", only);
        var rows = new List<Item>();
        var roots = projects.SelectMany(p => p.Value.Array("rootPaths").Select(root =>
            (root: Path.TrimEndingDirectorySeparator(root?.ToString() ?? ""), key: p.Key)))
            .Where(x => Path.IsPathFullyQualified(x.root)).OrderByDescending(x => x.root.Length).ToList();
        using (var r = cmd.ExecuteReader())
        {
            string Field(string key) => r[key] is DBNull ? "" : r[key].ToString() ?? "";
            while (r.Read())
            {
                string id = Field("id"), parent = Field("attached_thread_parent_id"), cwd = Field("cwd");
                if (subset != null && !subset.Contains(id)) continue;
                if (parent == "") parent = edges.GetValueOrDefault(id, "");
                if (!string.IsNullOrWhiteSpace(Field("name"))) names[id] = Field("name");
                string pid = assignments[id].Text("projectId");
                if (pid == "") pid = Field("project_id");
                if (pid == "" && !standalone.Contains(id))
                {
                    if (parent != "") pid = assignments[parent].Text("projectId");
                    if (pid == "")
                    {
                        var matches = roots.Where(x => string.Equals(x.root, cwd, StringComparison.OrdinalIgnoreCase)
                            || cwd.StartsWith(x.root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                            .Take(2).ToArray();
                        if (matches.Length > 0 && (matches.Length < 2 || matches[0].root.Length > matches[1].root.Length))
                            pid = matches[0].key;
                    }
                }
                string project = projects[pid].Text("name");
                if (project == "") project = pid == "" ? "—" : pid;
                var ev = LastEvent(id, Field("rollout_path"));
                var current = new Values(Field("model"), Field("reasoning_effort"), ev?.Tier ?? "");
                string fingerprint = Local.Hash(JsonSerializer.Serialize(new[] { id, Field("name"), parent, Field("project_id"),
                    cwd, Field("archived"), Field("source"), Field("rollout_path"), Field("model_provider") }));
                rows.Add(new(id, names.GetValueOrDefault(id, "… " + id[Math.Max(0, id.Length - 6)..]), parent, pid, project,
                    Field("active") == "1" && parent == "", Field("archived") != "0", Field("is_pinned") == "1" || pinned.Contains(id),
                    long.TryParse(Field("updated_at"), out var stamp) ? stamp : 0, current, current == ev && current.Speed != "?", fingerprint));
            }
        }
        var models = Local.Object(Path.Combine(home, "models_cache.json")).Array("models")
            .Select(o => Option.Parse(o, false)).Where(o => o.Id != "").DistinctBy(o => o.Id).ToList();
        return new(rows.Select(i => i.Parent == "" ? i : i with { Parent = names.GetValueOrDefault(i.Parent, "…") })
            .OrderByDescending(i => i.Pinned).ToList(), models, Compatible(), Account.Read(home));
    }
}
