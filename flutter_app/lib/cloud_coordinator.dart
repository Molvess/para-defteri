import 'dart:async';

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
  bool _running = false;
  bool _again = false;
  CloudCoordinator(this.store, this.client) {
    WidgetsBinding.instance.addObserver(this);
    store.addListener(schedule);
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
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      final user = client.auth.currentUser;
      if (user == null || await SyncJournal.owner(store.db) != user.id) return;
      await CloudSync(store, client).run();
    } catch (error) {
      await store.db.insert('sync_state', {
        'id': 'last_error',
        'value': '$error',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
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
    _timer?.cancel();
    _auth?.cancel();
    store.removeListener(schedule);
    WidgetsBinding.instance.removeObserver(this);
  }
}
