import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:para_defteri_flutter/cloud_sync.dart';
import 'package:para_defteri_flutter/ledger.dart';
import 'package:para_defteri_flutter/store.dart';
import 'package:para_defteri_flutter/sync_journal.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> signedIn(
  LedgerStore store,
  SupabaseClient client, [
  String id = 'test-user',
]) async {
  await client.auth.setInitialSession(
    jsonEncode({
      'access_token': 'test.eyJleHAiOjQxMDI0NDQ4MDB9.test',
      'token_type': 'bearer',
      'user': {
        'id': id,
        'aud': 'authenticated',
        'created_at': '2026-01-01T00:00:00Z',
        'app_metadata': {},
      },
    }),
  );
  if (id == 'test-user') await SyncJournal.bindOwner(store.db, id);
}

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
      await signedIn(store, client);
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
      await signedIn(store, client);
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
    await signedIn(store, client);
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
    final sync = CloudSync(store, client);
    final clash = (await sync.conflicts()).single;
    await sync.resolve(clash, keepLocal: true);
    final record = (await store.db.query(
      'sync_records',
      where: 'kind = ?',
      whereArgs: ['debts'],
    )).single;
    expect(record['server_revision'], 3);
  });

  group('Cloud protection', () {
    late LedgerStore store;
    late SupabaseClient client;
    late CloudSync sync;
    late List<Map<String, dynamic>> items;
    late Future<http.Response> Function(http.Request) upload;
    late Future<void> Function() beforeSnapshot;
    http.Response json(http.Request request, Object body) => http.Response(
      jsonEncode(body),
      200,
      request: request,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    const person = Person('Test', [
      BankAccount('TR470000000000000000000000', 'Test'),
    ], photo: 'aGVsbG8=');
    Map<String, dynamic> record(Person p, int revision) => {
      'remote_id': 'remote-person',
      'kind': 'people',
      'payload': p.toJson(),
      'deleted': false,
      'revision': revision,
    };

    setUp(() async {
      store = await LedgerStore.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      items = [];
      beforeSnapshot = () async {};
      upload = (request) async => throw StateError('Unexpected write');
      client = SupabaseClient(
        'https://example.supabase.co',
        'test-key',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/get_ledger_snapshot')) {
            await beforeSnapshot();
            return json(request, {'cursor': 1, 'items': items});
          }
          if (request.url.path.endsWith('/ledger_history')) {
            return json(request, []);
          }
          if (request.url.path.endsWith('/apply_ledger_change')) {
            return upload(request);
          }
          throw StateError('Unexpected request');
        }),
      );
      await signedIn(store, client);
      sync = CloudSync(store, client);
    });
    tearDown(() async {
      await store.db.close();
      await client.dispose();
    });

    test('a fresh install restores photo, bank account and schedules reminder once', () async {
      const reminder = Reminder(
        startDate: '01/01/2030',
        hour: 10,
        minute: 30,
        repeat: 'weekly',
      );
      const debt = Debt(
        id: 'test-id',
        name: 'Test',
        cents: 42,
        description: 'Test',
        date: '01/01/2026',
        income: true,
        paid: false,
        createdAt: 1,
        reminder: reminder,
      );
      items = [
        record(person, 1),
        {
          'kind': 'debts',
          'remote_id': 'remote-debt',
          'revision': 1,
          'payload': debt.toJson(),
          'deleted': false,
        },
      ];
      final scheduled = <Debt>[];
      store.syncAlarms = (debts) async {
        scheduled.addAll(debts);
      };
      await sync.run();
      expect(store.people['test']!.toJson(), person.toJson());
      expect(scheduled.single.reminder!.toJson(), reminder.toJson());
      expect(await sync.pendingCount(), 0);
    });

    test(
      'account switch during download rolls back snapshot and cursor',
      () async {
        items = [record(person, 1)];
        beforeSnapshot = () => signedIn(store, client, 'other');
        await expectLater(sync.pull(), throwsStateError);
        expect(store.people, isEmpty);
        expect(
          await store.db.query('sync_state', where: "id='cursor'"),
          isEmpty,
        );
      },
    );

    test('lost acknowledgement does not duplicate an applied change', () async {
      await store.savePerson(person);
      var sends = 0;
      upload = (request) async {
        sends++;
        final body = jsonDecode(request.body);
        items = [record(person, 1)..['remote_id'] = body['p_remote_id']];
        throw StateError('Lost response');
      };
      await expectLater(sync.run(), throwsStateError);
      expect(await sync.pendingCount(), 1);
      await sync.run();
      expect(sends, 1);
      expect(await sync.pendingCount(), 0);
      expect(store.people.length, 1);
    });

    test(
      'a second edit during upload remains queued with acknowledged base',
      () async {
        await store.savePerson(person);
        final edited = person.withPhoto('');
        upload = (request) async {
          await store.savePerson(edited);
          return json(request, 1);
        };
        await sync.run();
        expect(await sync.pendingCount(), 1);
        expect(store.people['test']!.photo, isEmpty);
        expect(
          (await store.db.query('sync_records')).single['server_revision'],
          1,
        );
      },
    );

    test(
      'concurrent person edits require a choice and stale choices are rejected',
      () async {
        items = [record(person, 1)];
        await sync.pull();
        await store.savePerson(person.withPhoto(''));
        items = [record(const Person('Test', [], avatar: 'A'), 2)];
        await expectLater(sync.run(), throwsStateError);
        final clash = (await sync.conflicts()).single;
        expect(store.people['test']!.accounts.length, 1);
        await store.savePerson(person);
        await expectLater(
          sync.resolve(clash, keepLocal: false),
          throwsStateError,
        );
        await sync.resolve((await sync.conflicts()).single, keepLocal: false);
        expect(store.people['test']!.avatar, 'A');
        expect(await sync.pendingCount(), 0);
        expect(await sync.conflicts(), isEmpty);
      },
    );
  });
}
