// Standalone tests only. These SQL writes never ship in the application.
using Microsoft.Data.Sqlite;
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using ZstdSharp;

namespace ThreadGear;

static class Checks
{
    static readonly Account Login = new("test-only");
    static readonly Values Initial = new("gpt-6.3-astra", "low", "default");
    static readonly Values Target = new("gpt-6.1-sol", "high", "priority");
    static void Require(bool ok, string what)
    {
        if (!ok) throw new Exception(what);
        Console.WriteLine("PASS " + what);
    }
    static void Main(string[] args)
    {
        var folder = Directory.CreateTempSubdirectory("threadgear-checks-");
        try
        {
            Synthetic(folder.FullName);
            if (args.Length == 1) Integration(Directory.CreateDirectory(Path.Combine(folder.FullName, "isolated")).FullName, args[0]);
        }
        finally { folder.Delete(true); }
    }

    static void Synthetic(string home)
    {
        var data = Path.Combine(home, "app-data");
        Require(Local.ResolveFolder(data) == Path.Combine(data, "ThreadGear"), "fresh install data folder");
        var legacy = Path.Combine(data, "Codex Profile Manager");
        Directory.CreateDirectory(legacy);
        var old = Path.Combine(legacy, "settings.json");
        File.WriteAllText(old, """{"English":true,"Seen":true,"Profiles":[{"Name":"Plus","Effort":"low","Speed":"Normal"}],"Rules":{"user":"Plus"},"Locked":["protected"]}""");
        var original = File.ReadAllBytes(old);
        var existing = Local.ResolveFolder(data);
        var prefs = JsonSerializer.Deserialize<Preferences>(File.ReadAllBytes(Path.Combine(existing, "settings.json")))!;
        Require(existing == legacy && prefs.Seen && prefs.Profiles.Single().Name == prefs.Rules["user"] &&
            prefs.Locked.Contains("protected") && original.SequenceEqual(File.ReadAllBytes(old)), "legacy preferences and locks");
        Local.Save(Path.Combine(legacy, "History", "demo", "batch.json"), new Batch("user", DateTimeOffset.Now, []));
        Require(Batch.History(Path.Combine(existing, "History"), "user").Count() == 1, "legacy history");
        var path = Path.Combine(home, "state_5.sqlite");
        var dir = Directory.CreateDirectory(Path.Combine(home, "sessions")).FullName;
        using var db = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString());
        db.Open();
        using var cmd = db.CreateCommand();
        void Exec(string sql) { cmd.CommandText = sql; cmd.ExecuteNonQuery(); }
        Exec("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE threads (id TEXT PRIMARY KEY,name TEXT,attached_thread_parent_id TEXT,project_id TEXT,
                cwd TEXT,archived INT,is_pinned INT,updated_at INT,updated_at_ms INT,model TEXT,
                reasoning_effort TEXT,rollout_path TEXT,source TEXT,model_provider TEXT,preview TEXT);
            CREATE TABLE _sqlx_migrations(version INT, success INT);
            INSERT INTO _sqlx_migrations VALUES(64,1);
            CREATE TABLE thread_spawn_edges(child_thread_id TEXT,parent_thread_id TEXT);
            """);
        string one = Guid.NewGuid().ToString(), two = Guid.NewGuid().ToString(), three = Guid.NewGuid().ToString();
        string Ev(string id, Values v) => JsonSerializer.Serialize(new { type = "event_msg",
            payload = new { type = "thread_settings_applied", thread_id = id, thread_settings =
            new { model = v.Model, reasoning_effort = v.Effort, service_tier = v.Tier } } }) + "\n";
        foreach (string id in new[] { one, two, three })
        {
            string file = Path.Combine(dir, id + ".jsonl");
            cmd.Parameters.Clear();
            cmd.Parameters.AddWithValue("$id", id);
            cmd.Parameters.AddWithValue("$path", file);
            cmd.Parameters.AddWithValue("$name", id == one ? "Sidebar" : "");
            cmd.Parameters.AddWithValue("$archived", id == three ? 1 : 0);
            Exec("INSERT INTO threads VALUES($id,$name,NULL,'p','unchanged',$archived,0,0,0,'gpt-6.3-astra','low',$path,'cli','test','private opening message')");
            if (id == three) File.WriteAllText(file, Ev(one, Target));
            else if (id == two)
            {
                using var compressor = new Compressor();
                File.WriteAllBytes(file + ".zst", compressor.Wrap(System.Text.Encoding.UTF8.GetBytes(Ev(id, Initial))).ToArray());
            }
            else File.WriteAllText(file, new string('x', 1200000) + "\n" + Ev(id, Initial) + Ev(two, Target));
        }
        Exec($"INSERT INTO thread_spawn_edges VALUES('{two}','{one}')");
        Local.Save(Path.Combine(home, "session_index.jsonl"), new { id = two, thread_name = "Child" });
        File.WriteAllText(Path.Combine(home, ".codex-global-state.json"), """{"local-projects":{"p":{"name":"Example"}}}""");
        using var store = new Store(home);
        Item Read(string id) => store.Read().Items.Single(i => i.Id == id);
        var a = Read(one);
        Require(a.Name == "Sidebar" && a.Project == "Example" && a.Eligible && a.Current == Initial, "sidebar names and matching setting events");
        Require(Read(two) is { Name: "Child", Parent: "Sidebar", Eligible: false, Consistent: true }, "compressed child and session index");
        Require(Read(three).Archived && !Read(three).Eligible && Read(three).Speed == "?", "unknown speed is never Normal");
        Require(a.Current.With(new("test", Effort: "medium")) == Initial with { Effort = "medium" } &&
            a.Current.With(new("test", Model: "m")) == Initial with { Model = "m" } &&
            Target.With(new("test", Speed: "Normal")) == Target with { Tier = "default" }, "independent controls");
        var speed = new Change(one, a.Fingerprint, Initial, Initial with { Tier = "priority" }) { Status = "verified" };
        string key = DailyBackup.DatabaseKey(home);
        var observed = new Batch(Login.Key, DateTimeOffset.Now, [speed]) { DatabaseKey = key };
        var live = new Listing([a], [new(Initial.Model, ["low"], true)], true, Login);
        Require(speed.Check(a) == CurrentResult.Overridden && observed.Retry(live, [], key).Single().Status == "planned",
            "restored Normal after verified Fast, safe retry available");
        Require(speed.Check(a with { Current = Target }) == CurrentResult.Matches && speed.Check(null) == CurrentResult.Review,
            "speed comparison ignores model upgrades, missing state stays unknown");
        Require(observed.Retry(live, [one], key).Count == 0 && observed.Retry(live, [], "other").Count == 0 &&
            observed.Retry(live with { Login = new("other") }, [], key).Count == 0 &&
            observed.Retry(live with { Items = [a with { Current = Initial with { Effort = "high" } }] }, [], key).Count == 0,
            "locks, directory, login and unrelated edits block retries");
        speed.Status = "busy";
        Require(speed.Check(a) == CurrentResult.Busy && observed.Retry(live, [], key).Count == 1 &&
            observed.Retry(live with { Items = [a with { Current = Target }] }, [], key).Count == 0, "busy retries only if still needed");
        var log = Path.Combine(home, "history");
        bool fail = false, busy = false;
        var today = DateOnly.FromDateTime(DateTime.Now);
        var snapshot = new DailyBackup(log, home, today);
        var engine = new Engine(home, log, Login, () => new Fake(() => Read(one).Current, c =>
        {
            cmd.Parameters.Clear();
            cmd.Parameters.AddWithValue("$m", c.After.Model);
            cmd.Parameters.AddWithValue("$e", c.After.Effort);
            cmd.Parameters.AddWithValue("$id", c.Id);
            Exec("UPDATE threads SET model=$m,reasoning_effort=$e WHERE id=$id");
            File.AppendAllText(Path.Combine(dir, one + ".jsonl"), Ev(one, c.After));
            if (fail && c.After == Target) throw new IOException("simulated failure");
        }, busy));
        Change Plan() => new(one, a.Fingerprint, Initial, Target);
        busy = true;
        Require(engine.Run([Plan()], []).Items[0].Status == "busy" && !Directory.Exists(snapshot.Folder),
            "busy writer skipped without a new backup");
        busy = false;
        var result = engine.Run([Plan()], []);
        Require(result.Result == "verified" && result.BackupDay == snapshot.Day && Read(one).Current == Target,
            "verified apply after first snapshot");
        Require(engine.Run([Plan()], []).Items[0].Status == "conflict", "stale plan skipped");
        Require(result.VerifiedUndo([one]).Count == 0 &&
            engine.Run(result.VerifiedUndo([]), []).Result == "verified" && Read(one).Current == Initial,
            "one-click undo respects locks");
        fail = true;
        Require(engine.Run([Plan()], []).Items[0].Status == "reverted" && Read(one).Current == Initial, "compensate after failure");
        Require(Batch.History(log, Login.Key).Count() == 5 && !Batch.History(log, "other").Any(), "account-scoped history");
        using (var backup = new Store(snapshot.Folder))
            Require(backup.Read().Items.Count == 3 && backup.Read(one).Items.Single().Current == Initial with { Tier = "" }
                && result.Items.Single().Before.Tier == Initial.Tier, "WAL snapshot plus speed from the settings log");
        var logs = Directory.GetFiles(log, "batch.json", SearchOption.AllDirectories);
        Require(logs.Length == 5 && !snapshot.Ensure(store) &&
            Directory.GetFiles(log, "state_5.sqlite", SearchOption.AllDirectories).Length == 1 &&
            logs.All(file => !File.ReadAllText(file).Contains("private opening message") &&
                !File.ReadAllText(file).Contains("Sidebar") && !File.ReadAllText(file).Contains("Label")),
            "multiple compact batches share one snapshot");
        var privateFile = Path.Combine(Path.GetDirectoryName(logs[0])!, "state_5.sqlite");
        File.WriteAllText(privateFile, "previous version");
        var filename = Path.Combine(snapshot.Folder, "state_5.sqlite");
        var originalDb = File.ReadAllBytes(filename);
        var corrupt = originalDb.ToArray();
        corrupt[200] ^= 1;
        File.WriteAllBytes(filename, corrupt);
        fail = false;
        Require(engine.Run([Plan()], []).Result == "backup failed" && Read(one).Current == Initial &&
            File.ReadAllBytes(filename).SequenceEqual(corrupt), "corruption blocks writes without replacing the backup");
        File.WriteAllBytes(filename, originalDb);
        var parent = Path.GetDirectoryName(snapshot.Folder)!;
        var userDir = Directory.CreateDirectory(Path.Combine(parent, "2000-01-01")).FullName;
        File.WriteAllText(Path.Combine(userDir, "state_5.sqlite"), "other");
        for (int offset = 1; offset <= 8; ++offset)
        {
            var future = new DailyBackup(log, home, today.AddDays(offset));
            if (!future.Ensure(store) || future.Ensure(store)) throw new Exception("Duplicate daily snapshot");
            future.Prune();
            if (Directory.Exists(snapshot.Folder) != (offset < 7)) throw new Exception("Wrong retention boundary");
        }
        Require(Directory.GetFiles(parent, "snapshot.json", SearchOption.AllDirectories).Length == 7 &&
            File.Exists(privateFile) && File.Exists(Path.Combine(userDir, "state_5.sqlite")) &&
            Batch.History(log, Login.Key).Count() == 6 && Batch.History(log, Login.Key).Any(b => b.VerifiedUndo([]).Any()),
            "seven calendar days, logs, legacy backups and unrelated files preserved");
        Require(DailyBackup.DatabaseKey(home) != DailyBackup.DatabaseKey(dir), "different CODEX_HOME uses separate snapshots");
        Exec("INSERT INTO _sqlx_migrations VALUES(65,1)");
        Require(!store.Compatible(), "WAL backup and unknown schema protection");
    }

    sealed class Fake(Func<Values> get, Action<Change> put, bool busy) : IService
    {
        public void Verify(Account a) { if (a != Login) throw new Exception(); }
        public Values Settings(string id) => busy ? throw new BusyException() : get();
        public void Apply(Change c) => put(c);
        public List<Option> Capabilities() => [new(Initial.Model, ["low"], false), new(Target.Model, ["high"], true)];
        public void Dispose() { }
    }

    // No account is used by this optional CLI test. A fresh temporary home is the only permitted input.
    sealed class Isolated(Service api) : IService
    {
        public void Verify(Account a) { if (a != Login) throw new Exception(); }
        public Values Settings(string id) => api.Settings(id);
        public void Apply(Change c) => api.Apply(c);
        public List<Option> Capabilities() => api.Capabilities();
        public void Dispose() => api.Dispose();
    }
    static void Integration(string home, string binary)
    {
        if (OperatingSystem.IsMacOS() && home.StartsWith("/var/")) home = "/private" + home;
        File.WriteAllText(Path.Combine(home, "config.toml"),
            $"model=\"{Initial.Model}\"\nmodel_reasoning_effort=\"low\"\nservice_tier=\"default\"\ncli_auth_credentials_store=\"file\"\n");
        using var setup = new Service(home, binary);
        string id = setup.Call("thread/start", new { cwd = home, ephemeral = false })["thread"].Text("id");
        setup.Call("thread/inject_items", new { threadId = id, items = new[] { new { type = "message", role = "user",
            content = new[] { new { type = "input_text", text = "fixture only" } } } } });
        System.Threading.Thread.Sleep(600);
        // Injected messages have no sidebar preview until a model turn. Supply it in this disposable fixture.
        using (var fixture = new SqliteConnection(new SqliteConnectionStringBuilder {
            DataSource = Path.Combine(home, "state_5.sqlite"), Pooling = false, Mode = SqliteOpenMode.ReadWrite }.ToString()))
        {
            fixture.Open();
            using var mark = fixture.CreateCommand();
            mark.CommandText = "UPDATE threads SET preview='fixture only' WHERE id=$id AND preview=''";
            mark.Parameters.AddWithValue("$id", id);
            mark.ExecuteNonQuery();
        }
        using var store = new Store(home);
        var row = store.Read().Items.Single(x => x.Id == id);
        Require(row.Eligible && row.Current == Initial, "CLI fixture");
        var file = Directory.GetFiles(Path.Combine(home, "sessions"), "*.jsonl", SearchOption.AllDirectories).Single();
        var original = File.ReadAllBytes(file);
        Change Plan() => new(id, row.Fingerprint, Initial, Target);
        var engine = new Engine(home, Path.Combine(home, "history"), Login, () => new Isolated(new Service(home, binary)));
        Require(engine.Run([Plan()], []).Items.Single().Status == "busy", "CLI busy writer");
        setup.Dispose();
        var result = engine.Run([Plan()], []);
        Require(result.Result == "verified" && store.Read().Items.Single().Current == Target, "CLI update and reopen");
        Require(engine.Run(result.Undo().ToList(), []).Result == "verified" && store.Read().Items.Single().Current == Initial &&
            File.ReadAllBytes(file).AsSpan().StartsWith(original), "CLI undo and message prefix");
    }
}
