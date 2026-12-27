import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_sync.dart';
import 'store.dart';
import 'sync_journal.dart';

/// Best-effort foreground sync. SQLite remains authoritative while offline.
class CloudCoordinator with WidgetsBindingObserver {
  final LedgerStore store;
  final SupabaseClient client;
  Timer? _timer;
  StreamSubscription<AuthState>? _auth;
  static const _jobs = MethodChannel('com.molvess.ledger/cloud');
  bool? _scheduled;
  bool _disposed = false;
  bool _running = false;
  bool _again = false;
  CloudCoordinator(this.store, this.client) {
    WidgetsBinding.instance.addObserver(this);
    store.addListener(schedule);
    if (Platform.isAndroid) {
      _jobs.setMethodCallHandler((call) async {
        if (call.method == 'sync' &&
            client.auth.currentUser?.id == store.ownerId &&
            store.ownerId != null) {
          await CloudSync(store, client).run();
        }
      });
    }
    _auth = client.auth.onAuthStateChange.listen(
      (_) => schedule(),
      onError: (Object error, StackTrace stackTrace) {
        // Offline token refresh is retried on resume or the next timer tick.
      },
    );
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => schedule());
    schedule();
  }

  Future<void> schedule() async {
    if (_disposed) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      final user = client.auth.currentUser;
      final enabled =
          user != null && await SyncJournal.owner(store.db) == user.id;
      if (Platform.isAndroid && _scheduled != enabled) {
        try {
          await _jobs.invokeMethod<void>('schedule', enabled);
          _scheduled = enabled;
        } on PlatformException {
          // Foreground sync stays available if Android refuses scheduling.
        }
      }
      if (!enabled || _disposed) return;
      await CloudSync(store, client).run();
    } catch (error) {
      if (client.auth.currentUser == null) return;
      await store.db.insert('sync_state', {
        'id': 'last_error',
        'value': error is StateError ? 'attention' : 'retry',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      store.syncStatus.value++;
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        unawaited(schedule());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) schedule();
  }

  void dispose() {
    _disposed = true;
    if (Platform.isAndroid) _jobs.setMethodCallHandler(null);
    _timer?.cancel();
    _auth?.cancel();
    store.removeListener(schedule);
    WidgetsBinding.instance.removeObserver(this);
  }
}
