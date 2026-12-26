import Foundation
import SQLite3

final class Database {
  var db: OpaquePointer?
  init(_ dir: URL) throws {
    let path = dir.appendingPathComponent("state_5.sqlite").path
    guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
      throw Failure("Cannot open state_5.sqlite")
    }
    sqlite3_busy_timeout(db, 1500)
  }
  deinit { sqlite3_close(db) }
  func query(_ sql: String, _ param: String? = nil) throws -> [[String: String]] {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, sqlite3_stmt_readonly(stmt) != 0
    else { throw Failure("Unexpected Codex schema") }
    defer { sqlite3_finalize(stmt) }
    if let param {
      sqlite3_bind_text(stmt, 1, param, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
    var rows = [[String: String]]()
    while true {
      let status = sqlite3_step(stmt)
      if status == SQLITE_DONE { return rows }
      guard status == SQLITE_ROW else { throw Failure("Database unavailable") }
      var row = [String: String]()
      for n in 0..<sqlite3_column_count(stmt) {
        if let value = sqlite3_column_text(stmt, n) {
          row[String(cString: sqlite3_column_name(stmt, n))] = String(cString: value)
        }
      }
      rows.append(row)
    }
  }
  func validate() throws {
    guard
      try query("SELECT max(version) AS v,min(success) AS ok FROM _sqlx_migrations").first == [
        "v": "64", "ok": "1",
      ]
    else { throw Failure("Unsupported schema") }
    _ = try metadata("test")
  }
  func metadata(_ id: String) throws -> [String: String]? {
    try query(
      "SELECT id,name,title,cwd,project_id,model_provider,archived,source,attached_thread_parent_id,first_user_message,rollout_path,model,reasoning_effort FROM threads WHERE id=?",
      id
    ).first
  }
  func backup(_ target: URL) throws {
    var dest: OpaquePointer?
    defer { sqlite3_close(dest) }
    guard !FileManager.default.fileExists(atPath: target.path),
      sqlite3_open(target.path, &dest) == SQLITE_OK
    else { throw Failure("Cannot create backup") }
    guard let b = sqlite3_backup_init(dest, "main", db, "main") else {
      throw Failure("Backup initialization failed")
    }
    let result = sqlite3_backup_step(b, -1)
    let done = sqlite3_backup_finish(b)
    guard result == SQLITE_DONE, done == SQLITE_OK else { throw Failure("Backup incomplete") }
    // Only change journal mode on the private destination, never on the live connection.
    guard sqlite3_exec(dest, "PRAGMA journal_mode=DELETE", nil, nil, nil) == SQLITE_OK
    else { throw Failure("Cannot finalize snapshot") }
    var check: OpaquePointer?
    defer { sqlite3_finalize(check) }
    guard sqlite3_prepare_v2(dest, "PRAGMA integrity_check", -1, &check, nil) == SQLITE_OK,
      sqlite3_step(check) == SQLITE_ROW, String(cString: sqlite3_column_text(check, 0)) == "ok"
    else { throw Failure("Backup integrity check failed") }
  }
}
