using System;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text.Json;

namespace ThreadGear;

// Called with the engine lock held. Only snapshots with a matching receipt belong to us.
sealed class DailyBackup
{
    const string Format = "ThreadGear.daily.1";
    const string Pattern = "yyyy-MM-dd";
    const string FileName = "state_5.sqlite";
    const string Marker = "snapshot.json";
    record Receipt(string Format, string Database, string Day, string Checksum);
    readonly string parent;
    readonly DateOnly today;
    public string Day => today.ToString(Pattern, CultureInfo.InvariantCulture);
    public string Folder => Path.Combine(parent, Day);
    public string Key { get; }
    public static string DatabaseKey(string home)
    {
        string full = Path.TrimEndingDirectorySeparator(Path.GetFullPath(home));
        return Local.Hash(OperatingSystem.IsWindows() ? full.ToUpperInvariant() : full);
    }

    public DailyBackup(string root, string home, DateOnly today)
    {
        this.today = today;
        Key = DatabaseKey(home);
        parent = Path.Combine(root, "Daily-" + Key);
    }

    static string Checksum(string path)
    {
        using var file = File.OpenRead(path);
        return Convert.ToHexString(SHA256.HashData(file));
    }
    static bool Plain(string path, bool folder) =>
        (File.GetAttributes(path) & (FileAttributes.Directory | FileAttributes.ReparsePoint)) ==
        (folder ? FileAttributes.Directory : 0);

    Receipt? ReadReceipt(string path)
    {
        string marker = Path.Combine(path, Marker);
        string data = Path.Combine(path, FileName);
        if (!Plain(path, true) || !File.Exists(marker) || !Plain(marker, false) ||
            !File.Exists(data) || !Plain(data, false)) return null;
        var receipt = JsonSerializer.Deserialize<Receipt>(File.ReadAllBytes(marker));
        return receipt is not null && receipt.Format == Format && receipt.Database == Key &&
            receipt.Day == Path.GetFileName(path) ? receipt : null;
    }

    // Publish both files together only after the SQLite integrity check and close.
    public bool Ensure(Store db)
    {
        Directory.CreateDirectory(parent);
        if (!Plain(parent, true)) throw new IOException("Invalid backup directory");
        if (Directory.Exists(Folder))
        {
            var receipt = ReadReceipt(Folder);
            if (receipt == null || receipt.Checksum != Checksum(Path.Combine(Folder, FileName)))
                throw new InvalidDataException("Daily backup failed verification");
            return false;
        }
        string stage = Path.Combine(parent, ".creating-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(stage);
        try
        {
            string file = Path.Combine(stage, FileName);
            db.Backup(file);
            // The destination has been closed and switched to DELETE mode.
            File.Delete(file + "-shm");
            if (Directory.EnumerateFileSystemEntries(stage).Count() != 1)
                throw new IOException("Incomplete standalone snapshot");
            Local.Save(Path.Combine(stage, Marker), new Receipt(Format, Key, Day, Checksum(file)));
            Directory.Move(stage, Folder);
            return true;
        }
        finally
        {
            if (Directory.Exists(stage)) Directory.Delete(stage, true);
        }
    }

    public void Prune()
    {
        if (!Plain(parent, true) || ReadReceipt(Folder) == null) return;
        var cutoff = today.AddDays(-6);
        foreach (var dir in Directory.EnumerateDirectories(parent))
        {
            if (!DateOnly.TryParseExact(Path.GetFileName(dir), Pattern, CultureInfo.InvariantCulture,
                DateTimeStyles.None, out var date) || date >= cutoff || !Plain(dir, true)) continue;
            try
            {
                if (ReadReceipt(dir) == null || Directory.EnumerateFileSystemEntries(dir).Count() != 2) continue;
            }
            catch (JsonException) { continue; }
            File.Delete(Path.Combine(dir, FileName));
            File.Delete(Path.Combine(dir, Marker));
            Directory.Delete(dir, false);
        }
    }
}
