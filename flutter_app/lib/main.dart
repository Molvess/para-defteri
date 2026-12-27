import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'cloud_sync.dart';
import 'reminders.dart';
import 'store.dart';
import 'supabase_config.dart';

const _jobs = MethodChannel('com.molvess.ledger/cloud');

Future<Supabase> _initialize({bool background = false}) => Supabase.initialize(
  url: SupabaseConfig.url,
  publishableKey: SupabaseConfig.publishableKey,
  authOptions: FlutterAuthClientOptions(detectSessionInUri: !background),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (SupabaseConfig.enabled) {
    if (Platform.isAndroid) await _jobs.invokeMethod<void>('ready');
    await _initialize();
  }
  runApp(const LedgerApp());
}

@pragma('vm:entry-point')
Future<void> backgroundSync() async {
  WidgetsFlutterBinding.ensureInitialized();
  LedgerStore? store;
  var success = false;
  try {
    if (!SupabaseConfig.enabled) return;
    final supabase = await _initialize(background: true);
    final client = supabase.client;
    if (client.auth.currentSession?.isExpired == true) {
      await client.auth.refreshSession();
    }
    final user = client.auth.currentUser;
    if (user == null) {
      success = true;
      return;
    }
    store = await LedgerStore.open(background: true);
    if (store.ownerId == user.id) {
      store.syncAlarms = syncAndroidReminders;
      await CloudSync(store, client).run();
    }
    success = true;
  } on StateError {
    // A conflict or changed account needs interaction, not a tight retry.
    success = true;
  } catch (_) {
    // SQLite retains pending operations for the next network opportunity.
  } finally {
    await store?.db.close();
    await _jobs.invokeMethod<void>('done', success);
  }
}
