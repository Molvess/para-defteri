import 'package:sqflite/sqflite.dart';

/// Local bookkeeping only. Installing this schema never uploads user data.
/// SQLite triggers make the record change and its queue entry atomic, including
/// writes made by bulk import and undo. The account is bound separately.
class SyncJournal {
  /// Called only after the user confirms linking the local ledger. A ledger
  /// cannot be rebound to another account, even after signing out.
  static Future<void> bindOwner(Database db, String userId) async {
    if (userId.trim().isEmpty) throw ArgumentError('Account ID is required');
    await db.transaction((tx) async {
      final rows = await tx.query(
        'sync_state',
        where: 'id = ?',
        whereArgs: ['owner'],
      );
      if (rows.isNotEmpty && rows.single['value'] != userId) {
        throw StateError('Bu defter başka bir hesaba bağlı.');
      }
      await tx.insert('sync_state', {
        'id': 'owner',
        'value': userId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
  }

  static Future<String?> owner(DatabaseExecutor db) async {
    final rows = await db.query(
      'sync_state',
      where: 'id = ?',
      whereArgs: ['owner'],
    );
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  static Future<void> install(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE sync_state (
      id TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)''');
    await db.insert('sync_state', {'id': 'applying_remote', 'value': '0'});
    await db.execute('''CREATE TABLE sync_records (
      kind TEXT NOT NULL, local_id TEXT NOT NULL,
      remote_id TEXT NOT NULL UNIQUE,
      server_revision INTEGER NOT NULL DEFAULT 0,
      local_revision INTEGER NOT NULL DEFAULT 0,
      deleted INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (kind, local_id))''');
    await db.execute('''CREATE TABLE sync_outbox (
      kind TEXT NOT NULL, local_id TEXT NOT NULL,
      operation_id TEXT NOT NULL UNIQUE,
      remote_id TEXT NOT NULL, payload TEXT,
      deleted INTEGER NOT NULL, local_revision INTEGER NOT NULL,
      PRIMARY KEY (kind, local_id))''');
    for (final table in ['debts', 'people']) {
      // Existing identifiers and JSON bytes remain untouched.
      await db.execute('''INSERT INTO sync_records
        (kind, local_id, remote_id, local_revision)
        SELECT '$table', id, lower(hex(randomblob(16))), 1 FROM $table''');
      await db.execute(
        '''INSERT INTO sync_outbox
        (kind, local_id, operation_id, remote_id, payload, deleted, local_revision)
        SELECT '$table', d.id, lower(hex(randomblob(16))), r.remote_id, d.payload, 0, 1
        FROM $table d JOIN sync_records r ON r.kind = '$table' AND r.local_id = d.id''',
      );
      for (final event in ['INSERT', 'UPDATE', 'DELETE']) {
        final row = event == 'DELETE' ? 'OLD' : 'NEW';
        final deleted = event == 'DELETE' ? 1 : 0;
        // Keep the deleted value so a tombstone can be restored later.
        final payload = '$row.payload';
        await db.execute(
          '''CREATE TRIGGER journal_${table}_${event.toLowerCase()}
          AFTER $event ON $table
          WHEN (SELECT value FROM sync_state WHERE id = 'applying_remote') = '0'
          BEGIN
            INSERT INTO sync_records (kind, local_id, remote_id)
              SELECT '$table', $row.id, lower(hex(randomblob(16)))
              WHERE NOT EXISTS (SELECT 1 FROM sync_records
                WHERE kind = '$table' AND local_id = $row.id);
            UPDATE sync_records SET local_revision = local_revision + 1, deleted = $deleted
              WHERE kind = '$table' AND local_id = $row.id;
            INSERT OR REPLACE INTO sync_outbox
              (kind, local_id, operation_id, remote_id, payload, deleted, local_revision)
              SELECT kind, local_id, lower(hex(randomblob(16))), remote_id,
                $payload, $deleted, local_revision
              FROM sync_records WHERE kind = '$table' AND local_id = $row.id;
          END''',
        );
      }
    }
  }
}
