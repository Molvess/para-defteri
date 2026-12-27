import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_sync.dart';
import 'ledger.dart';
import 'person_avatar.dart';
import 'store.dart';
import 'sync_journal.dart';
import 'recovery_page.dart';
import 'display_date.dart';
import 'auth_feedback.dart';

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
  // Email confirmation and password recovery both return through this link.
  static const emailCallbackUrl = 'com.molvess.paradefteri://auth-callback/';
  final email = TextEditingController();
  final password = TextEditingController();
  final newPassword = TextEditingController();
  StreamSubscription<AuthState>? authSubscription;
  bool recoveringPassword = false;
  bool busy = false;
  bool passwordVisible = false;
  String? message;
  bool messageIsError = false;
  String? owner;
  int pending = 0;
  String? lastSync;
  String? lastError;
  List<LedgerConflict> conflicts = [];
  int refreshId = 0;

  SupabaseClient get client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    widget.store.syncStatus.addListener(refresh);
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
          setState(() {
            message = error is AuthException ? friendlyAuthError(error) : 'Oturum bağlantısı kurulamadı. İnternetinizi kontrol edip tekrar deneyin.';
            messageIsError = true;
          });
        }
      },
    );
    refresh();
  }

  @override
  void dispose() {
    widget.store.syncStatus.removeListener(refresh);
    authSubscription?.cancel();
    email.dispose();
    password.dispose();
    newPassword.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final id = ++refreshId;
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
    var clashes = <LedgerConflict>[];
    if (storedOwner != null && storedOwner == client.auth.currentUser?.id) {
      try {
        clashes = await CloudSync(widget.store, client).conflicts();
      } on StateError {
        return;
      }
    }
    if (mounted && refreshId == id) {
      setState(() {
        conflicts = clashes;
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
      messageIsError = false;
    });
    try {
      await operation();
      await refresh();
    } on AuthException catch (error) {
      if (mounted) {
        setState(() {
          message = friendlyAuthError(error);
          messageIsError = true;
        });
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(() {
          message = error.message;
          messageIsError = true;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          message = error is StateError
              ? error.message
              : 'İşlem tamamlanamadı. Tekrar deneyin.';
          messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget version(LedgerConflict clash, bool local) {
    if (local ? clash.deleted : clash.remote['deleted'] == true) {
      return const Text('Silindi');
    }
    final value = local
        ? clash.local
        : clash.remote['payload'] as Map<String, dynamic>;
    if (clash.kind == 'debts') {
      final d = Debt.fromJson(value);
      return Text(
        '${d.name} · ${money(d.cents)} · ${d.income ? "Alacak" : "Borç"}\n'
        '${d.date} · ${d.paid ? "Ödendi" : "Ödenmedi"}\n${d.description}\n'
        '${d.reminder?.summary ?? "Hatırlatıcı yok"}',
      );
    }
    final p = Person.fromJson(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PersonAvatar(person: p, name: p.name),
        Text(p.name),
        for (final a in p.accounts) Text('${a.label} · ${maskedIban(a.iban)}'),
      ],
    );
  }

  Future<void> compare(LedgerConflict clash) async {
    final sync = CloudSync(widget.store, client);
    final local = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hangi sürüm korunsun?'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Bu cihaz',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              version(clash, true),
              const Divider(),
              const Text(
                'Bulut',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              version(clash, false),
              const SizedBox(height: 16),
              const Text(
                'Seçtiğiniz sürüm diğerinin yerini alır ve tüm cihazlara eşitlenir.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Bulutu kullan'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cihazı kullan'),
          ),
        ],
      ),
    );
    if (local == null) return;
    await sync.resolve(clash, keepLocal: local);
    await refresh();
    await sync.run();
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
    if (confirmation != true || client.auth.currentUser?.id != user.id) return;
    await SyncJournal.bindOwner(widget.store.db, user.id);
    await widget.store.reload();
    await CloudSync(widget.store, client).run();
    if (mounted) setState(() => message = 'Defter eşitlendi.');
  }

  Future<void> recoverCloudHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Silinen bulut kayıtları kurtarılsın mı?'),
        content: const Text(
          'Bulut geçmişinde son durumu silinmiş olan kayıtların önceki sürümleri geri getirilecek. Bilerek sildiğiniz kayıtlar da geri gelebilir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Kurtar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final count = await CloudSync(
      widget.store,
      client,
    ).recoverDeletedFromHistory();
    if (mounted) {
      setState(
        () => message = count == 0
            ? 'Kurtarılabilecek bulut kaydı bulunamadı.'
            : '$count kayıt bulut geçmişinden kurtarıldı.',
      );
    }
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
                : user == null
                ? 'Yerel kayıtlar bu cihazda. Eşitlemek için bağlı hesaba giriş yapın.'
                : owner == user.id
                ? 'Bu defter giriş yaptığınız hesaba bağlı.'
                : 'Bu defter farklı bir hesaba bağlı. Eşitleme kapalı.',
          ),
          Text('Gönderilmeyi bekleyen işlem: $pending'),
          Text(
            lastSync == null
                ? 'Henüz başarılı eşitleme yok.'
                : 'Son başarılı eşitleme: ${displayDate(lastSync)}',
          ),
          if (user != null && user.id == owner)
            for (final clash in conflicts)
              Card(
                child: ListTile(
                  title: Text('Çakışma · ${clash.local['name']}'),
                  subtitle: Text(
                    clash.kind == 'debts' ? 'Borç veya alacak' : 'Kişi',
                  ),
                  trailing: const Icon(Icons.compare_arrows),
                  onTap: busy ? null : () => action(() => compare(clash)),
                ),
              ),
          if (user != null && lastError != null && conflicts.isEmpty)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'Son eşitleme tamamlanamadı. Ana ekranda aşağı çekerek tekrar deneyin.',
                ),
              ),
            ),
          if (message != null)
            Card(
              color: messageIsError
                  ? Theme.of(context).colorScheme.errorContainer
                  : Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      messageIsError
                          ? Icons.info_outline
                          : Icons.check_circle_outline,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(message!)),
                  ],
                ),
              ),
            ),
          if (recoveringPassword && user != null) ...[
            const SizedBox(height: 20),
            TextField(
              controller: newPassword,
              obscureText: !passwordVisible,
              decoration: InputDecoration(
                labelText: 'Yeni şifre',
                suffixIcon: IconButton(
                  tooltip: passwordVisible ? 'Şifreyi gizle' : 'Şifreyi göster',
                  onPressed: () =>
                      setState(() => passwordVisible = !passwordVisible),
                  icon: Icon(
                    passwordVisible ? Icons.visibility_off : Icons.visibility,
                  ),
                ),
              ),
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
              obscureText: !passwordVisible,
              decoration: InputDecoration(
                labelText: 'Şifre',
                suffixIcon: IconButton(
                  tooltip: passwordVisible ? 'Şifreyi gizle' : 'Şifreyi göster',
                  onPressed: () =>
                      setState(() => passwordVisible = !passwordVisible),
                  icon: Icon(
                    passwordVisible ? Icons.visibility_off : Icons.visibility,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => action(() async {
                      final validation = validateCredentials(
                        email.text,
                        password.text,
                        registering: false,
                      );
                      if (validation != null) throw FormatException(validation);

                      await client.auth.signInWithPassword(
                        email: email.text.trim(),
                        password: password.text,
                      );
                      final signedIn = client.auth.currentUser!;
                      final existingOwner = await SyncJournal.owner(
                        widget.store.db,
                      );
                      if (existingOwner == null &&
                          widget.store.debts.isEmpty &&
                          widget.store.people.isEmpty) {
                        await SyncJournal.bindOwner(
                          widget.store.db,
                          signedIn.id,
                        );
                        await widget.store.reload();
                      }
                      if (await SyncJournal.owner(widget.store.db) ==
                          signedIn.id) {
                        await CloudSync(widget.store, client).run();
                        if (mounted) {
                          setState(() => message = 'Bulut defteri yüklendi.');
                        }
                      }
                      if (mounted) setState(() {});
                    }),
              child: const Text('Giriş yap'),
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => action(() async {
                      final validation = validateCredentials(
                        email.text,
                        password.text,
                        registering: true,
                      );
                      if (validation != null) throw FormatException(validation);
                      await client.auth.signUp(
                        email: email.text.trim(),
                        password: password.text,
                        emailRedirectTo: emailCallbackUrl,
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
                      final validation = validateEmail(email.text);
                      if (validation != null) throw FormatException(validation);
                      await client.auth.resetPasswordForEmail(
                        email.text.trim(),
                        redirectTo: emailCallbackUrl,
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
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Ana ekranda aşağı çekerek eşitleyebilirsiniz.'),
              ),
            if (owner == user.id)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecoveryPage(store: widget.store),
                        ),
                      ),
                child: const Text('Aktarım geçmişi'),
              ),
            if (owner == user.id && pending == 0)
              TextButton(
                onPressed: busy ? null : () => action(recoverCloudHistory),
                child: const Text('Silinen bulut kayıtlarını kurtar'),
              ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => action(() async {
                      await signOutOfLedger(client);
                      await widget.store.db.delete(
                        'sync_state',
                        where: 'id = ?',
                        whereArgs: ['last_error'],
                      );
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
