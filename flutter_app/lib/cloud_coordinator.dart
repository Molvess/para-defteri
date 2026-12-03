import 'dart:async';

import 'package:flutter/widgets.dart';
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
  CloudCoordinator(this.store, this.client) {
    WidgetsBinding.instance.addObserver(this);
    store.addListener(schedule);
    _auth = client.auth.onAuthStateChange.listen((_) => schedule());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => schedule());
    schedule();
  }

  Future<void> schedule() async {
    if (_running) return;
    _running = true;
    try {
      final user = client.auth.currentUser;
      if (user == null || await SyncJournal.owner(store.db) != user.id) return;
      await CloudSync(store, client).run();
    } catch (_) {
      // Pending operations stay in SQLite. The account screen exposes retry.
    } finally {
      _running = false;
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
