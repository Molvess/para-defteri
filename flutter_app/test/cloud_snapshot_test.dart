import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:para_defteri_flutter/cloud_sync.dart';
import 'package:para_defteri_flutter/ledger.dart';
import 'package:para_defteri_flutter/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'fresh device restores current state after history was pruned',
    () async {
      const debt = Debt(
        id: 'remote-debt',
        name: 'Işık',
        cents: 12345,
        description: 'Test',
        date: '03/12/2026',
        income: true,
        paid: false,
        createdAt: 1,
      );
      final requests = <String>[];
      final httpClient = MockClient((request) async {
        requests.add(request.url.path);
        if (request.url.path.endsWith('/rpc/get_ledger_snapshot')) {
          return http.Response(
            jsonEncode({
              'cursor': 42,
              'items': [
                {
                  'remote_id': 'stable-remote-debt',
                  'kind': 'debts',
                  'payload': debt.toJson(),
                  'deleted': false,
                  'revision': 2,
                },
                {
                  'remote_id': 'deleted-before-install',
                  'kind': 'people',
                  'payload': null,
                  'deleted': true,
                  'revision': 4,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.url.path.endsWith('/ledger_history')) {
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        throw StateError('Unexpected request: ${request.url}');
      });
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        httpClient: httpClient,
      );
      final store = await LedgerStore.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(() async {
        await store.db.close();
        client.dispose();
      });
      await CloudSync(store, client).pull();
      expect(store.debts.single.toJson(), debt.toJson());
      expect(await store.db.query('sync_outbox'), isEmpty);
      expect(
        (await store.db.query('sync_records')).single['server_revision'],
        2,
      );
      expect(
        (await store.db.query(
          'sync_state',
          where: 'id = ?',
          whereArgs: ['cursor'],
        )).single['value'],
        '42',
      );
      expect(requests, contains('/rest/v1/rpc/get_ledger_snapshot'));
      await store.clearLocalLedger();
      expect(store.debts, isEmpty);
      await CloudSync(store, client).pull();
      expect(store.debts.single.toJson(), debt.toJson());
      expect(await store.db.query('sync_outbox'), isEmpty);
    },
  );

  test(
    'JSON import adopts cloud identities and keeps the local photo',
    () async {
      const localPerson = Person('Işık', [], photo: 'aGVsbG8=');
      const debt = Debt(
        id: 'same-debt',
        name: 'Işık',
        cents: 100,
        description: '',
        date: '03/12/2026',
        income: true,
        paid: false,
        createdAt: 1,
      );
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/rpc/get_ledger_snapshot')) {
            return http.Response(
              jsonEncode({
                'cursor': 2,
                'items': [
                  {
                    'remote_id': 'remote-person',
                    'kind': 'people',
                    'payload': const Person('Işık', []).toJson(),
                    'deleted': false,
                    'revision': 1,
                  },
                  {
                    'remote_id': 'remote-debt',
                    'kind': 'debts',
                    'payload': debt.toJson(),
                    'deleted': false,
                    'revision': 1,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      final store = await LedgerStore.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(() async {
        await store.db.close();
        client.dispose();
      });
      await store.savePerson(localPerson);
      await store.saveDebt(debt);
      await CloudSync(store, client).pull();
      expect(store.people['ışık']!.photo, localPerson.photo);
      expect(store.debts.single.id, debt.id);
      final records = await store.db.query('sync_records');
      expect(records.map((r) => r['remote_id']).toSet(), {
        'remote-person',
        'remote-debt',
      });
      expect((await store.db.query('sync_outbox')).length, 1);
    },
  );

  test('pending deletion keeps the local tombstone after cloud pull', () async {
    const debt = Debt(
      id: 'same-debt',
      name: 'Işık',
      cents: 100,
      description: '',
      date: '03/12/2026',
      income: true,
      paid: false,
      createdAt: 1,
    );
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/rpc/get_ledger_snapshot')) {
          return http.Response(
            jsonEncode({
              'cursor': 1,
              'items': [
                {
                  'remote_id': 'cloud-debt',
                  'kind': 'debts',
                  'payload': debt.toJson(),
                  'deleted': false,
                  'revision': 3,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    final store = await LedgerStore.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    addTearDown(() async {
      await store.db.close();
      client.dispose();
    });
    await store.saveDebt(debt);
    await store.clearLedger();
    await CloudSync(store, client).pull();
    expect(store.debts, isEmpty);
    final pending = (await store.db.query(
      'sync_outbox',
      where: 'kind = ?',
      whereArgs: ['debts'],
    )).single;
    expect(pending['deleted'], 1);
    expect(pending['remote_id'], 'cloud-debt');
    final record = (await store.db.query(
      'sync_records',
      where: 'kind = ?',
      whereArgs: ['debts'],
    )).single;
    expect(record['server_revision'], 3);
  });
}
