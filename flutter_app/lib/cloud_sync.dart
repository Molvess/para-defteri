import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'ledger.dart';
import 'store.dart';
import 'sync_journal.dart';

class CloudSync {
  static final Map<Database, Future<void>> _activeRuns = {};
  final LedgerStore store;
  final SupabaseClient client;
  CloudSync(this.store, this.client);

  Future<int> pendingCount() async => Sqflite.firstIntValue(
    await store.db.rawQuery('SELECT count(*) FROM sync_outbox'),
  )!;

  Future<List<Map<String, dynamic>>> recentHistory() async {
    if (client.auth.currentUser?.id != await SyncJournal.owner(store.db)) {
      throw StateError('Bu defterin hesabıyla giriş yapın.');
    }
    final rows = await client
        .from('ledger_history')
        .select('id,remote_id,kind,payload,deleted,revision,changed_at')
        .order('id', ascending: false)
        .limit(100);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  /// Recovers records whose latest cloud event is a deletion. This is only
  /// invoked by an explicit user action, since some deletions are intentional.
  Future<int> recoverDeletedFromHistory() async {
    if (client.auth.currentUser?.id != await SyncJournal.owner(store.db)) {
      throw StateError('Bu defterin hesabıyla giriş yapın.');
    }
    final rows = await client
        .from('ledger_history')
        .select('id,remote_id,kind,payload,deleted,revision')
        .order('id', ascending: false)
        .limit(1000);
    final latest = <String, Map<String, dynamic>>{};
    final previousPayload = <String, Map<String, dynamic>>{};
    for (final raw in rows) {
      final row = Map<String, dynamic>.from(raw);
      final id = row['remote_id'] as String;
      latest.putIfAbsent(id, () => row);
      if (row['deleted'] == false && row['payload'] is Map) {
        previousPayload.putIfAbsent(
          id,
          () => Map<String, dynamic>.from(row['payload'] as Map),
        );
      }
    }
    var recovered = 0;
    for (final entry in latest.entries) {
      final row = entry.value;
      final payload = previousPayload[entry.key];
      if (row['deleted'] != true || payload == null) continue;
      await client.rpc(
        'apply_ledger_change',
        params: {
          'p_operation_id':
              'recover-${entry.key}-${DateTime.now().microsecondsSinceEpoch}',
          'p_remote_id': entry.key,
          'p_kind': row['kind'],
          'p_payload': payload,
          'p_deleted': false,
          'p_base_revision': row['revision'],
        },
      );
      recovered++;
    }
    if (recovered > 0) {
      await pull();
      await store.logActivity('recovered', recovered);
    }
    return recovered;
  }

  Future<void> restore(Map<String, dynamic> historyRow) async {
    if (client.auth.currentUser?.id != await SyncJournal.owner(store.db)) {
      throw StateError('Bu defterin hesabıyla giriş yapın.');
    }
    final remoteId = historyRow['remote_id'] as String;
    final kind = historyRow['kind'] as String;
    final pending = await store.db.query(
      'sync_outbox',
      where: 'remote_id = ?',
      whereArgs: [remoteId],
    );
    if (pending.isNotEmpty) {
      throw StateError('Önce bekleyen yerel değişikliği eşitleyin.');
    }
    final current = await client
        .from('ledger_items')
        .select('revision')
        .eq('remote_id', remoteId)
        .single();
    dynamic payload = historyRow['payload'];
    if (payload == null && historyRow['deleted'] == true) {
      final previous = await client
          .from('ledger_history')
          .select('payload')
          .eq('remote_id', remoteId)
          .eq('deleted', false)
          .lt('id', historyRow['id'])
          .order('id', ascending: false)
          .limit(1);
      if (previous.isNotEmpty) payload = previous.first['payload'];
    }
    if (payload is! Map) {
      throw const FormatException('Geçmiş kaydı eksik.');
    }
    await client.rpc(
      'apply_ledger_change',
      params: {
        'p_operation_id': 'restore-${DateTime.now().microsecondsSinceEpoch}',
        'p_remote_id': remoteId,
        'p_kind': kind,
        'p_payload': payload,
        'p_deleted': false,
        'p_base_revision': current['revision'],
      },
    );
    await pull();
  }

  Future<void> run({void Function(double)? onProgress}) {
    final active = _activeRuns[store.db];
    if (active != null) return active;
    final running = _run(onProgress: onProgress);
    _activeRuns[store.db] = running;
    return running.whenComplete(() => _activeRuns.remove(store.db));
  }

  Future<void> _run({void Function(double)? onProgress}) async {
    final user = client.auth.currentUser;
    if (user == null) throw StateError('Önce giriş yapın.');
    if (await SyncJournal.owner(store.db) != user.id) {
      throw StateError('Bu defterin bağlı olduğu hesapla giriş yapın.');
    }
    // Pull first; a concurrent edit never silently overwrites a pending local
    // edit. The cursor advances only together with the applied rows.
    onProgress?.call(0.08);
    var downloaded = await pull();
    onProgress?.call(0.48);
    final rows = await store.db.query('sync_outbox', orderBy: 'kind, local_id');
    var sent = 0;
    for (final row in rows) {
      if (client.auth.currentUser?.id != user.id) {
        throw StateError('Eşitleme sırasında hesap değişti.');
      }
      final kind = row['kind'] as String;
      final localId = row['local_id'] as String;
      final metadata = (await store.db.query(
        'sync_records',
        where: 'kind = ? AND local_id = ?',
        whereArgs: [kind, localId],
      )).single;
      final revision = metadata['server_revision'] as int;
      final result = await client.rpc(
        'apply_ledger_change',
        params: {
          'p_operation_id': row['operation_id'],
          'p_remote_id': row['remote_id'],
          'p_kind': kind,
          'p_payload': row['payload'] == null
              ? null
              : jsonDecode(row['payload'] as String),
          'p_deleted': row['deleted'] == 1,
          'p_base_revision': revision,
        },
      );
      final serverRevision = result as int;
      if (client.auth.currentUser?.id != user.id) {
        throw StateError('Eşitleme sırasında hesap değişti.');
      }
      await store.db.transaction((tx) async {
        await tx.update(
          'sync_records',
          {'server_revision': serverRevision},
          where: 'kind = ? AND local_id = ?',
          whereArgs: [kind, localId],
        );
        // A user edit made while the request was in flight has a new operation
        // ID. Keep it queued, with the just-acknowledged server revision.
        await tx.delete(
          'sync_outbox',
          where: 'kind = ? AND local_id = ? AND operation_id = ?',
          whereArgs: [kind, localId, row['operation_id']],
        );
      });
      sent++;
      onProgress?.call(0.48 + 0.42 * sent / rows.length);
    }
    downloaded += await pull();
    onProgress?.call(0.96);
    await store.db.insert('sync_state', {
      'id': 'last_sync',
      'value': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await store.db.delete(
      'sync_state',
      where: 'id = ?',
      whereArgs: ['last_error'],
    );
    if (sent > 0) await store.logActivity('uploaded', sent);
    if (downloaded > 0) await store.logActivity('downloaded', downloaded);
    onProgress?.call(1);
  }

  Future<int> pull() async {
    final cursorRows = await store.db.query(
      'sync_state',
      where: 'id = ?',
      whereArgs: ['cursor'],
    );
    var cursor = cursorRows.isEmpty
        ? 0
        : int.parse(cursorRows.single['value'] as String);
    final snapshot = Map<String, dynamic>.from(
      await client.rpc('get_ledger_snapshot') as Map,
    );
    final snapshotCursor = (snapshot['cursor'] as num).toInt();
    var changed = false;
    var downloaded = 0;
    await store.db.transaction((tx) async {
      for (final raw in snapshot['items'] as List) {
        final applied = await _applyRemote(
          tx,
          Map<String, dynamic>.from(raw as Map),
        );
        changed |= applied;
        if (applied) downloaded++;
      }
      if (snapshotCursor > cursor) cursor = snapshotCursor;
      await tx.insert('sync_state', {
        'id': 'cursor',
        'value': '$cursor',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    if (changed) await store.reload();
    while (true) {
      final events = await client
          .from('ledger_history')
          .select('id,remote_id,kind,payload,deleted,revision')
          .gt('id', cursor)
          .order('id')
          .limit(100);
      if (events.isEmpty) break;
      changed = false;
      await store.db.transaction((tx) async {
        for (final event in events) {
          final applied = await _applyRemote(
            tx,
            Map<String, dynamic>.from(event),
          );
          changed |= applied;
          if (applied) downloaded++;
          cursor = event['id'] as int;
        }
        await tx.insert('sync_state', {
          'id': 'cursor',
          'value': '$cursor',
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });
      if (changed) await store.reload();
      if (events.length < 100) break;
    }
    return downloaded;
  }

  Future<bool> _applyRemote(Transaction tx, Map<String, dynamic> event) async {
    final kind = event['kind'] as String;
    final remoteId = event['remote_id'] as String;
    final revision = (event['revision'] as num).toInt();
    final matches = await tx.query(
      'sync_records',
      where: 'remote_id = ?',
      whereArgs: [remoteId],
    );
    if (matches.isNotEmpty &&
        (matches.single['server_revision'] as int) >= revision) {
      return false;
    }
    final payload = event['payload'] == null
        ? null
        : Map<String, dynamic>.from(event['payload'] as Map);
    if (matches.isEmpty && event['deleted'] == true) return false;
    final localId = matches.isNotEmpty
        ? matches.single['local_id'] as String
        : kind == 'debts'
        ? payload!['id'] as String
        : personKey(payload!['name'] as String);
    final collision = matches.isEmpty
        ? await tx.query(
            'sync_records',
            where: 'kind = ? AND local_id = ?',
            whereArgs: [kind, localId],
          )
        : <Map<String, Object?>>[];
    final unsent = await tx.query(
      'sync_outbox',
      where: 'kind = ? AND local_id = ?',
      whereArgs: [kind, localId],
    );
    if (unsent.isNotEmpty &&
        unsent.single['deleted'] == 1 &&
        (collision.isEmpty ||
            (collision.single['server_revision'] as int) == 0)) {
      await tx.update(
        'sync_records',
        {'remote_id': remoteId, 'server_revision': revision, 'deleted': 1},
        where: 'kind = ? AND local_id = ?',
        whereArgs: [kind, localId],
      );
      if (event['deleted'] == true) {
        await tx.delete(
          'sync_outbox',
          where: 'kind = ? AND local_id = ?',
          whereArgs: [kind, localId],
        );
      } else {
        await tx.update(
          'sync_outbox',
          {'remote_id': remoteId},
          where: 'kind = ? AND local_id = ?',
          whereArgs: [kind, localId],
        );
      }
      return false;
    }
    if (collision.isNotEmpty || unsent.isNotEmpty) {
      if (event['deleted'] == true ||
          payload == null ||
          (collision.isNotEmpty &&
              (collision.single['server_revision'] as int) != 0)) {
        throw StateError('Çakışan değişiklik var: $kind/$localId');
      }
      final localRows = await tx.query(
        kind,
        where: 'id = ?',
        whereArgs: [localId],
      );
      if (localRows.isEmpty) {
        throw StateError('Çakışan değişiklik var: $kind/$localId');
      }
      final local = Map<String, dynamic>.from(
        jsonDecode(localRows.single['payload'] as String) as Map,
      );
      Map<String, dynamic> merged;
      if (kind == 'people') {
        final cloudPerson = Person.fromJson(payload);
        final localPerson = Person.fromJson(local);
        final accounts = {
          for (final account in cloudPerson.accounts) account.iban: account,
          for (final account in localPerson.accounts) account.iban: account,
        };
        merged = Person(
          localPerson.name,
          accounts.values.toList(),
          avatar: localPerson.avatar.isNotEmpty
              ? localPerson.avatar
              : cloudPerson.avatar,
          photo: localPerson.photo.isNotEmpty
              ? localPerson.photo
              : cloudPerson.photo,
        ).toJson();
      } else if (kind == 'debts' &&
          jsonEncode(Debt.fromJson(local).toJson()) ==
              jsonEncode(Debt.fromJson(payload).toJson())) {
        merged = payload;
      } else {
        throw StateError('Çakışan değişiklik var: $kind/$localId');
      }
      await tx.update(
        'sync_state',
        {'value': '1'},
        where: 'id = ?',
        whereArgs: ['applying_remote'],
      );
      try {
        await tx.update(
          kind,
          {'payload': jsonEncode(merged)},
          where: 'id = ?',
          whereArgs: [localId],
        );
        await tx.update(
          'sync_records',
          {'remote_id': remoteId, 'server_revision': revision, 'deleted': 0},
          where: 'kind = ? AND local_id = ?',
          whereArgs: [kind, localId],
        );
        if (jsonEncode(merged) == jsonEncode(payload)) {
          await tx.delete(
            'sync_outbox',
            where: 'kind = ? AND local_id = ?',
            whereArgs: [kind, localId],
          );
        } else {
          await tx.rawUpdate(
            '''UPDATE sync_outbox
            SET remote_id = ?, payload = ?, operation_id = lower(hex(randomblob(16)))
            WHERE kind = ? AND local_id = ?''',
            [remoteId, jsonEncode(merged), kind, localId],
          );
        }
      } finally {
        await tx.update(
          'sync_state',
          {'value': '0'},
          where: 'id = ?',
          whereArgs: ['applying_remote'],
        );
      }
      return true;
    }
    await tx.update(
      'sync_state',
      {'value': '1'},
      where: 'id = ?',
      whereArgs: ['applying_remote'],
    );
    try {
      if (event['deleted'] == true) {
        await tx.delete(kind, where: 'id = ?', whereArgs: [localId]);
      } else {
        if (payload == null) throw const FormatException('Bulut kaydı eksik.');
        if (kind == 'debts') {
          Debt.fromJson(payload);
        } else {
          Person.fromJson(payload);
        }
        await tx.insert(kind, {
          'id': localId,
          'payload': jsonEncode(payload),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await tx.insert('sync_records', {
        'kind': kind,
        'local_id': localId,
        'remote_id': remoteId,
        'server_revision': revision,
        'local_revision': 0,
        'deleted': event['deleted'] == true ? 1 : 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } finally {
      await tx.update(
        'sync_state',
        {'value': '0'},
        where: 'id = ?',
        whereArgs: ['applying_remote'],
      );
    }
    return true;
  }
}
