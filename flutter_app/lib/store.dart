import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'ledger.dart';
import 'sync_journal.dart';

class LedgerStore extends ChangeNotifier {
  final Database db;
  List<Debt> debts = const [];
  Map<String, Person> people = const {};
  bool isDark = true;
  String? ownerId;
  String? reminderError;
  Future<void> Function(List<Debt>)? syncAlarms;
  Future<void> _syncQueue = Future.value();
  LedgerStore(this.db);
  static Future<LedgerStore> open({
    String? path,
    DatabaseFactory? factory,
  }) async {
    final f = factory ?? databaseFactory;
    final location =
        path ?? '${await f.getDatabasesPath()}/para_defteri_flutter.db';
    final db = await f.openDatabase(
      location,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE debts (id TEXT PRIMARY KEY NOT NULL, payload TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE people (id TEXT PRIMARY KEY NOT NULL, payload TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE settings (id TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
          );
          await SyncJournal.install(db);
          await db.execute(
            'CREATE TABLE activity (id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, count INTEGER NOT NULL, created_at TEXT NOT NULL)',
          );
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute(
              'CREATE TABLE settings (id TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
            );
          }
          if (oldVersion < 3) {
            await SyncJournal.install(db);
          }
          if (oldVersion < 4) {
            await db.execute(
              'CREATE TABLE activity (id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, count INTEGER NOT NULL, created_at TEXT NOT NULL)',
            );
          }
        },
      ),
    );
    final store = LedgerStore(db);
    await store.reload();
    return store;
  }

  Future<void> reload() async {
    ownerId = await SyncJournal.owner(db);
    final settings = await db.query(
      'settings',
      where: 'id = ?',
      whereArgs: ['theme'],
    );
    isDark = settings.isEmpty || settings.single['value'] != 'light';
    final ds = (await db.query('debts'))
        .map((r) => Debt.fromJson(jsonDecode(r['payload'] as String)))
        .toList();
    ds.sort((a, b) {
      final time = b.createdAt.compareTo(a.createdAt);
      return time != 0 ? time : b.id.compareTo(a.id);
    });
    final ps = (await db.query('people'))
        .map((r) => Person.fromJson(jsonDecode(r['payload'] as String)));
    debts = List.unmodifiable(ds);
    people = Map.unmodifiable({for (final p in ps) p.key: p});
    notifyListeners();
    await syncReminders();
  }

  Future<void> toggleTheme() async {
    await db.insert('settings', {
      'id': 'theme',
      'value': isDark ? 'light' : 'dark',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await reload();
  }

  Future<void> syncReminders() {
    _syncQueue = _syncQueue.then((_) async {
      if (syncAlarms == null) return;
      try {
        await syncAlarms!(debts);
        reminderError = null;
      } catch (_) {
        reminderError = 'Kayıtlar saklandı ancak hatırlatıcılar Android ile eşitlenemedi. Tekrar deneyin.';
      }
      notifyListeners();
    });
    return _syncQueue;
  }

  Future<void> saveDebt(Debt debt, {bool editing = false}) async {
    Debt.fromJson(debt.toJson());
    await db.transaction((tx) async {
      final value = {'id': debt.id, 'payload': jsonEncode(debt.toJson())};
      if (editing) {
        if (await tx.update(
              'debts',
              value,
              where: 'id = ?',
              whereArgs: [debt.id],
            ) !=
            1) {
          throw StateError('Borç artık mevcut değil.');
        }
      } else {
        await tx.insert('debts', value);
      }
      await tx.insert('people', {
        'id': debt.key,
        'payload': jsonEncode(Person(debt.name, const []).toJson()),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
    await reload();
  }

  Future<void> deleteDebt(Debt debt) async {
    await db.delete('debts', where: 'id = ?', whereArgs: [debt.id]);
    await reload();
  }

  Future<void> savePerson(Person person) async {
    Person.fromJson(person.toJson());
    if (person.key.isEmpty) throw const FormatException('Kişi adı zorunlu.');
    if (person.accounts.map((a) => a.iban).toSet().length !=
        person.accounts.length) {
      throw const FormatException('Bu IBAN zaten kayıtlı.');
    }
    await db.insert('people', {
      'id': person.key,
      'payload': jsonEncode(person.toJson()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await reload();
  }

  Future<void> deletePerson(Person person) async {
    if (debts.any((debt) => debt.key == person.key)) {
      throw StateError('Bu kişiye bağlı borçları önce silin.');
    }
    await db.delete('people', where: 'id = ?', whereArgs: [person.key]);
    await reload();
  }

  Future<void> clearLedger() async {
    await db.transaction((tx) async {
      await tx.delete('debts');
      await tx.delete('people');
      await tx.delete('settings', where: 'id = ?', whereArgs: ['theme']);
      await tx.delete('activity');
    });
    await reload();
  }

  /// Signed-out clearing affects this device only. Keep the account binding so
  /// the next sign-in can restore the current cloud snapshot.
  Future<void> clearLocalLedger() async {
    await db.transaction((tx) async {
      await tx.update(
        'sync_state',
        {'value': '1'},
        where: 'id = ?',
        whereArgs: ['applying_remote'],
      );
      try {
        await tx.delete('debts');
        await tx.delete('people');
        await tx.delete('settings', where: 'id = ?', whereArgs: ['theme']);
        await tx.delete('activity');
        await tx.delete('sync_outbox');
        await tx.delete('sync_records');
        await tx.delete(
          'sync_state',
          where: 'id IN (?, ?, ?)',
          whereArgs: ['cursor', 'last_sync', 'last_error'],
        );
      } finally {
        await tx.update(
          'sync_state',
          {'value': '0'},
          where: 'id = ?',
          whereArgs: ['applying_remote'],
        );
      }
    });
    await reload();
  }

  /// Repairs the previous signed-out clear behavior, which left queued cloud
  /// deletions even though the user only meant to empty this device.
  Future<void> prepareEmptyCloudRestore() async {
    if (debts.isNotEmpty || people.isNotEmpty) return;
    await db.transaction((tx) async {
      await tx.delete('sync_outbox');
      await tx.delete('sync_records');
      await tx.delete(
        'sync_state',
        where: 'id IN (?, ?, ?)',
        whereArgs: ['cursor', 'last_sync', 'last_error'],
      );
    });
  }

  Future<void> logActivity(String kind, int count) async {
    await db.insert('activity', {
      'kind': kind,
      'count': count,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<int> importBatch(ImportBatch batch) async {
    if (batch.errors.isNotEmpty) {
      throw const FormatException(
        'Hatalı satırları düzeltin; hiçbir kayıt aktarılmadı.',
      );
    }
    var count = 0;
    String fingerprint(Debt d) =>
        '${d.key}|${d.cents}|${d.date}|${d.description}|${d.income}|${d.paid}|${d.createdAt}';
    await db.transaction((tx) async {
      final current = (await tx.query('debts'))
          .map((r) => Debt.fromJson(jsonDecode(r['payload'] as String)))
          .toList();
      final ids = current.map((d) => d.id).toSet(),
          fingerprints = current.map(fingerprint).toSet();
      for (final d in batch.debts) {
        Debt.fromJson(d.toJson());
        if (ids.contains(d.id) || fingerprints.contains(fingerprint(d))) {
          continue;
        }
        await tx.insert('debts', {
          'id': d.id,
          'payload': jsonEncode(d.toJson()),
        });
        await tx.insert('people', {
          'id': d.key,
          'payload': jsonEncode(Person(d.name, const []).toJson()),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        ids.add(d.id);
        fingerprints.add(fingerprint(d));
        count++;
      }
      for (final p in batch.people) {
        Person.fromJson(p.toJson());
        final rows = await tx.query(
          'people',
          where: 'id = ?',
          whereArgs: [p.key],
        );
        final old = rows.isEmpty
            ? Person(p.name, const [])
            : Person.fromJson(jsonDecode(rows.first['payload'] as String));
        final accounts = {
          for (final a in p.accounts) a.iban: a,
          for (final a in old.accounts) a.iban: a,
        };
        final merged = Person(
          old.name,
          accounts.values.toList(),
          avatar: old.avatar.isEmpty ? p.avatar : old.avatar,
          photo: old.photo.isEmpty ? p.photo : old.photo,
        );
        await tx.insert('people', {
          'id': p.key,
          'payload': jsonEncode(merged.toJson()),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
    await reload();
    return count;
  }
}
