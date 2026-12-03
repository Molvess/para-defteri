import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_sync.dart';
import 'store.dart';
import 'sync_journal.dart';
import 'recovery_page.dart';

class AccountPage extends StatefulWidget {
  final LedgerStore store;
  final bool initialPasswordRecovery;
  final VoidCallback? onRecoveryDone;
  const AccountPage({
    super.key,
    required this.store,
    this.initialPasswordRecovery = false,
    this.onRecoveryDone,
  });

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  static const callbackUrl = 'com.molvess.paradefteri://auth-callback/';
  final email = TextEditingController();
  final password = TextEditingController();
  final newPassword = TextEditingController();
  StreamSubscription<AuthState>? authSubscription;
  bool recoveringPassword = false;
  bool busy = false;
  String? message;
  String? owner;
  int pending = 0;
  String? lastSync;
  String? lastError;

  SupabaseClient get client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    recoveringPassword = widget.initialPasswordRecovery;
    authSubscription = client.auth.onAuthStateChange.listen(
      (state) {
        if (!mounted) return;
        setState(() {
          if (state.event == AuthChangeEvent.passwordRecovery) {
            recoveringPassword = true;
            message = 'Yeni şifrenizi belirleyin.';
          }
        });
        refresh();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (mounted) {
          setState(() => message = 'Oturum bağlantısı kurulamadı: $error');
        }
      },
    );
    refresh();
  }

  @override
  void dispose() {
    authSubscription?.cancel();
    email.dispose();
    password.dispose();
    newPassword.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final storedOwner = await SyncJournal.owner(widget.store.db);
    final count = await CloudSync(widget.store, client).pendingCount();
    final state = await widget.store.db.query(
      'sync_state',
      where: 'id IN (?, ?)',
      whereArgs: ['last_sync', 'last_error'],
    );
    final values = {
      for (final row in state) row['id'] as String: row['value'] as String,
    };
    if (mounted) {
      setState(() {
        owner = storedOwner;
        pending = count;
        lastSync = values['last_sync'];
        lastError = values['last_error'];
      });
    }
  }

  Future<void> action(Future<void> Function() operation) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await operation();
      await refresh();
    } on AuthException catch (error) {
      if (mounted) setState(() => message = error.message);
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> connectLedger() async {
    final user = client.auth.currentUser;
    if (user == null) throw StateError('Önce giriş yapın.');
    final confirmation = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bu defteri hesaba bağla'),
        content: Text(
          'Bu cihazdaki ${widget.store.debts.length} borç ve ${widget.store.people.length} kişi kaydı ${user.email ?? 'bu hesaba'} bağlanacak. Defter sonra başka hesaba aktarılamaz. Kayıtlar cihazdan silinmez.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Bağla'),
          ),
        ],
      ),
    );
    if (confirmation != true) return;
    await SyncJournal.bindOwner(widget.store.db, user.id);
    await CloudSync(widget.store, client).run();
    if (mounted) setState(() => message = 'Defter eşitlendi.');
  }

  @override
  Widget build(BuildContext context) {
    final user = client.auth.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Hesap ve yedekleme')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            user == null ? 'Yerel kullanım' : 'Giriş: ${user.email ?? user.id}',
          ),
          const SizedBox(height: 8),
          Text(
            owner == null
                ? 'Bu defter henüz bir hesaba bağlı değil.'
                : owner == user?.id
                ? 'Bu defter giriş yaptığınız hesaba bağlı.'
                : 'Bu defter farklı bir hesaba bağlı. Eşitleme kapalı.',
          ),
          Text('Gönderilmeyi bekleyen işlem: $pending'),
          Text(
            lastSync == null
                ? 'Henüz başarılı eşitleme yok.'
                : 'Son başarılı eşitleme: ${DateTime.tryParse(lastSync!)?.toLocal() ?? lastSync}',
          ),
          if (lastError != null) Text('Son eşitleme hatası: $lastError'),
          if (message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(message!),
            ),
          if (busy) const LinearProgressIndicator(),
          if (recoveringPassword && user != null) ...[
            const SizedBox(height: 20),
            TextField(
              controller: newPassword,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Yeni şifre'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => action(() async {
                      if (newPassword.text.length < 8) {
                        throw StateError('Şifre en az 8 karakter olmalı.');
                      }
                      await client.auth.updateUser(
                        UserAttributes(password: newPassword.text),
                      );
                      newPassword.clear();
                      if (mounted) {
                        setState(() {
                          recoveringPassword = false;
                          message = 'Şifre güncellendi.';
                        });
                        widget.onRecoveryDone?.call();
                      }
                    }),
              child: const Text('Yeni şifreyi kaydet'),
            ),
          ],
          if (user == null) ...[
            const SizedBox(height: 20),
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-posta'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Şifre'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => action(() async {
                      await client.auth.signInWithPassword(
                        email: email.text.trim(),
                        password: password.text,
                      );
                      if (mounted) setState(() {});
                    }),
              child: const Text('Giriş yap'),
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => action(() async {
                      await client.auth.signUp(
                        email: email.text.trim(),
                        password: password.text,
                        emailRedirectTo: callbackUrl,
                      );
                      if (mounted) {
                        setState(
                          () => message =
                              'E-posta doğrulama bağlantısını kontrol edin.',
                        );
                      }
                    }),
              child: const Text('E-posta ile kayıt ol'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => action(() async {
                      await client.auth.resetPasswordForEmail(
                        email.text.trim(),
                        redirectTo: callbackUrl,
                      );
                      if (mounted) {
                        setState(
                          () => message =
                              'Şifre sıfırlama bağlantısı gönderildi.',
                        );
                      }
                    }),
              child: const Text('Şifremi unuttum'),
            ),
            if (const bool.fromEnvironment('GOOGLE_AUTH_ENABLED'))
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => action(() async {
                        await client.auth.signInWithOAuth(
                          OAuthProvider.google,
                          redirectTo: callbackUrl,
                          authScreenLaunchMode: LaunchMode.externalApplication,
                        );
                      }),
                child: const Text('Google ile devam et'),
              ),
          ] else ...[
            const SizedBox(height: 20),
            if (owner == null)
              FilledButton(
                onPressed: busy ? null : () => action(connectLedger),
                child: const Text('Yerel defterimi hesaba bağla'),
              ),
            if (owner == user.id)
              FilledButton(
                onPressed: busy
                    ? null
                    : () => action(() async {
                        await CloudSync(widget.store, client).run();
                        if (mounted) {
                          setState(() => message = 'Eşitleme tamamlandı.');
                        }
                      }),
                child: const Text('Şimdi eşitle'),
              ),
            if (owner == user.id)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecoveryPage(
                            sync: CloudSync(widget.store, client),
                          ),
                        ),
                      ),
                child: const Text('Değişiklik geçmişi'),
              ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => action(() async {
                      await client.auth.signOut();
                      if (mounted) setState(() {});
                    }),
              child: const Text('Çıkış yap'),
            ),
          ],
        ],
      ),
    );
  }
}
