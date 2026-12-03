import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_sync.dart';
import 'store.dart';
import 'sync_journal.dart';
import 'recovery_page.dart';

class AccountPage extends StatefulWidget {
  final LedgerStore store;
  const AccountPage({super.key, required this.store});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  String? message;
  String? owner;
  int pending = 0;

  SupabaseClient get client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final storedOwner = await SyncJournal.owner(widget.store.db);
    final count = await CloudSync(widget.store, client).pendingCount();
    if (mounted) {
      setState(() {
        owner = storedOwner;
        pending = count;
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
          if (message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(message!),
            ),
          if (busy) const LinearProgressIndicator(),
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
