import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:para_defteri_flutter/ledger.dart';
import 'package:para_defteri_flutter/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'v2 ledger survives opening and reopening with every persisted field',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'ledger-preservation-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/fixture.db';
      final debt = Debt(
        id: 'old-debt-id',
        name: 'Işık',
        cents: 123456,
        description: 'Eski kayıt',
        date: '15/10/2026',
        income: false,
        paid: true,
        createdAt: 123,
        reminder: const Reminder(
          startDate: '15/10/2090',
          hour: 9,
          minute: 30,
          repeat: 'monthly',
          enabled: false,
        ),
      );
      const person = Person(
        'Işık',
        [BankAccount('TR330006100519786457841326', 'Banka')],
        avatar: '🌿',
        photo: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      const emptyPerson = Person('Borcu olmayan kişi', []);
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE debts (id TEXT PRIMARY KEY NOT NULL, payload TEXT NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE people (id TEXT PRIMARY KEY NOT NULL, payload TEXT NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE settings (id TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
            );
          },
        ),
      );
      await old.insert('debts', {
        'id': debt.id,
        'payload': jsonEncode(debt.toJson()),
      });
      for (final p in [person, emptyPerson]) {
        await old.insert('people', {
          'id': p.key,
          'payload': jsonEncode(p.toJson()),
        });
      }
      await old.insert('settings', {'id': 'theme', 'value': 'light'});
      await old.close();
      String? remoteId;
      for (var attempt = 0; attempt < 2; attempt++) {
        final store = await LedgerStore.open(
          path: path,
          factory: databaseFactoryFfi,
        );
        try {
          expect(store.debts.single.toJson(), debt.toJson());
          expect(store.people[person.key]!.toJson(), person.toJson());
          expect(store.people[emptyPerson.key]!.toJson(), emptyPerson.toJson());
          expect(store.isDark, isFalse);
          final journal = (await store.db.query(
            'sync_records',
            where: 'kind = ? AND local_id = ?',
            whereArgs: ['debts', debt.id],
          )).single;
          remoteId ??= journal['remote_id'] as String;
          expect(journal['remote_id'], remoteId);
          expect((await store.db.query('sync_outbox')).length, 3);
          final backup = parseBackup(
            backupJson(store.debts, store.people.values.toList()),
          );
          expect(backup.debts.single.toJson(), debt.toJson());
          expect(backup.people.length, 2);
          expect(await store.importBatch(backup), 0);
          expect(store.debts.length, 1);
        } finally {
          await store.db.close();
        }
      }
    },
  );
}
