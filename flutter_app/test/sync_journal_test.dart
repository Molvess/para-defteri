import 'package:flutter_test/flutter_test.dart';
import 'package:para_defteri_flutter/ledger.dart';
import 'package:para_defteri_flutter/store.dart';
import 'package:para_defteri_flutter/sync_journal.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const debt = Debt(
    id: 'old-id',
    name: 'Işık',
    cents: 12345,
    description: '',
    date: '03/12/2026',
    income: true,
    paid: false,
    createdAt: 1,
  );

  test(
    'ledger ownership cannot silently transfer to a different account',
    () async {
      final store = await LedgerStore.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(store.db.close);
      expect(await SyncJournal.owner(store.db), isNull);
      await SyncJournal.bindOwner(store.db, 'account-a');
      await SyncJournal.bindOwner(store.db, 'account-a');
      await expectLater(
        SyncJournal.bindOwner(store.db, 'account-b'),
        throwsStateError,
      );
      expect(await SyncJournal.owner(store.db), 'account-a');
    },
  );

  test(
    'edits coalesce but keep identity; delete and undo remain queued',
    () async {
      final store = await LedgerStore.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(store.db.close);
      Future<Map<String, Object?>> pending() async => (await store.db.query(
        'sync_outbox',
        where: 'kind = ?',
        whereArgs: ['debts'],
      )).single;
      await store.saveDebt(debt);
      final first = await pending();
      await store.saveDebt(debt.toggle(), editing: true);
      final edited = await pending();
      expect(edited['remote_id'], first['remote_id']);
      expect(edited['operation_id'], isNot(first['operation_id']));
      expect(edited['local_revision'], 2);
      await store.deleteDebt(debt);
      expect((await pending())['deleted'], 1);
      expect((await pending())['payload'], contains('old-id'));
      await store.importBatch(const ImportBatch([debt], []));
      expect((await pending())['deleted'], 0);
      expect((await pending())['remote_id'], first['remote_id']);
      expect(store.debts.single.id, 'old-id');
    },
  );

  test(
    'failed transaction leaves neither record nor upload operation',
    () async {
      final store = await LedgerStore.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(store.db.close);
      await expectLater(
        store.db.transaction((tx) async {
          await tx.insert('debts', {'id': 'rollback', 'payload': '{}'});
          throw StateError('interrupted');
        }),
        throwsStateError,
      );
      expect(await store.db.query('debts'), isEmpty);
      expect(await store.db.query('sync_records'), isEmpty);
      expect(await store.db.query('sync_outbox'), isEmpty);
    },
  );

  test(
    'replacing a person preserves remote identity and revision history',
    () async {
      final store = await LedgerStore.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(store.db.close);
      const person = Person('Işık', []);
      await store.savePerson(person);
      final first = (await store.db.query('sync_records')).single;
      await store.savePerson(const Person('Işık', [], avatar: '🌿'));
      final second = (await store.db.query('sync_records')).single;
      expect(second['remote_id'], first['remote_id']);
      expect(second['local_revision'], 2);
    },
  );

  test(
    'clear ledger keeps ownership and queues recoverable deletions',
    () async {
      final store = await LedgerStore.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(store.db.close);
      await SyncJournal.bindOwner(store.db, 'account-a');
      await store.saveDebt(debt);
      await store.clearLedger();
      expect(store.debts, isEmpty);
      expect(store.people, isEmpty);
      expect(await SyncJournal.owner(store.db), 'account-a');
      final pending = await store.db.query('sync_outbox');
      expect(pending.length, 2);
      expect(pending.every((row) => row['deleted'] == 1), isTrue);
    },
  );

  test(
    'signed-out local clear preserves the cloud backup for next login',
    () async {
      final store = await LedgerStore.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(store.db.close);
      await SyncJournal.bindOwner(store.db, 'account-a');
      await store.saveDebt(debt);
      await store.clearLocalLedger();
      expect(store.debts, isEmpty);
      expect(store.people, isEmpty);
      expect(await SyncJournal.owner(store.db), 'account-a');
      expect(await store.db.query('sync_outbox'), isEmpty);
      expect(await store.db.query('sync_records'), isEmpty);
      expect(
        await store.db.query(
          'sync_state',
          where: 'id = ?',
          whereArgs: ['cursor'],
        ),
        isEmpty,
      );
    },
  );
}
