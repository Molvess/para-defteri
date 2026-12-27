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
  final String? _account;
  CloudSync(this.store, this.client) : _account = client.auth.currentUser?.id;

  void _checkSession() {
    if (_account == null || client.auth.currentUser?.id != _account) {
      throw StateError('Oturum değişti. Defter hesabıyla tekrar giriş yapın.');
    }
  }

  Future<void> _verifyOwner() async {
    if (await SyncJournal.owner(store.db) != _account) {
      throw StateError('Bu defterin hesabıyla giriş yapın.');
    }
    _checkSession();
  }

  Future<List<LedgerConflict>> conflicts() async {
    await _verifyOwner();
    final rows = await store.db.rawQuery("""
      SELECT s.value, o.* FROM sync_outbox o JOIN sync_state s
      ON s.id = 'conflict:' || o.kind || ':' || o.local_id
    """);
    _checkSession();
    return rows.map(LedgerConflict.new).toList();
  }

  Future<void> resolve(LedgerConflict choice, {required bool keepLocal}) async {
    await _verifyOwner();
    final event = choice.remote;
    final key = [choice.kind, choice.localId];
    await store.db.transaction((tx) async {
      final current = await tx.query(
        'sync_state',
        where: 'id = ? AND value = ?',
        whereArgs: [choice.id, choice.raw],
      );
      final pending = await tx.query(
        'sync_outbox',
        where: 'kind = ? AND local_id = ? AND operation_id = ?',
        whereArgs: [...key, choice.operation],
      );
      _checkSession();
      if (current.isEmpty || pending.isEmpty) {
        throw StateError('Kayıt değişti. Sürümleri yeniden karşılaştırın.');
      }
      const where = 'kind = ? AND local_id = ?';
      if (keepLocal) {
        await tx.update(
          'sync_records',
          {
            'remote_id': event['remote_id'],
            'server_revision': event['revision'],
          },
          where: where,
          whereArgs: key,
        );
        await tx.rawUpdate(
          '''UPDATE sync_outbox SET remote_id = ?,
          operation_id = lower(hex(randomblob(16))) WHERE kind = ? AND local_id = ?''',
          [event['remote_id'], ...key],
        );
      } else {
        await tx.delete('sync_outbox', where: where, whereArgs: key);
        await tx.update(
          'sync_records',
          {'remote_id': event['remote_id'], 'server_revision': 0},
          where: where,
          whereArgs: key,
        );
        await _applyRemote(tx, event);
      }
      await tx.delete('sync_state', where: 'id = ?', whereArgs: [choice.id]);
      _checkSession();
    });
    await store.reload();
  }

  Future<int> pendingCount() async => Sqflite.firstIntValue(
    await store.db.rawQuery('SELECT count(*) FROM sync_outbox'),
  )!;

  Future<List<Map<String, dynamic>>> recentHistory() async {
    await _verifyOwner();
    final rows = await client
        .from('ledger_history')
        .select('id,remote_id,kind,payload,deleted,revision,changed_at')
        .order('id', ascending: false)
        .limit(100);
    _checkSession();
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  /// Recovers records whose latest cloud event is a deletion. This is only
  /// invoked by an explicit user action, since some deletions are intentional.
  Future<int> recoverDeletedFromHistory() async {
    await _verifyOwner();
    if (await pendingCount() != 0) {
      throw StateError('Kurtarma öncesinde bekleyen değişiklikleri eşitleyin.');
    }
    final rows = await client
        .from('ledger_history')
        .select('id,remote_id,kind,payload,deleted,revision')
        .order('id', ascending: false)
        .limit(1000);
    _checkSession();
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
      final payload = previousPayload[entry.key] ?? row['payload'];
      if (row['deleted'] != true || payload == null) continue;
      _checkSession();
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
    await _verifyOwner();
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
    _checkSession();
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
    return running.whenComplete(() {
      _activeRuns.remove(store.db);
      store.syncStatus.value++;
    });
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
    final rows = await store.db.rawQuery("""
      SELECT * FROM sync_outbox o WHERE NOT EXISTS (
        SELECT 1 FROM sync_state WHERE id = 'conflict:' || o.kind || ':' || o.local_id
      ) ORDER BY kind, local_id
    """);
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
      _checkSession();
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
    if (sent > 0) await store.logActivity('uploaded', sent);
    if (downloaded > 0) await store.logActivity('downloaded', downloaded);
    if ((await conflicts()).isNotEmpty) {
      throw StateError(
        'Çakışan kayıtları Hesap ve yedekleme ekranından inceleyin.',
      );
    }
    _checkSession();
    await store.db.insert('sync_state', {
      'id': 'last_sync',
      'value': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await store.db.delete(
      'sync_state',
      where: 'id = ?',
      whereArgs: ['last_error'],
    );
    onProgress?.call(1);
  }

  Future<int> pull() async {
    await _verifyOwner();
    final cursorRows = await store.db.query(
      'sync_state',
      where: 'id = ?',
      whereArgs: ['cursor'],
    );
    var cursor = cursorRows.isEmpty
        ? 0
        : int.parse(cursorRows.single['value'] as String);
    _checkSession();
    final snapshot = Map<String, dynamic>.from(
      await client.rpc('get_ledger_snapshot') as Map,
    );
    final snapshotCursor = (snapshot['cursor'] as num).toInt();
    var changed = false;
    var downloaded = 0;
    await store.db.transaction((tx) async {
      _checkSession();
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
      _checkSession();
    });
    if (changed) await store.reload();
    while (true) {
      _checkSession();
      final events = await client
          .from('ledger_history')
          .select('id,remote_id,kind,payload,deleted,revision')
          .gt('id', cursor)
          .order('id')
          .limit(100);
      if (events.isEmpty) break;
      changed = false;
      await store.db.transaction((tx) async {
        _checkSession();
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
        _checkSession();
      });
      if (changed) await store.reload();
      if (events.length < 100) break;
    }
    return downloaded;
  }

  Future<bool> _applyRemote(Transaction tx, Map<String, dynamic> event) async {
    final kind = event['kind'] as String;
    if (kind != 'people' && kind != 'debts') {
      throw const FormatException('Geçersiz kayıt türü.');
    }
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
    final conflictId = 'conflict:$kind:$localId';
    if (unsent.isNotEmpty) {
      final pending = unsent.single;
      final deleted = pending['deleted'] == 1;
      final local =
          jsonDecode(pending['payload'] as String) as Map<String, dynamic>;
      String canonical(Map<String, dynamic> value) => jsonEncode(
        kind == 'people'
            ? Person.fromJson(value).toJson()
            : Debt.fromJson(value).toJson(),
      );
      final identical =
          deleted == event['deleted'] &&
          (deleted ||
              payload != null && canonical(local) == canonical(payload));
      // A newly imported person can safely acquire the cloud ID when the
      // remote entry is only an empty placeholder made by saveDebt.
      final attach =
          !deleted &&
          kind == 'people' &&
          event['deleted'] == false &&
          collision.isNotEmpty &&
          collision.single['server_revision'] == 0 &&
          payload != null &&
          canonical(payload) ==
              canonical(Person(local['name'], const []).toJson());
      if (!identical && !attach) {
        if (collision.isNotEmpty && collision.single['server_revision'] == 0) {
          // Bind a first-import collision so later tombstones still reach it.
          for (final table in ['sync_records', 'sync_outbox']) {
            await tx.update(
              table,
              {'remote_id': remoteId},
              where: 'kind = ? AND local_id = ?',
              whereArgs: [kind, localId],
            );
          }
        }
        await tx.insert('sync_state', {
          'id': conflictId,
          'value': jsonEncode(event),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        return false;
      }
      await tx.delete('sync_state', where: 'id = ?', whereArgs: [conflictId]);
      await tx.update(
        'sync_records',
        {'remote_id': remoteId, 'server_revision': revision},
        where: 'kind = ? AND local_id = ?',
        whereArgs: [kind, localId],
      );
      if (identical) {
        await tx.delete(
          'sync_outbox',
          where: 'operation_id = ?',
          whereArgs: [pending['operation_id']],
        );
      } else {
        await tx.update(
          'sync_outbox',
          {'remote_id': remoteId},
          where: 'operation_id = ?',
          whereArgs: [pending['operation_id']],
        );
      }
      return false;
    }
    if (collision.isNotEmpty) throw StateError('Kayıt kimlikleri çakışıyor.');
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

class LedgerConflict {
  final String raw, operation, kind, localId;
  final Map<String, dynamic> remote, local;
  final bool deleted;
  LedgerConflict(Map<String, Object?> row)
    : raw = row['value'] as String,
      remote = jsonDecode(row['value'] as String),
      local = jsonDecode(row['payload'] as String),
      deleted = row['deleted'] == 1,
      operation = row['operation_id'] as String,
      kind = row['kind'] as String,
      localId = row['local_id'] as String;
  String get id => 'conflict:$kind:$localId';
}
