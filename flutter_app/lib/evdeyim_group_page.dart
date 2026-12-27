import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'display_date.dart';
import 'evdeyim_dialogs.dart';
import 'evdeyim_qr.dart';
import 'ledger.dart';
import 'shared_models.dart';
import 'shared_repository.dart';

class EvdeyimGroupPage extends StatefulWidget {
  final SharedLedgerRepository repository;
  final String groupId;
  final EvdeyimOverview? initialOverview;

  const EvdeyimGroupPage({
    super.key,
    required this.repository,
    required this.groupId,
    this.initialOverview,
  });

  @override
  State<EvdeyimGroupPage> createState() => _EvdeyimGroupPageState();
}

class _EvdeyimGroupPageState extends State<EvdeyimGroupPage>
    with WidgetsBindingObserver {
  EvdeyimOverview? overview;
  bool loading = false;
  bool busy = false;
  String? error;

  StreamSubscription<void>? _changesSub;
  bool _silentRefreshing = false;
  bool _queuedSilentRefresh = false;
  Future<void>? _inFlightSilentRefresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribeChanges();
    overview = widget.initialOverview;
    if (overview == null) {
      refresh();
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
  void didUpdateWidget(EvdeyimGroupPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.groupId != widget.groupId) {
      _subscribeChanges();
      overview = widget.initialOverview;
      if (overview == null) {
        refresh();
      } else {
        unawaited(silentRefresh());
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

  SharedGroup? get currentGroup => overview?.groupById(widget.groupId);

  String get currentUserId =>
      overview?.profile.userId ?? widget.repository.currentUserId ?? '';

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
        error = null;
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

  Future<void> refresh() async {
    if (_changesSub == null && widget.repository.isSignedIn) {
      _subscribeChanges();
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final fetched = await widget.repository.fetchOverview();
      if (mounted) {
        setState(() {
          overview = fetched;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = sharedErrorText(e);
          loading = false;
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
          error = null;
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

  Future<int?> pickInviteTtlHours() => showDialog<int>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Davet kodu geçerlilik süresi'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in const [
              (24, '24 saat', 'Kısa süreli katılım için'),
              (72, '3 gün', 'Hafta sonu veya kısa planlar için'),
              (168, '7 gün', 'Varsayılan süre'),
            ])
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                leading: const Icon(Icons.schedule_outlined),
                title: Text(option.$2),
                subtitle: Text(option.$3),
                onTap: () => Navigator.pop(dialogContext, option.$1),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Vazgeç'),
        ),
      ],
    ),
  );

  Future<void> rotateInvite(SharedGroup group) async {
    final hours = await pickInviteTtlHours();
    if (hours == null || !mounted) return;
    await runAction(
      () => widget.repository.rotateGroupInvite(group.id, ttlHours: hours),
      successMessage: 'Yeni davet kodu oluşturuldu.',
    );
  }

  Future<void> revokeInvite(SharedGroup group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Davet kodu iptal edilsin mi?'),
        content: const SingleChildScrollView(
          child: Text(
            'Mevcut davet kodu hemen geçersiz olur. Mevcut grup üyeleri etkilenmez.',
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
      () => widget.repository.revokeGroupInvite(group.id),
      successMessage: 'Davet kodu iptal edildi.',
    );
  }

  Future<void> leaveGroup(SharedGroup group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Gruptan ayrıl'),
        content: SingleChildScrollView(
          child: Text(
            '"${group.name}" grubundan ayrılmak istiyor musunuz? Açık borçlarınız varsa sunucu ayrılmanıza izin vermeyebilir.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Ayrıl'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.repository.leaveGroup(group.id);
      if (mounted) {
        notice(context, 'Gruptan ayrıldınız.');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        notice(context, sharedErrorText(e));
        setState(() => busy = false);
      }
    }
  }

  Future<void> openExpenseEditor(
    SharedGroup group, {
    GroupExpense? editingExpense,
    List<SharedObligation> existingObligations = const [],
  }) async {
    final saved = await showGroupExpenseDialog(
      context,
      repo: widget.repository,
      group: group,
      editingExpense: editingExpense,
      existingObligations: existingObligations,
    );
    if (saved == true && mounted) {
      await silentRefresh();
    }
  }

  Future<void> approveObligation(SharedObligation obligation) => runAction(
    () => widget.repository.respondObligation(
      obligationId: obligation.id,
      approve: true,
    ),
    successMessage: 'Pay onaylandı.',
  );

  Future<void> disputeObligation(SharedObligation obligation) async {
    final reason = await showReasonDialog(
      context,
      title: 'Paya itiraz et',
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
          ? 'Ödeme onaylandı ve kapatıldı.'
          : 'Ödeme reddedildi; kayıt tekrar aktif oldu.',
    );
  }

  Future<void> cancelObligation(SharedObligation obligation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Pay isteği iptal edilsin mi?'),
        content: SingleChildScrollView(
          child: Text(
            '${obligation.debtorName} · ${money(obligation.cents)} tutarındaki onay isteği iptal edilecek.',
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

  Widget buildSummaryCard(
    BuildContext context,
    EvdeyimOverview data,
    SharedGroup group,
    SharedBalanceSummary summary,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final pendingTotal =
        summary.pendingApprovalReceivableCents +
        summary.pendingApprovalPayableCents;
    final netColor = summary.netActiveCents >= 0 ? green : red;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    group.name,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    group.myRole.label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            if (group.description.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                group.description,
                style: TextStyle(
                  color: scheme.onSurface.withValues(alpha: 0.72),
                ),
              ),
            ],
            const SizedBox(height: 12),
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
                    groupId: group.id,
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
                    groupId: group.id,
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
                    groupId: group.id,
                  ),
                ),
                evdeyimMetricTile(
                  context,
                  label: 'Onay Bekleyen',
                  cents: pendingTotal,
                  color: amber,
                ),
              ],
            ),
            const SizedBox(height: 14),
            evdeyimInfoBanner(
              context,
              'Kişisel defterinizdeki borçlar, IBAN\'lar ve fotoğraflar bu gruba paylaşılmaz.',
              icon: Icons.lock_outline,
            ),
          ],
        ),
      ),
    );
  }

  Widget buildInviteCard(BuildContext context, SharedGroup group) {
    final scheme = Theme.of(context).colorScheme;
    if (!group.isAdmin) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.groups_outlined, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${group.members.length} üye · Davet kodları yalnızca grup yöneticisi tarafından yönetilir.',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final invite = group.activeInvite;
    final hasValidInvite = invite != null && invite.isUsable;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'DAVET KODU',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(height: 10),
            if (hasValidInvite) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.8),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: SelectableText(
                          invite.code,
                          maxLines: 1,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Davet kodunu kopyala',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => copySharedText(
                        context,
                        invite.code,
                        'Davet kodu panoya kopyalandı.',
                      ),
                      icon: const Icon(Icons.copy_outlined),
                    ),
                    IconButton(
                      tooltip: 'Davet QR kodunu göster',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => showEvdeyimQrDialog(
                        context,
                        title: 'Grup davet QR kodu',
                        subtitle: group.name,
                        qrData: EvdeyimQrCodec.encodeGroupInvite(invite.code),
                        displayCode: invite.code,
                        extraCaption:
                            'Son geçerlilik: ${displayDate(invite.expiresAt.toIso8601String())}',
                      ),
                      icon: const Icon(Icons.qr_code_2),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  Text(
                    'Son geçerlilik: ${displayDate(invite.expiresAt)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurface.withValues(alpha: 0.72),
                    ),
                  ),
                  Text(
                    'Kullanım: ${invite.useCount}${invite.maxUses != null ? ' / ${invite.maxUses}' : ''}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurface.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => rotateInvite(group),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Kodu yenile'),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => revokeInvite(group),
                    style: subtleActionButtonStyle(context, red),
                    icon: const Icon(Icons.block_outlined, size: 18),
                    label: const Text('İptal et'),
                  ),
                ],
              ),
            ] else ...[
              Text(
                invite == null
                    ? 'Aktif davet kodu bulunmuyor.'
                    : invite.isExpired
                    ? 'Mevcut davet kodunun süresi dolmuş.'
                    : 'Mevcut davet kodunun kullanım limiti dolmuş.',
                style: TextStyle(
                  color: scheme.onSurface.withValues(alpha: 0.75),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: busy ? null : () => rotateInvite(group),
                icon: const Icon(Icons.vpn_key_outlined, size: 18),
                label: const Text('Yeni davet kodu oluştur'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget buildMembersCard(BuildContext context, SharedGroup group) {
    final scheme = Theme.of(context).colorScheme;
    final me = currentUserId;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.people_outline),
        title: Text(
          'Üyeler (${group.members.length})',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          for (final member in group.members)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  evdeyimInitialAvatar(context, member.displayName, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${member.displayName}${member.userId == me ? ' (Ben)' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          member.userCode,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: scheme.onSurface.withValues(alpha: 0.62),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color:
                          (member.role == GroupRole.admin
                                  ? scheme.primary
                                  : scheme.onSurface)
                              .withValues(alpha: 0.11),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      member.role.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: member.role == GroupRole.admin
                            ? scheme.primary
                            : scheme.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const Divider(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => leaveGroup(group),
              style: subtleActionButtonStyle(context, red),
              icon: const Icon(Icons.logout_outlined, size: 18),
              label: const Text('Gruptan ayrıl'),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildObligationRow(
    BuildContext context,
    SharedObligation obligation,
  ) {
    final me = currentUserId;
    final scheme = Theme.of(context).colorScheme;
    final amountColor = obligation.isCreditor(me)
        ? tone(context, green)
        : obligation.isDebtor(me)
        ? tone(context, red)
        : scheme.onSurface;

    final hasActions =
        obligation.needsMyApproval(me) ||
        obligation.canMarkPaid(me) ||
        obligation.needsMyPaymentConfirmation(me) ||
        obligation.canCancel(me);

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${obligation.debtorName}${obligation.debtorId == me ? ' (Ben)' : ''}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                money(obligation.cents),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: amountColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              statusBadge(context, obligation.status),
              if (obligation.previousCents != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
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
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: tone(context, amber),
                    ),
                  ),
                ),
            ],
          ),
          if (obligation.disputeReason != null &&
              obligation.disputeReason!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Gerekçe: ${obligation.disputeReason}',
              style: TextStyle(
                fontSize: 12.5,
                color: tone(context, red),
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
            const SizedBox(height: 10),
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
    );
  }

  Widget buildExpenseCard(
    BuildContext context,
    SharedGroup group,
    GroupExpense expense,
    List<SharedObligation> obligations,
  ) {
    final me = currentUserId;
    final scheme = Theme.of(context).colorScheme;
    final canEdit = expense.canEdit(me, isGroupAdmin: group.isAdmin);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            expense.title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16.5,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              expense.splitMode == SplitMode.equal
                                  ? 'Eşit'
                                  : 'Özel',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (expense.version > 1)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tone(
                                  context,
                                  amber,
                                ).withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'v${expense.version}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: tone(context, amber),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Ödeyen: ${expense.payerName} · ${expense.expenseDate}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurface.withValues(alpha: 0.68),
                        ),
                      ),
                    ],
                  ),
                ),
                if (canEdit) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => openExpenseEditor(
                            group,
                            editingExpense: expense,
                            existingObligations: obligations,
                          ),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Düzenle'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              money(expense.totalCents),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const Divider(height: 20),
            if (expense.payerShareCents > 0)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Text(
                  'Ödeyenin kendi payı (${expense.payerName}): ${money(expense.payerShareCents)} (borç oluşturmaz)',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface.withValues(alpha: 0.85),
                  ),
                ),
              ),
            for (final obligation in obligations)
              buildObligationRow(context, obligation),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final group = currentGroup;
    final data = overview;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          group?.name ?? 'Grup detayı',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            onPressed: (loading || busy) ? null : refresh,
            icon: const Icon(Icons.refresh),
          ),
          if (group != null)
            PopupMenuButton<String>(
              enabled: !busy,
              onSelected: (value) {
                if (value == 'leave') leaveGroup(group);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'leave',
                  child: Text('Gruptan ayrıl'),
                ),
              ],
            ),
        ],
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
                Expanded(
                  child: data == null && loading
                      ? const Center(child: CircularProgressIndicator())
                      : data == null && error != null
                      ? Center(
                          child: SingleChildScrollView(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.error_outline,
                                        size: 36,
                                        color: tone(context, red),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(error!, textAlign: TextAlign.center),
                                      const SizedBox(height: 14),
                                      FilledButton(
                                        onPressed: refresh,
                                        child: const Text('Tekrar dene'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        )
                      : group == null
                      ? Center(
                          child: SingleChildScrollView(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.group_off_outlined, size: 42),
                                  const SizedBox(height: 12),
                                  const Text('Bu gruba artık erişiminiz yok.'),
                                  const SizedBox(height: 12),
                                  OutlinedButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: const Text('Geri dön'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: refresh,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
                            children: [
                              if (error != null) ...[
                                evdeyimInfoBanner(
                                  context,
                                  error!,
                                  icon: Icons.warning_amber_outlined,
                                  accent: red,
                                ),
                                const SizedBox(height: 12),
                              ],
                              buildSummaryCard(
                                context,
                                data!,
                                group,
                                data.balanceSummary(groupId: group.id),
                              ),
                              const SizedBox(height: 12),
                              buildInviteCard(context, group),
                              const SizedBox(height: 12),
                              buildMembersCard(context, group),
                              const SizedBox(height: 18),
                              Text(
                                'Grup harcamaları (${group.expenses.length})',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (group.expenses.isEmpty)
                                Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      children: [
                                        Icon(
                                          Icons.receipt_long_outlined,
                                          size: 40,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: 0.55),
                                        ),
                                        const SizedBox(height: 10),
                                        const Text(
                                          'Henüz grup harcaması yok.',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Aşağıdaki "+ Harcama ekle" butonuyla ortak bir harcama ekleyebilirsiniz.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                                .withValues(alpha: 0.65),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              else
                                for (final expense in group.expenses)
                                  buildExpenseCard(
                                    context,
                                    group,
                                    expense,
                                    data.expenseObligations(expense.id),
                                  ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: group == null
          ? null
          : FloatingActionButton.extended(
              onPressed: busy ? null : () => openExpenseEditor(group),
              icon: const Icon(Icons.add),
              label: const Text('Harcama ekle'),
            ),
    );
  }
}
