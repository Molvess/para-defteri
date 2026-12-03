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
    },
  );
}
