import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'display_date.dart';
import 'evdeyim_dialogs.dart';
import 'evdeyim_group_page.dart';
import 'evdeyim_qr.dart';
import 'ledger.dart';
import 'shared_models.dart';
import 'shared_repository.dart';

class EvdeyimSendeyimPage extends StatefulWidget {
  final SharedLedgerRepository repository;
  final VoidCallback? onOpenAccount;

  const EvdeyimSendeyimPage({
    super.key,
    required this.repository,
    this.onOpenAccount,
  });

  @override
  State<EvdeyimSendeyimPage> createState() => _EvdeyimSendeyimPageState();
}

class _EvdeyimSendeyimPageState extends State<EvdeyimSendeyimPage>
    with WidgetsBindingObserver {
  EvdeyimOverview? overview;
  bool loading = false;
  bool busy = false;
  bool schemaNotDeployed = false;
  bool authRequired = false;
  String? errorMessage;
  int mutualFilter = 0; // 0: Tümü, 1: Alacak, 2: Borç, 3: Aktif, 4: Ödendi

  StreamSubscription<void>? _changesSub;
  bool _silentRefreshing = false;
  bool _queuedSilentRefresh = false;
  Future<void>? _inFlightSilentRefresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribeChanges();
    if (widget.repository.isSignedIn) {
      load();
    }
  }

  void _subscribeChanges() {
    _changesSub?.cancel();
    _changesSub = null;
    if (!widget.repository.isSignedIn) return;
    _changesSub = widget.repository.watchChanges().listen(
      (_) => unawaited(silentRefresh()),
      onError: (Object _, StackTrace _) {},
    );
  }

  @override
  void didUpdateWidget(EvdeyimSendeyimPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _subscribeChanges();
      if (widget.repository.isSignedIn) {
        load();
      } else {
        setState(() {
          overview = null;
          loading = false;
          authRequired = true;
          schemaNotDeployed = false;
          errorMessage = null;
        });
      }
    } else if (_changesSub == null && widget.repository.isSignedIn) {
      _subscribeChanges();
    }
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(silentRefresh());
    }
  }

  Future<void> silentRefresh() {
    if (!mounted || !widget.repository.isSignedIn) {
      return Future<void>.value();
    }
    if (busy || loading) {
      _queuedSilentRefresh = true;
      return Future<void>.value();
    }
    if (_silentRefreshing) {
      _queuedSilentRefresh = true;
      return _inFlightSilentRefresh ?? Future<void>.value();
    }
    final future = _runSilentRefresh();
    _inFlightSilentRefresh = future;
    return future;
  }

  Future<void> _runSilentRefresh() async {
    _silentRefreshing = true;
    try {
      final fetched = await widget.repository.fetchOverview();
      if (!mounted) return;
      setState(() {
        overview = fetched;
        errorMessage = null;
        schemaNotDeployed = false;
        authRequired = false;
      });
    } catch (_) {
      // Silent refresh never disturbs the user or clears existing data.
    } finally {
      _silentRefreshing = false;
      _inFlightSilentRefresh = null;
      if (_queuedSilentRefresh && mounted && !busy && !loading) {
        _queuedSilentRefresh = false;
        unawaited(silentRefresh());
      }
    }
  }

  Future<void> load() async {
    if (!widget.repository.isSignedIn) {
      setState(() {
        overview = null;
        loading = false;
        authRequired = true;
        schemaNotDeployed = false;
        errorMessage = null;
      });
      return;
    }
    if (_changesSub == null) {
      _subscribeChanges();
    }
    setState(() {
      loading = true;
      errorMessage = null;
      schemaNotDeployed = false;
      authRequired = false;
    });
    try {
      final fetched = await widget.repository.fetchOverview();
      if (mounted) {
        setState(() {
          overview = fetched;
          loading = false;
        });
      }
    } on SharedLedgerException catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          schemaNotDeployed = e.schemaNotDeployed;
          authRequired = e.authRequired;
          errorMessage = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          errorMessage = sharedErrorText(e);
        });
      }
    }
  }

  Future<void> runAction(
    Future<void> Function() work, {
    String? successMessage,
  }) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await work();
    } catch (e) {
      if (mounted) {
        notice(context, sharedErrorText(e));
        setState(() => busy = false);
      }
      return;
    }
    if (mounted && successMessage != null) {
      notice(context, successMessage);
    }
    _queuedSilentRefresh = false;
    try {
      final fetched = await widget.repository.fetchOverview();
      if (mounted) {
        setState(() {
          overview = fetched;
          errorMessage = null;
          schemaNotDeployed = false;
          authRequired = false;
        });
      }
    } catch (_) {
      // Action already succeeded; background refresh will catch up quietly.
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (_queuedSilentRefresh && !loading) {
          _queuedSilentRefresh = false;
          unawaited(silentRefresh());
        }
      }
    }
  }

  Future<void> editProfileName() async {
    final current = overview?.profile;
    if (current == null || busy) return;
    final updated = await showEditProfileNameDialog(
      context,
      widget.repository,
      current.displayName,
    );
    if (updated != null && mounted) {
      notice(context, 'Görünen ad güncellendi.');
      await silentRefresh();
    }
  }

  Future<void> createGroup() async {
    if (busy) return;
    final created = await showCreateGroupDialog(context, widget.repository);
    if (created != null && mounted) {
      notice(context, '"${created.name}" grubu oluşturuldu.');
      await silentRefresh();
    }
  }

  Future<void> joinGroup() async {
    if (busy) return;
    final result = await showJoinGroupDialog(context, widget.repository);
    if (result != null && mounted) {
      notice(
        context,
        result.alreadyMember
            ? '"${result.groupName}" grubunun zaten üyesisiniz.'
            : '"${result.groupName}" grubuna katıldınız.',
      );
      await silentRefresh();
    }
  }

  Future<void> openGroup(String groupId) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EvdeyimGroupPage(
          repository: widget.repository,
          groupId: groupId,
          initialOverview: overview,
        ),
      ),
    );
    if (mounted && widget.repository.isSignedIn) {
      await silentRefresh();
    }
  }

  Future<void> openMutualDialog([SharedObligation? editing]) async {
    if (busy) return;
    final saved = await showMutualDebtDialog(
      context,
      repo: widget.repository,
      editing: editing,
    );
    if (saved == true && mounted) {
      await silentRefresh();
    }
  }

  Future<void> editGroupExpenseForObligation(SharedObligation obligation) async {
    final data = overview;
    if (data == null || obligation.groupId == null || obligation.expenseId == null) {
      return;
    }
    final group = data.groupById(obligation.groupId!);
    if (group == null) return;
    GroupExpense? expense;
    for (final e in group.expenses) {
      if (e.id == obligation.expenseId) {
        expense = e;
        break;
      }
    }
    if (expense == null) return;
    final saved = await showGroupExpenseDialog(
      context,
      repo: widget.repository,
      group: group,
      editingExpense: expense,
      existingObligations: data.expenseObligations(expense.id),
    );
    if (saved == true && mounted) {
      await silentRefresh();
    }
  }

  bool canEditGroupExpense(EvdeyimOverview data, SharedObligation obligation) {
    if (!obligation.isGroup ||
        obligation.groupId == null ||
        obligation.expenseId == null) {
      return false;
    }
    final me = data.profile.userId;
    final group = data.groupById(obligation.groupId!);
    if (group == null) return false;
    for (final e in group.expenses) {
      if (e.id == obligation.expenseId) {
        return e.canEdit(me, isGroupAdmin: group.isAdmin);
      }
    }
    return false;
  }

  Future<void> approveObligation(SharedObligation obligation) => runAction(
    () => widget.repository.respondObligation(
      obligationId: obligation.id,
      approve: true,
    ),
    successMessage: 'Borç kaydı onaylandı.',
  );

  Future<void> disputeObligation(SharedObligation obligation) async {
    final reason = await showReasonDialog(
      context,
      title: 'Kayda itiraz et',
      label: 'İtiraz gerekçesi',
      confirmText: 'İtiraz et',
      requiredReason: true,
    );
    if (reason == null || !mounted) return;
    await runAction(
      () => widget.repository.respondObligation(
        obligationId: obligation.id,
        approve: false,
        reason: reason,
      ),
      successMessage: 'İtiraz kaydedildi.',
    );
  }

  Future<void> markPaid(SharedObligation obligation) async {
    final note = await showReasonDialog(
      context,
      title: 'Ödeme bildir',
      label: 'Ödeme notu (isteğe bağlı, örn. FAST / elden)',
      confirmText: 'Ödedim',
    );
    if (note == null || !mounted) return;
    await runAction(
      () => widget.repository.markObligationPaid(
        obligationId: obligation.id,
        note: note.isEmpty ? null : note,
      ),
      successMessage: 'Ödeme bildirimi gönderildi; alacaklı onayı bekleniyor.',
    );
  }

  Future<void> confirmPayment(
    SharedObligation obligation, {
    required bool confirm,
  }) async {
    String? reason;
    if (!confirm) {
      reason = await showReasonDialog(
        context,
        title: 'Ödemeyi reddet',
        label: 'Açıklama (örn. hesapta görünmüyor)',
        confirmText: 'Almadım',
        requiredReason: true,
      );
      if (reason == null || !mounted) return;
    }
    await runAction(
      () => widget.repository.confirmObligationPayment(
        obligationId: obligation.id,
        confirm: confirm,
        reason: reason,
      ),
      successMessage: confirm
          ? 'Ödeme teslim alındı ve kapatıldı.'
          : 'Ödeme reddedildi; kayıt tekrar aktif oldu.',
    );
  }

  Future<void> cancelObligation(SharedObligation obligation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Borç isteği iptal edilsin mi?'),
        content: SingleChildScrollView(
          child: Text(
            '${money(obligation.cents)} · ${obligation.description} kaydı iptal edilecek.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('İptal et'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await runAction(
      () => widget.repository.cancelObligation(obligation.id),
      successMessage: 'İstek iptal edildi.',
    );
  }

  Widget buildSignedOutView(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('EvdeyimSendeyim')),
      body: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.groups_2_outlined,
                          size: 30,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Bulut hesabı gerekli',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'EvdeyimSendeyim ve karşılıklı borçlar bulut hesabı gerektirir. Kişisel defteriniz hesapsız çevrimdışı çalışmaya devam eder; mevcut borçlarınız, IBAN\'larınız ve fotoğraflarınız başkalarıyla paylaşılmaz.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          height: 1.45,
                          color: scheme.onSurface.withValues(alpha: 0.8),
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: widget.onOpenAccount,
                        icon: const Icon(Icons.cloud_outlined, size: 18),
                        label: const Text('Hesap ve yedekleme ekranını aç'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildSchemaWarningView(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('EvdeyimSendeyim'),
        actions: [
          IconButton(
            tooltip: 'Tekrar dene',
            onPressed: loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.cloud_off_outlined,
                        size: 42,
                        color: tone(context, amber),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Sunucu şeması henüz uygulanmamış',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        errorMessage ??
                            'EvdeyimSendeyim sunucu tabloları ve RPC fonksiyonları Supabase projesine henüz uygulanmamış. SQL migration dosyasını çalıştırdıktan sonra tekrar deneyin.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          height: 1.45,
                          color: scheme.onSurface.withValues(alpha: 0.78),
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: loading ? null : load,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Tekrar dene'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildProfileStrip(BuildContext context, SharedProfile profile) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: Row(
          children: [
            evdeyimInitialAvatar(context, profile.displayName, size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    profile.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Kod: ${profile.userCode}',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Kullanıcı kodunu kopyala',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              padding: EdgeInsets.zero,
              onPressed: () => copySharedText(
                context,
                profile.userCode,
                'Kullanıcı kodunuz panoya kopyalandı.',
              ),
              icon: const Icon(Icons.copy_outlined, size: 18),
            ),
            IconButton(
              tooltip: 'Kullanıcı QR kodunu göster',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              padding: EdgeInsets.zero,
              onPressed: () => showEvdeyimQrDialog(
                context,
                title: 'Kullanıcı QR kodu',
                subtitle: profile.displayName,
                qrData: EvdeyimQrCodec.encodeUserCode(profile.userCode),
                displayCode: profile.userCode,
              ),
              icon: const Icon(Icons.qr_code_2, size: 19),
            ),
            IconButton(
              tooltip: 'Görünen adı düzenle',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              padding: EdgeInsets.zero,
              onPressed: busy ? null : editProfileName,
              icon: const Icon(Icons.edit_outlined, size: 18),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildObligationCard(
    BuildContext context,
    EvdeyimOverview data,
    SharedObligation obligation, {
    String? highlightBanner,
  }) {
    final me = data.profile.userId;
    final scheme = Theme.of(context).colorScheme;
    final isParticipant = obligation.isParticipant(me);
    final isReceivable = obligation.isCreditor(me);
    final dirColor = !isParticipant
        ? scheme.primary
        : tone(context, isReceivable ? green : red);
    final headerName = isParticipant
        ? obligation.counterpartyName(me)
        : '${obligation.debtorName} → ${obligation.creditorName}';
    final amountPrefix = !isParticipant
        ? ''
        : isReceivable
        ? '+ '
        : '− ';
    final directionTag = !isParticipant
        ? 'GRUP PAYI'
        : isReceivable
        ? 'ALACAK'
        : 'BORÇ';
    final canEditMutual = obligation.canEditMutual(me);
    final canEditGroup = canEditGroupExpense(data, obligation);

    final hasActions =
        obligation.needsMyApproval(me) ||
        obligation.canMarkPaid(me) ||
        obligation.needsMyPaymentConfirmation(me) ||
        canEditMutual ||
        canEditGroup ||
        obligation.canCancel(me);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                evdeyimInitialAvatar(
                  context,
                  isParticipant
                      ? obligation.counterpartyName(me)
                      : obligation.debtorName,
                  size: 40,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        headerName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        obligation.isGroup
                            ? 'Grup · ${obligation.groupName ?? 'Ortak harcama'}'
                            : 'Bireysel karşılıklı borç',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                      const SizedBox(height: 6),
                      statusBadge(context, obligation.status),
                    ],
                  ),
                ),
              ],
            ),
            if (highlightBanner != null) ...[
              const SizedBox(height: 10),
              evdeyimInfoBanner(
                context,
                highlightBanner,
                icon: Icons.payments_outlined,
                accent: amber,
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '$amountPrefix${money(obligation.cents)}',
                  style: TextStyle(
                    color: dirColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                  ),
                ),
                Text(
                  directionTag,
                  style: TextStyle(
                    color: dirColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                if (obligation.version > 1)
                  Text(
                    'v${obligation.version}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: tone(context, amber),
                    ),
                  ),
              ],
            ),
            if (obligation.previousCents != null) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: tone(context, amber).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: tone(context, amber).withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  'Önceki: ${money(obligation.previousCents!)} → Yeni: ${money(obligation.cents)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tone(context, amber),
                  ),
                ),
              ),
            ],
            if (obligation.description.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(obligation.description),
            ],
            const SizedBox(height: 6),
            Text(
              'Tarih: ${obligation.dueDate}',
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSurface.withValues(alpha: 0.62),
              ),
            ),
            if (obligation.disputeReason != null &&
                obligation.disputeReason!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'İtiraz / not: ${obligation.disputeReason}',
                style: TextStyle(
                  fontSize: 12.5,
                  color: tone(context, red),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (obligation.paymentNote != null &&
                obligation.paymentNote!.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Ödeme notu: ${obligation.paymentNote}',
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.onSurface.withValues(alpha: 0.72),
                ),
              ),
            ],
            if (hasActions) ...[
              const Divider(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (obligation.needsMyApproval(me)) ...[
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => approveObligation(obligation),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Onayla'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => disputeObligation(obligation),
                      style: subtleActionButtonStyle(context, red),
                      icon: const Icon(Icons.report_problem_outlined, size: 18),
                      label: const Text('İtiraz et'),
                    ),
                  ],
                  if (obligation.canMarkPaid(me))
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => markPaid(obligation),
                      style: subtleActionButtonStyle(context, green),
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: const Text('Ödedim'),
                    ),
                  if (obligation.needsMyPaymentConfirmation(me)) ...[
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => confirmPayment(obligation, confirm: true),
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text('Teslim aldım'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => confirmPayment(obligation, confirm: false),
                      style: subtleActionButtonStyle(context, red),
                      icon: const Icon(Icons.close, size: 18),
                      label: const Text('Almadım'),
                    ),
                  ],
                  if (canEditMutual)
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => openMutualDialog(obligation),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Düzenle'),
                    )
                  else if (canEditGroup &&
                      obligation.status == ObligationStatus.disputed)
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => editGroupExpenseForObligation(obligation),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Düzenle'),
                    ),
                  if (obligation.canCancel(me))
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => cancelObligation(obligation),
                      style: subtleActionButtonStyle(context, red),
                      icon: const Icon(Icons.cancel_outlined, size: 18),
                      label: const Text('İptal et'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget buildSectionTitle(BuildContext context, String title, int count) =>
      Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );

  Widget buildPendingTab(BuildContext context, EvdeyimOverview data) {
    final me = data.profile.userId;
    final summary = data.balanceSummary();
    final netColor = summary.netActiveCents >= 0 ? green : red;
    final pendingTotal =
        summary.pendingApprovalReceivableCents +
        summary.pendingApprovalPayableCents;

    final incomingApprovals = data.obligations
        .where((o) => o.needsMyApproval(me))
        .toList(growable: false);
    final incomingPayments = data.obligations
        .where((o) => o.needsMyPaymentConfirmation(me))
        .toList(growable: false);
    final disputed = data.obligations
        .where(
          (o) =>
              o.status == ObligationStatus.disputed &&
              (o.createdBy == me || o.isParticipant(me)),
        )
        .toList(growable: false);
    final waitingCounterparty = data.obligations
        .where(
          (o) =>
              (o.createdBy == me || o.isParticipant(me)) &&
              ((o.status == ObligationStatus.pendingApproval &&
                      !o.needsMyApproval(me)) ||
                  (o.status == ObligationStatus.paymentPending &&
                      !o.needsMyPaymentConfirmation(me))),
        )
        .toList(growable: false);

    final allEmpty =
        incomingApprovals.isEmpty &&
        incomingPayments.isEmpty &&
        disputed.isEmpty &&
        waitingCounterparty.isEmpty;

    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'GENEL ORTAK BAKİYE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    children: [
                      evdeyimMetricTile(
                        context,
                        label: 'Aktif Alacak',
                        cents: summary.activeReceivableCents,
                        color: green,
                        onTap: () => showBalanceBreakdownDialog(
                          context,
                          overview: data,
                          kind: BalanceBreakdownKind.receivable,
                        ),
                      ),
                      evdeyimMetricTile(
                        context,
                        label: 'Aktif Verecek',
                        cents: summary.activePayableCents,
                        color: red,
                        onTap: () => showBalanceBreakdownDialog(
                          context,
                          overview: data,
                          kind: BalanceBreakdownKind.payable,
                        ),
                      ),
                      evdeyimMetricTile(
                        context,
                        label: 'Net Durum',
                        cents: summary.netActiveCents,
                        color: netColor,
                        signed: true,
                        onTap: () => showBalanceBreakdownDialog(
                          context,
                          overview: data,
                          kind: BalanceBreakdownKind.net,
                        ),
                      ),
                    ],
                  ),
                  if (pendingTotal > 0) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Onay bekleyen toplam: ${money(pendingTotal)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tone(context, amber),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (allEmpty) ...[
            const SizedBox(height: 24),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 32,
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 42,
                      color: tone(context, green),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Bekleyen işleminiz yok',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Yeni onay isteği, itiraz veya ödeme bildirimi geldiğinde burada listelenir.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            if (incomingApprovals.isNotEmpty) ...[
              buildSectionTitle(
                context,
                'Onayınızı bekleyen istekler',
                incomingApprovals.length,
              ),
              for (final obligation in incomingApprovals)
                buildObligationCard(context, data, obligation),
            ],
            if (incomingPayments.isNotEmpty) ...[
              buildSectionTitle(
                context,
                'Ödeme onayları',
                incomingPayments.length,
              ),
              for (final obligation in incomingPayments)
                buildObligationCard(
                  context,
                  data,
                  obligation,
                  highlightBanner: 'Borçlu ödediğini bildirdi.',
                ),
            ],
            if (disputed.isNotEmpty) ...[
              buildSectionTitle(
                context,
                'İtiraz edilen kayıtlar',
                disputed.length,
              ),
              for (final obligation in disputed)
                buildObligationCard(context, data, obligation),
            ],
            if (waitingCounterparty.isNotEmpty) ...[
              buildSectionTitle(
                context,
                'Karşı taraftan onay bekleyenler',
                waitingCounterparty.length,
              ),
              for (final obligation in waitingCounterparty)
                buildObligationCard(context, data, obligation),
            ],
          ],
        ],
      ),
    );
  }

  Widget buildGroupsTab(BuildContext context, EvdeyimOverview data) {
    final scheme = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth < 340 ||
                  MediaQuery.textScalerOf(context).scale(14) > 17;
              final createBtn = FilledButton.icon(
                onPressed: busy ? null : createGroup,
                icon: const Icon(Icons.group_add_outlined, size: 18),
                label: const Text('Grup oluştur'),
              );
              final joinBtn = OutlinedButton.icon(
                onPressed: busy ? null : joinGroup,
                icon: const Icon(Icons.vpn_key_outlined, size: 18),
                label: const Text('Kodla katıl'),
              );
              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [createBtn, const SizedBox(height: 8), joinBtn],
                );
              }
              return Row(
                children: [
                  Expanded(child: createBtn),
                  const SizedBox(width: 10),
                  Expanded(child: joinBtn),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          if (data.groups.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 32,
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.groups_outlined,
                      size: 44,
                      color: scheme.onSurface.withValues(alpha: 0.55),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Henüz bir grubunuz yok',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Ortak yemek, ev veya tatil harcamaları için yeni grup oluşturun ya da davet koduyla katılın.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurface.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final group in data.groups)
              Builder(
                builder: (context) {
                  final summary = data.balanceSummary(groupId: group.id);
                  final groupPending = data.groupActionRequiredCount(group.id);
                  final netColor = summary.netActiveCents > 0
                      ? tone(context, green)
                      : summary.netActiveCents < 0
                      ? tone(context, red)
                      : scheme.onSurface.withValues(alpha: 0.72);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => openGroup(group.id),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          group.name,
                                          style: const TextStyle(
                                            fontSize: 16.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        if (groupPending > 0)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: tone(
                                                context,
                                                amber,
                                              ).withValues(alpha: 0.16),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: tone(
                                                  context,
                                                  amber,
                                                ).withValues(alpha: 0.45),
                                              ),
                                            ),
                                            child: Text(
                                              '$groupPending bekleyen',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: tone(context, amber),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (group.description.trim().isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        group.description,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: scheme.onSurface.withValues(
                                            alpha: 0.68,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Text(
                                      '${group.members.length} üye · ${group.expenses.length} harcama',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: scheme.onSurface.withValues(
                                          alpha: 0.65,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Net: ${summary.netActiveCents > 0 ? '+' : ''}${money(summary.netActiveCents)}',
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        color: netColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }

  Widget buildMutualTab(BuildContext context, EvdeyimOverview data) {
    final me = data.profile.userId;
    final scheme = Theme.of(context).colorScheme;
    final filtered = data.mutualObligations.where((o) {
      return switch (mutualFilter) {
        1 => o.isCreditor(me),
        2 => o.isDebtor(me),
        3 => o.isOpen,
        4 => o.status == ObligationStatus.settled,
        _ => true,
      };
    }).toList(growable: false);

    const filterLabels = ['Tümü', 'Alacak', 'Borç', 'Aktif', 'Ödendi'];

    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          FilledButton.icon(
            onPressed: busy ? null : () => openMutualDialog(),
            icon: const Icon(Icons.add),
            label: const Text('Karşılıklı borç iste'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (var i = 0; i < filterLabels.length; i++)
                ChoiceChip(
                  label: Text(filterLabels[i]),
                  selected: mutualFilter == i,
                  onSelected: (_) => setState(() => mutualFilter = i),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 28,
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.swap_horiz_rounded,
                      size: 40,
                      color: scheme.onSurface.withValues(alpha: 0.55),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Bu filtrede karşılıklı borç yok',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Kullanıcı kodu veya e-posta ile yeni bir karşılıklı borç isteği gönderebilirsiniz.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final obligation in filtered)
              buildObligationCard(context, data, obligation),
          if (data.events.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                leading: const Icon(Icons.history_outlined),
                title: Text(
                  'Son ortak hareketler (${data.events.length})',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  for (final event in data.events.take(20))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.circle,
                            size: 8,
                            color: scheme.primary.withValues(alpha: 0.7),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${event.actorName} · ${sharedEventLabel(event)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                if (event.detail.trim().isNotEmpty)
                                  Text(
                                    event.detail,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurface.withValues(
                                        alpha: 0.72,
                                      ),
                                    ),
                                  ),
                                Text(
                                  displayDate(event.createdAt),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: scheme.onSurface.withValues(
                                      alpha: 0.55,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.repository.isSignedIn || authRequired) {
      return buildSignedOutView(context);
    }
    if (schemaNotDeployed) {
      return buildSchemaWarningView(context);
    }

    final data = overview;
    if (data == null && loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('EvdeyimSendeyim')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (data == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('EvdeyimSendeyim'),
          actions: [
            IconButton(
              tooltip: 'Yenile',
              onPressed: load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 38,
                          color: tone(context, red),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          errorMessage ?? 'Veriler yüklenemedi.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: load,
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Tekrar dene'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final pendingBadgeCount = data.actionRequiredCount;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('EvdeyimSendeyim'),
          actions: [
            IconButton(
              tooltip: 'Yenile',
              onPressed: (loading || busy) ? null : load,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Profil ve görünen ad',
              onPressed: busy ? null : editProfileName,
              icon: const Icon(Icons.badge_outlined),
            ),
          ],
          bottom: TabBar(
            labelPadding: const EdgeInsets.symmetric(horizontal: 6),
            tabs: [
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Flexible(
                      child: Text(
                        'Bekleyenler',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (pendingBadgeCount > 0) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: tone(context, amber).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: tone(context, amber).withValues(alpha: 0.55),
                          ),
                        ),
                        child: Text(
                          '$pendingBadgeCount',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: tone(context, amber),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Tab(
                child: Text(
                  'Gruplar',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Tab(
                child: Text(
                  'Bireysel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                children: [
                  SizedBox(
                    height: 2,
                    child: (loading || busy)
                        ? const LinearProgressIndicator()
                        : null,
                  ),
                  buildProfileStrip(context, data.profile),
                  if (errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                      child: evdeyimInfoBanner(
                        context,
                        errorMessage!,
                        icon: Icons.warning_amber_outlined,
                        accent: red,
                      ),
                    ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        buildPendingTab(context, data),
                        buildGroupsTab(context, data),
                        buildMutualTab(context, data),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
