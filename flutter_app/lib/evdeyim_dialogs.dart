import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'evdeyim_qr.dart';
import 'ledger.dart';
import 'shared_models.dart';
import 'shared_repository.dart';

String sharedErrorText(Object error) => error is SharedLedgerException
    ? error.message
    : error is FormatException
    ? error.message
    : error is StateError
    ? error.message
    : errorText(error);

String formatCentsForInput(int cents) =>
    (cents / 100).toStringAsFixed(2).replaceAll('.', ',');

int? tryParseCents(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  try {
    return parseCents(trimmed);
  } catch (_) {
    return null;
  }
}

DateTime safeParseSharedDate(String raw) {
  try {
    return parseDate(raw);
  } catch (_) {
    return DateTime.tryParse(raw)?.toLocal() ?? DateTime.now();
  }
}

Future<void> copySharedText(
  BuildContext context,
  String value,
  String feedback,
) async {
  try {
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) notice(context, feedback);
  } catch (_) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Kopyalama başarısız'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Aşağıdaki metni basılı tutarak kopyalayabilirsiniz.'),
              const SizedBox(height: 10),
              SelectableText(
                value,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }
}

/// OutlinedButton accent helper that preserves the dark theme's `#202c38`
/// button surface without applying a colored background fill.
ButtonStyle subtleActionButtonStyle(BuildContext context, Color accent) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final resolved = tone(context, accent);
  if (isDark) {
    return OutlinedButton.styleFrom(
      foregroundColor: resolved,
      side: BorderSide(color: resolved.withValues(alpha: 0.55)),
    );
  }
  return OutlinedButton.styleFrom(
    foregroundColor: resolved,
    backgroundColor: resolved.withValues(alpha: 0.08),
    side: BorderSide(color: resolved.withValues(alpha: 0.45)),
  );
}

Color obligationStatusColor(BuildContext context, ObligationStatus status) {
  final scheme = Theme.of(context).colorScheme;
  return switch (status) {
    ObligationStatus.pendingApproval => tone(context, amber),
    ObligationStatus.active => scheme.primary,
    ObligationStatus.disputed => tone(context, red),
    ObligationStatus.paymentPending => tone(context, amber),
    ObligationStatus.settled => tone(context, green),
    ObligationStatus.cancelled => scheme.onSurface.withValues(alpha: 0.55),
  };
}

IconData obligationStatusIcon(ObligationStatus status) => switch (status) {
  ObligationStatus.pendingApproval => Icons.hourglass_top_rounded,
  ObligationStatus.active => Icons.verified_outlined,
  ObligationStatus.disputed => Icons.report_problem_outlined,
  ObligationStatus.paymentPending => Icons.payments_outlined,
  ObligationStatus.settled => Icons.check_circle_outline,
  ObligationStatus.cancelled => Icons.cancel_outlined,
};

Widget statusBadge(BuildContext context, ObligationStatus status) {
  final color = obligationStatusColor(context, status);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: 0.42), width: 0.9),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(obligationStatusIcon(status), size: 14, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            status.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );
}

Widget evdeyimInfoBanner(
  BuildContext context,
  String text, {
  IconData icon = Icons.info_outline,
  Color? accent,
}) {
  final scheme = Theme.of(context).colorScheme;
  final resolved = accent == null ? scheme.primary : tone(context, accent);
  return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: resolved.withValues(alpha: 0.09),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: resolved.withValues(alpha: 0.35)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: resolved),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              color: scheme.onSurface.withValues(alpha: 0.88),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget evdeyimInitialAvatar(
  BuildContext context,
  String name, {
  double size = 38,
}) {
  final trimmed = name.trim();
  final initial = trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase();
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: isDark ? const Color(0xff253342) : const Color(0xffe6f4f1),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: isDark ? const Color(0xff425466) : const Color(0xff99d5cc),
      ),
    ),
    child: Center(
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
          color: isDark ? const Color(0xffd7e5f2) : const Color(0xff0f766e),
        ),
      ),
    ),
  );
}

enum BalanceBreakdownKind { receivable, payable, net }

Widget evdeyimMetricTile(
  BuildContext context, {
  required String label,
  required int cents,
  required Color color,
  bool signed = false,
  VoidCallback? onTap,
}) {
  final resolved = tone(context, color);
  final valueText = signed && cents > 0 ? '+${money(cents)}' : money(cents);
  final content = Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: resolved,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(
              Icons.info_outline,
              size: 13,
              color: resolved.withValues(alpha: 0.65),
            ),
          ],
        ],
      ),
      const SizedBox(height: 2),
      Text(
        valueText,
        style: TextStyle(
          color: resolved,
          fontWeight: FontWeight.w800,
          fontSize: 18,
        ),
      ),
    ],
  );
  if (onTap == null) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      child: content,
    );
  }
  return Material(
    type: MaterialType.transparency,
    borderRadius: BorderRadius.circular(10),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: content,
      ),
    ),
  );
}

class _CounterpartyNetEntry {
  final String userId;
  final String name;
  int receivableCents = 0;
  int payableCents = 0;
  int count = 0;

  _CounterpartyNetEntry({required this.userId, required this.name});

  int get netCents => receivableCents - payableCents;
}

String _obligationSourceLabel(
  EvdeyimOverview overview,
  SharedObligation obligation,
) {
  final desc = obligation.description.trim();
  if (obligation.isGroup) {
    final rawGroupName = obligation.groupName?.trim();
    final groupName = (rawGroupName != null && rawGroupName.isNotEmpty)
        ? rawGroupName
        : (obligation.groupId != null
              ? overview.groupById(obligation.groupId!)?.name
              : null) ??
          'Grup';
    return desc.isNotEmpty ? '$groupName · $desc' : groupName;
  }
  return desc.isNotEmpty ? 'Bireysel · $desc' : 'Bireysel';
}

String _formatSignedBalance(int cents) {
  if (cents > 0) return '+${money(cents)}';
  if (cents < 0) return '−${money(cents.abs())}';
  return money(0);
}

Future<void> showBalanceBreakdownDialog(
  BuildContext context, {
  required EvdeyimOverview overview,
  required BalanceBreakdownKind kind,
  String? groupId,
}) {
  final me = overview.profile.userId;
  final relevant = overview.obligations
      .where(
        (o) =>
            o.isOpen &&
            (groupId == null || o.groupId == groupId) &&
            o.isParticipant(me),
      )
      .toList(growable: false);

  final receivables = relevant.where((o) => o.isCreditor(me)).toList()
    ..sort((a, b) {
      final cmp = b.cents.compareTo(a.cents);
      return cmp != 0 ? cmp : b.updatedAt.compareTo(a.updatedAt);
    });
  final payables =
      relevant.where((o) => o.isDebtor(me) && !o.isCreditor(me)).toList()
        ..sort((a, b) {
          final cmp = b.cents.compareTo(a.cents);
          return cmp != 0 ? cmp : b.updatedAt.compareTo(a.updatedAt);
        });

  final receivableTotal = receivables.fold<int>(0, (sum, o) => sum + o.cents);
  final payableTotal = payables.fold<int>(0, (sum, o) => sum + o.cents);
  final netTotal = receivableTotal - payableTotal;

  final byCounterparty = <String, _CounterpartyNetEntry>{};
  for (final o in relevant) {
    final otherId = o.counterpartyId(me);
    final entry = byCounterparty.putIfAbsent(
      otherId,
      () => _CounterpartyNetEntry(
        userId: otherId,
        name: o.counterpartyName(me),
      ),
    );
    entry.count++;
    if (o.isCreditor(me)) {
      entry.receivableCents += o.cents;
    } else {
      entry.payableCents += o.cents;
    }
  }
  final netEntries = byCounterparty.values.toList()
    ..sort((a, b) {
      final cmp = b.netCents.abs().compareTo(a.netCents.abs());
      return cmp != 0 ? cmp : a.name.compareTo(b.name);
    });

  final scopeGroupName = groupId == null
      ? null
      : overview.groupById(groupId)?.name;

  final title = switch (kind) {
    BalanceBreakdownKind.receivable => 'Aktif Alacak Özeti',
    BalanceBreakdownKind.payable => 'Aktif Verecek Özeti',
    BalanceBreakdownKind.net => 'Net Durum Özeti',
  };
  final subtitle = switch (kind) {
    BalanceBreakdownKind.receivable => 'Bu para kimden, nasıl gelecek?',
    BalanceBreakdownKind.payable => 'Bu para kime, ne için gidecek?',
    BalanceBreakdownKind.net => 'Kişi bazlı aktif alacak ve verecek dengesi',
  };

  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final scheme = Theme.of(dialogContext).colorScheme;
      final maxHeight = (MediaQuery.sizeOf(dialogContext).height * 0.62).clamp(
        240.0,
        520.0,
      );

      Widget buildObligationBreakdownItem(
        SharedObligation obligation, {
        required bool isReceivable,
      }) {
        final personName = isReceivable
            ? obligation.debtorName
            : obligation.creditorName;
        final amountColor = tone(dialogContext, isReceivable ? green : red);
        final prefix = isReceivable ? '+' : '−';
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.38),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.65),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  evdeyimInitialAvatar(dialogContext, personName, size: 30),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      personName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '$prefix${money(obligation.cents)}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: amountColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _obligationSourceLabel(overview, obligation),
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurface.withValues(alpha: 0.74),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Tarih: ${obligation.dueDate}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onSurface.withValues(alpha: 0.64),
                    ),
                  ),
                  statusBadge(dialogContext, obligation.status),
                ],
              ),
            ],
          ),
        );
      }

      Widget buildSummaryPill({
        required String label,
        required String amountText,
        required Color color,
        required int count,
      }) {
        final resolved = tone(dialogContext, color);
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: resolved.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: resolved.withValues(alpha: 0.35)),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: resolved,
                    ),
                  ),
                  Text(
                    amountText,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: resolved,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: resolved.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$count kalem',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: resolved,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      return AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 460,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    scopeGroupName == null
                        ? subtitle
                        : '$scopeGroupName · $subtitle',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurface.withValues(alpha: 0.72),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (kind == BalanceBreakdownKind.receivable) ...[
                    buildSummaryPill(
                      label: 'Toplam aktif alacak',
                      amountText: receivableTotal > 0
                          ? '+${money(receivableTotal)}'
                          : money(0),
                      color: green,
                      count: receivables.length,
                    ),
                    const SizedBox(height: 12),
                    if (receivables.isEmpty)
                      evdeyimInfoBanner(
                        dialogContext,
                        'Şu an onaylı aktif alacağınız bulunmuyor. Onay bekleyen kayıtlar karşı taraf onayladığında burada görünür.',
                      )
                    else
                      for (final o in receivables)
                        buildObligationBreakdownItem(o, isReceivable: true),
                  ] else if (kind == BalanceBreakdownKind.payable) ...[
                    buildSummaryPill(
                      label: 'Toplam aktif verecek',
                      amountText: payableTotal > 0
                          ? '−${money(payableTotal)}'
                          : money(0),
                      color: red,
                      count: payables.length,
                    ),
                    const SizedBox(height: 12),
                    if (payables.isEmpty)
                      evdeyimInfoBanner(
                        dialogContext,
                        'Şu an onaylı aktif vereceğiniz bulunmuyor.',
                      )
                    else
                      for (final o in payables)
                        buildObligationBreakdownItem(o, isReceivable: false),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: 0.45,
                        ),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Wrap(
                        spacing: 18,
                        runSpacing: 10,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Aktif Alacak',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: tone(dialogContext, green),
                                ),
                              ),
                              Text(
                                '+${money(receivableTotal)}',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: tone(dialogContext, green),
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Aktif Verecek',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: tone(dialogContext, red),
                                ),
                              ),
                              Text(
                                '−${money(payableTotal)}',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: tone(dialogContext, red),
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Net Fark',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: tone(
                                    dialogContext,
                                    netTotal >= 0 ? green : red,
                                  ),
                                ),
                              ),
                              Text(
                                _formatSignedBalance(netTotal),
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: tone(
                                    dialogContext,
                                    netTotal >= 0 ? green : red,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (netEntries.isEmpty)
                      evdeyimInfoBanner(
                        dialogContext,
                        'Şu an onaylı aktif alacak veya verecek kaydınız bulunmuyor.',
                      )
                    else
                      for (final entry in netEntries)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest.withValues(
                              alpha: 0.38,
                            ),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.65,
                              ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  evdeyimInitialAvatar(
                                    dialogContext,
                                    entry.name,
                                    size: 32,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          entry.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                          ),
                                        ),
                                        Text(
                                          '${entry.count} kalem',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: scheme.onSurface.withValues(
                                              alpha: 0.62,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                entry.netCents > 0
                                    ? '+${money(entry.netCents)} net alacak'
                                    : entry.netCents < 0
                                    ? '−${money(entry.netCents.abs())} net verecek'
                                    : '0,00 ₺ dengede',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                  color: entry.netCents > 0
                                      ? tone(dialogContext, green)
                                      : entry.netCents < 0
                                      ? tone(dialogContext, red)
                                      : scheme.onSurface.withValues(
                                          alpha: 0.72,
                                        ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 12,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    'Alacak: +${money(entry.receivableCents)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: tone(dialogContext, green),
                                    ),
                                  ),
                                  Text(
                                    'Verecek: −${money(entry.payableCents)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: tone(dialogContext, red),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Kapat'),
          ),
        ],
      );
    },
  );
}

String sharedEventLabel(SharedEvent event) => switch (event.eventType) {
  'profile_updated' => 'Profil adı güncellendi',
  'group_created' => 'Grup oluşturuldu',
  'invite_created' || 'invite_rotated' => 'Davet kodu yenilendi',
  'invite_revoked' => 'Davet kodu iptal edildi',
  'member_joined' => 'Gruba yeni üye katıldı',
  'member_left' => 'Bir üye gruptan ayrıldı',
  'expense_created' => 'Yeni grup harcaması eklendi',
  'expense_updated' => 'Grup harcaması güncellendi',
  'mutual_debt_created' ||
  'mutual_created' => 'Karşılıklı borç isteği oluşturuldu',
  'mutual_debt_updated' || 'mutual_updated' => 'Karşılıklı borç güncellendi',
  'obligation_created' => 'Borç isteği oluşturuldu',
  'obligation_approved' => 'Borç onaylandı',
  'obligation_disputed' => 'Borca itiraz edildi',
  'payment_marked' => 'Ödeme bildirildi',
  'payment_confirmed' => 'Ödeme teslim alındı',
  'payment_rejected' ||
  'payment_unconfirmed' => 'Ödeme alınmadı olarak işaretlendi',
  'obligation_cancelled' => 'Borç isteği iptal edildi',
  _ => event.eventType,
};

Future<SharedGroup?> showCreateGroupDialog(
  BuildContext context,
  SharedLedgerRepository repo,
) => showDialog<SharedGroup>(
  context: context,
  builder: (_) => _CreateGroupDialog(repo: repo),
);

class _CreateGroupDialog extends StatefulWidget {
  final SharedLedgerRepository repo;
  const _CreateGroupDialog({required this.repo});

  @override
  State<_CreateGroupDialog> createState() => _CreateGroupDialogState();
}

class _CreateGroupDialogState extends State<_CreateGroupDialog> {
  final formKey = GlobalKey<FormState>();
  final nameController = TextEditingController();
  final descriptionController = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    nameController.dispose();
    descriptionController.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate() || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final group = await widget.repo.createGroup(
        name: nameController.text.trim(),
        description: descriptionController.text.trim(),
      );
      if (mounted) Navigator.pop(context, group);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = sharedErrorText(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Yeni grup oluştur'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: nameController,
                  enabled: !busy,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Grup adı',
                    hintText: 'Örn. Ev arkadaşları',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Grup adı zorunlu.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descriptionController,
                  enabled: !busy,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Kısa açıklama (isteğe bağlı)',
                    hintText: 'Örn. Ortak mutfak ve fatura harcamaları',
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error!,
                    style: TextStyle(color: tone(context, red), fontSize: 13),
                  ),
                ],
                if (busy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? 'Oluşturuluyor…' : 'Oluştur'),
        ),
      ],
    ),
  );
}

Future<({String groupId, String groupName, bool alreadyMember})?>
showJoinGroupDialog(
  BuildContext context,
  SharedLedgerRepository repo, {
  Future<String?> Function()? scanQr,
}) => showDialog<({String groupId, String groupName, bool alreadyMember})>(
  context: context,
  builder: (_) => _JoinGroupDialog(repo: repo, scanQr: scanQr),
);

class _JoinGroupDialog extends StatefulWidget {
  final SharedLedgerRepository repo;
  final Future<String?> Function()? scanQr;
  const _JoinGroupDialog({required this.repo, this.scanQr});

  @override
  State<_JoinGroupDialog> createState() => _JoinGroupDialogState();
}

class _JoinGroupDialogState extends State<_JoinGroupDialog> {
  final formKey = GlobalKey<FormState>();
  final codeController = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    codeController.dispose();
    super.dispose();
  }

  Future<void> pasteCode() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = data?.text?.trim();
      if (raw != null && raw.isNotEmpty && mounted) {
        final formatted =
            EvdeyimQrCodec.parseGroupInvite(raw) ??
            const InviteCodeInputFormatter()
                .formatEditUpdate(
                  TextEditingValue.empty,
                  TextEditingValue(
                    text: raw,
                    selection: TextSelection.collapsed(offset: raw.length),
                  ),
                )
                .text;
        codeController.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
        if (error != null) setState(() => error = null);
      }
    } catch (_) {}
  }

  Future<void> scanCode() async {
    if (busy) return;
    final scanned = await (widget.scanQr ??
        () => scanEvdeyimQrCode(
          context,
          title: 'Grup QR kodu tara',
          hint: 'Grup yöneticisinin paylaştığı davet QR kodunu okutun.',
          parse: EvdeyimQrCodec.parseGroupInvite,
        ))();
    if (scanned != null && mounted) {
      final normalized = EvdeyimQrCodec.parseGroupInvite(scanned) ?? scanned;
      codeController.value = TextEditingValue(
        text: normalized,
        selection: TextSelection.collapsed(offset: normalized.length),
      );
      setState(() => error = null);
      if (EvdeyimQrCodec.parseGroupInvite(normalized) != null) {
        await submit();
      }
    }
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate() || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.repo.joinGroupByCode(
        codeController.text.trim().toUpperCase(),
      );
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = sharedErrorText(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Davet koduyla katıl'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: codeController,
                  enabled: !busy,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: const [InviteCodeInputFormatter()],
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    letterSpacing: 1.4,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Davet kodu',
                    hintText: 'Örn. ABCD-2345',
                    suffixIcon: IconButton(
                      tooltip: 'Panodan yapıştır',
                      onPressed: busy ? null : pasteCode,
                      icon: const Icon(Icons.content_paste_outlined),
                    ),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Davet kodu girin.'
                      : null,
                  onFieldSubmitted: (_) => submit(),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: busy ? null : scanCode,
                  icon: const Icon(Icons.qr_code_scanner, size: 18),
                  label: const Text('QR ile tara'),
                ),
                const SizedBox(height: 12),
                evdeyimInfoBanner(
                  context,
                  'Davet kodu yalnızca gruba katılım içindir; hesap girişinin yerine geçmez.',
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error!,
                    style: TextStyle(color: tone(context, red), fontSize: 13),
                  ),
                ],
                if (busy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? 'Katılınıyor…' : 'Gruba katıl'),
        ),
      ],
    ),
  );
}

Future<SharedProfile?> showEditProfileNameDialog(
  BuildContext context,
  SharedLedgerRepository repo,
  String currentName,
) => showDialog<SharedProfile>(
  context: context,
  builder: (_) => _EditProfileNameDialog(repo: repo, currentName: currentName),
);

class _EditProfileNameDialog extends StatefulWidget {
  final SharedLedgerRepository repo;
  final String currentName;
  const _EditProfileNameDialog({required this.repo, required this.currentName});

  @override
  State<_EditProfileNameDialog> createState() => _EditProfileNameDialogState();
}

class _EditProfileNameDialogState extends State<_EditProfileNameDialog> {
  final formKey = GlobalKey<FormState>();
  late final nameController = TextEditingController(text: widget.currentName);
  bool busy = false;
  String? error;

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate() || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final profile = await widget.repo.updateDisplayName(
        nameController.text.trim(),
      );
      if (mounted) Navigator.pop(context, profile);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = sharedErrorText(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Görünen adı düzenle'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: nameController,
                  enabled: !busy,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Görünen ad',
                    helperText: 'Grup üyeleri ve karşılıklı borçlarda görünür.',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Görünen ad boş olamaz.'
                      : null,
                  onFieldSubmitted: (_) => submit(),
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error!,
                    style: TextStyle(color: tone(context, red), fontSize: 13),
                  ),
                ],
                if (busy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? 'Kaydediliyor…' : 'Kaydet'),
        ),
      ],
    ),
  );
}

Future<bool?> showGroupExpenseDialog(
  BuildContext context, {
  required SharedLedgerRepository repo,
  required SharedGroup group,
  GroupExpense? editingExpense,
  List<SharedObligation> existingObligations = const [],
}) => showDialog<bool>(
  context: context,
  builder: (_) => _GroupExpenseDialog(
    repo: repo,
    group: group,
    editingExpense: editingExpense,
    existingObligations: existingObligations,
  ),
);

class _GroupExpenseDialog extends StatefulWidget {
  final SharedLedgerRepository repo;
  final SharedGroup group;
  final GroupExpense? editingExpense;
  final List<SharedObligation> existingObligations;

  const _GroupExpenseDialog({
    required this.repo,
    required this.group,
    this.editingExpense,
    this.existingObligations = const [],
  });

  @override
  State<_GroupExpenseDialog> createState() => _GroupExpenseDialogState();
}

class _GroupExpenseDialogState extends State<_GroupExpenseDialog> {
  final formKey = GlobalKey<FormState>();
  late final TextEditingController titleController;
  late final TextEditingController totalController;
  late DateTime expenseDate;
  late String payerId;
  late SplitMode splitMode;
  late final Set<String> selectedIds;
  late final Map<String, TextEditingController> customControllers;
  late final Map<String, SharedObligation> settledByDebtor;
  bool busy = false;
  String? error;

  bool get isEditing => widget.editingExpense != null;
  bool get hasSettled => settledByDebtor.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final editing = widget.editingExpense;
    final memberIds = widget.group.members.map((m) => m.userId).toSet();

    titleController = TextEditingController(text: editing?.title ?? '');
    totalController = TextEditingController(
      text: editing == null ? '' : formatCentsForInput(editing.totalCents),
    );
    expenseDate = editing == null
        ? DateTime.now()
        : safeParseSharedDate(editing.expenseDate);

    final defaultPayer = editing?.payerId ?? widget.repo.currentUserId;
    if (defaultPayer != null && memberIds.contains(defaultPayer)) {
      payerId = defaultPayer;
    } else if (widget.group.members.isNotEmpty) {
      payerId = widget.group.members.first.userId;
    } else {
      payerId = '';
    }

    splitMode = editing?.splitMode ?? SplitMode.equal;

    settledByDebtor = {
      for (final obligation in widget.existingObligations)
        if (obligation.status == ObligationStatus.settled)
          obligation.debtorId: obligation,
    };

    if (editing == null) {
      selectedIds = Set<String>.from(memberIds);
    } else {
      final activeParticipants = <String>{
        for (final obligation in widget.existingObligations)
          if (obligation.status != ObligationStatus.cancelled &&
              memberIds.contains(obligation.debtorId))
            obligation.debtorId,
        if (editing.payerShareCents > 0 && memberIds.contains(editing.payerId))
          editing.payerId,
      };
      selectedIds = activeParticipants.isEmpty
          ? Set<String>.from(memberIds)
          : activeParticipants;
    }

    final existingShares = <String, int>{
      if (editing != null && editing.payerShareCents > 0)
        editing.payerId: editing.payerShareCents,
      for (final obligation in widget.existingObligations)
        if (obligation.status != ObligationStatus.cancelled)
          obligation.debtorId: obligation.cents,
    };

    customControllers = {
      for (final member in widget.group.members)
        member.userId: TextEditingController(
          text: existingShares.containsKey(member.userId)
              ? formatCentsForInput(existingShares[member.userId]!)
              : '',
        ),
    };
  }

  @override
  void dispose() {
    titleController.dispose();
    totalController.dispose();
    for (final controller in customControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  List<GroupMember> get orderedSelectedMembers => widget.group.members
      .where((member) => selectedIds.contains(member.userId))
      .toList(growable: false);

  void prefillCustomFromEqualIfBlank() {
    final total = tryParseCents(totalController.text);
    final selected = orderedSelectedMembers;
    if (total == null || selected.isEmpty) return;
    final allBlank = selected.every(
      (member) =>
          (customControllers[member.userId]?.text.trim().isEmpty ?? true),
    );
    if (!allBlank) return;
    try {
      final equalMap = SplitCalculator.equalSplit(
        totalCents: total,
        participantIds: selected.map((m) => m.userId).toList(growable: false),
        payerId: selectedIds.contains(payerId) ? payerId : null,
      );
      for (final entry in equalMap.entries) {
        if (!settledByDebtor.containsKey(entry.key)) {
          customControllers[entry.key]?.text = formatCentsForInput(entry.value);
        }
      }
    } catch (_) {}
  }

  ({bool allValid, int sumCents, int? remainingCents}) evaluateCustomShares(
    int? totalCents,
  ) {
    final selected = orderedSelectedMembers;
    if (selected.isEmpty) {
      return (allValid: false, sumCents: 0, remainingCents: totalCents);
    }
    var sum = 0;
    var allValid = true;
    for (final member in selected) {
      final locked = settledByDebtor[member.userId];
      final cents = locked != null
          ? locked.cents
          : tryParseCents(customControllers[member.userId]?.text ?? '');
      if (cents == null || cents <= 0) {
        allValid = false;
      } else {
        sum += cents;
      }
    }
    return (
      allValid: allValid,
      sumCents: sum,
      remainingCents: totalCents == null ? null : totalCents - sum,
    );
  }

  Future<void> pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: expenseDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (picked != null && mounted) {
      setState(() => expenseDate = picked);
    }
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate() || busy) return;
    final selected = orderedSelectedMembers;
    if (selected.isEmpty) {
      setState(() => error = 'En az bir katılımcı seçin.');
      return;
    }
    if (payerId.isEmpty) {
      setState(() => error = 'Ödeyen kişi seçilmedi.');
      return;
    }

    setState(() {
      busy = true;
      error = null;
    });

    try {
      final totalCents = parseCents(totalController.text);
      final List<ExpenseShareInput> shares;

      if (splitMode == SplitMode.equal) {
        final equalMap = SplitCalculator.equalSplit(
          totalCents: totalCents,
          participantIds: selected.map((m) => m.userId).toList(growable: false),
          payerId: selectedIds.contains(payerId) ? payerId : null,
        );
        shares = [
          for (final member in selected)
            ExpenseShareInput(
              userId: member.userId,
              cents: equalMap[member.userId]!,
            ),
        ];
      } else {
        shares = [
          for (final member in selected)
            ExpenseShareInput(
              userId: member.userId,
              cents: settledByDebtor[member.userId] != null
                  ? settledByDebtor[member.userId]!.cents
                  : parseCents(customControllers[member.userId]?.text ?? ''),
            ),
        ];
        SplitCalculator.validateCustomShares(
          totalCents: totalCents,
          shares: shares,
        );
      }

      if (isEditing) {
        final result = await widget.repo.updateGroupExpense(
          expenseId: widget.editingExpense!.id,
          title: titleController.text.trim(),
          totalCents: totalCents,
          expenseDate: dateText(expenseDate),
          payerId: payerId,
          splitMode: splitMode,
          shares: shares,
        );
        if (mounted) {
          notice(
            context,
            result.reapprovalCount > 0
                ? 'Harcama güncellendi; ${result.reapprovalCount} kişiden yeniden onay istendi.'
                : 'Harcama güncellendi.',
          );
          Navigator.pop(context, true);
        }
      } else {
        final result = await widget.repo.createGroupExpense(
          groupId: widget.group.id,
          title: titleController.text.trim(),
          totalCents: totalCents,
          expenseDate: dateText(expenseDate),
          payerId: payerId,
          splitMode: splitMode,
          shares: shares,
        );
        if (mounted) {
          notice(
            context,
            result.createdObligations > 0
                ? 'Harcama eklendi; ${result.createdObligations} onay isteği gönderildi.'
                : 'Harcama eklendi.',
          );
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = sharedErrorText(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalCents = tryParseCents(totalController.text);
    final selected = orderedSelectedMembers;
    final customEval = evaluateCustomShares(totalCents);
    final canSave =
        !busy &&
        selected.isNotEmpty &&
        payerId.isNotEmpty &&
        (splitMode == SplitMode.equal ||
            (totalCents != null &&
                customEval.allValid &&
                customEval.remainingCents == 0));

    Map<String, int>? equalPreview;
    if (splitMode == SplitMode.equal &&
        totalCents != null &&
        selected.isNotEmpty) {
      try {
        equalPreview = SplitCalculator.equalSplit(
          totalCents: totalCents,
          participantIds: selected.map((m) => m.userId).toList(growable: false),
          payerId: selectedIds.contains(payerId) ? payerId : null,
        );
      } catch (_) {
        equalPreview = null;
      }
    }

    final scheme = Theme.of(context).colorScheme;
    final me = widget.repo.currentUserId;

    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(isEditing ? 'Harcamayı düzenle' : 'Yeni grup harcaması'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isEditing) ...[
                    evdeyimInfoBanner(
                      context,
                      'Tutar veya paylaşım değişirse yalnızca etkilenen üyelerden yeniden onay istenir; ödenmiş paylar değiştirilemez.',
                      accent: amber,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: titleController,
                    enabled: !busy,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Başlık / açıklama',
                      hintText: 'Örn. Akşam yemeği',
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Harcama başlığı zorunlu.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: totalController,
                    enabled: !busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Toplam tutar (₺)',
                      hintText: '1200,00',
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (v) {
                      try {
                        parseCents(v ?? '');
                        return null;
                      } catch (e) {
                        return sharedErrorText(e);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: busy ? null : pickDate,
                    icon: const Icon(Icons.calendar_month_outlined, size: 18),
                    label: Text('Tarih: ${dateText(expenseDate)}'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: payerId.isEmpty ? null : payerId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Ödeyen kişi',
                      helperText: hasSettled
                          ? 'Ödenmiş pay bulunduğu için ödeyen değiştirilemez.'
                          : null,
                    ),
                    items: [
                      for (final member in widget.group.members)
                        DropdownMenuItem<String>(
                          value: member.userId,
                          child: Text(
                            '${member.displayName}${member.userId == me ? ' (Ben)' : ''}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (busy || hasSettled)
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => payerId = value);
                            }
                          },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Katılan üyeler (${selected.length}/${widget.group.members.length})',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      if (selected.length < widget.group.members.length)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  selectedIds.addAll(
                                    widget.group.members.map((m) => m.userId),
                                  );
                                }),
                          child: const Text('Tümünü seç'),
                        ),
                    ],
                  ),
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final member in widget.group.members)
                          CheckboxListTile(
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: selectedIds.contains(member.userId),
                            title: Text(
                              '${member.displayName}${member.userId == me ? ' (Ben)' : ''}',
                            ),
                            subtitle: settledByDebtor.containsKey(member.userId)
                                ? Text(
                                    'Ödendi (${money(settledByDebtor[member.userId]!.cents)}) — çıkarılamaz',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: tone(context, green),
                                    ),
                                  )
                                : member.userId == payerId
                                ? const Text(
                                    'Ödeyen',
                                    style: TextStyle(fontSize: 11.5),
                                  )
                                : null,
                            onChanged:
                                (busy ||
                                    settledByDebtor.containsKey(member.userId))
                                ? null
                                : (checked) => setState(() {
                                    if (checked == true) {
                                      selectedIds.add(member.userId);
                                    } else {
                                      selectedIds.remove(member.userId);
                                    }
                                  }),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<SplitMode>(
                    segments: const [
                      ButtonSegment(
                        value: SplitMode.equal,
                        label: Text(
                          'Eşit bölüştür',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ButtonSegment(
                        value: SplitMode.custom,
                        label: Text(
                          'Özel pay',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    selected: {splitMode},
                    onSelectionChanged: busy
                        ? null
                        : (selection) => setState(() {
                            splitMode = selection.first;
                            if (splitMode == SplitMode.custom) {
                              prefillCustomFromEqualIfBlank();
                            }
                          }),
                  ),
                  const SizedBox(height: 14),
                  if (splitMode == SplitMode.equal) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: 0.45,
                        ),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.7),
                        ),
                      ),
                      child: selected.isEmpty
                          ? Text(
                              'Bölüştürme önizlemesi için en az bir katılımcı seçin.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: tone(context, amber),
                              ),
                            )
                          : equalPreview == null
                          ? Text(
                              'Canlı bölüştürme önizlemesi için geçerli bir tutar girin.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: scheme.onSurface.withValues(alpha: 0.65),
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Bölüştürme önizlemesi · ${selected.length} kişi',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                for (final member in selected) ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                member.displayName,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              Text(
                                                member.userId == payerId
                                                    ? '(kendi payı — borç oluşmaz)'
                                                    : settledByDebtor
                                                          .containsKey(
                                                            member.userId,
                                                          )
                                                    ? 'Ödenmiş pay'
                                                    : 'Onay isteği gönderilecek',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color:
                                                      member.userId == payerId
                                                      ? scheme.primary
                                                      : scheme.onSurface
                                                            .withValues(
                                                              alpha: 0.62,
                                                            ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          money(equalPreview[member.userId]!),
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: member.userId == payerId
                                                ? scheme.onSurface.withValues(
                                                    alpha: 0.72,
                                                  )
                                                : scheme.onSurface,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                    ),
                  ] else ...[
                    if (selected.isEmpty)
                      Text(
                        'Özel pay girmek için en az bir katılımcı seçin.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tone(context, amber),
                        ),
                      )
                    else ...[
                      for (final member in selected) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      member.displayName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (member.userId == payerId)
                                      Text(
                                        '(kendi payı — borç oluşmaz)',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: scheme.primary,
                                        ),
                                      )
                                    else if (settledByDebtor.containsKey(
                                      member.userId,
                                    ))
                                      Text(
                                        'Ödendi — değiştirilemez',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: tone(context, green),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 116,
                                child: TextField(
                                  controller: customControllers[member.userId],
                                  enabled:
                                      !busy &&
                                      !settledByDebtor.containsKey(
                                        member.userId,
                                      ),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'Pay (₺)',
                                    isDense: true,
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      Builder(
                        builder: (context) {
                          final remaining = customEval.remainingCents;
                          final isBalanced =
                              remaining == 0 && customEval.allValid;
                          final statusColor = remaining == null
                              ? scheme.onSurface.withValues(alpha: 0.7)
                              : isBalanced
                              ? tone(context, green)
                              : remaining > 0
                              ? tone(context, amber)
                              : tone(context, red);
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: statusColor.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 4,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      remaining == null
                                          ? 'Kalan: —'
                                          : 'Kalan: ${money(remaining)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: statusColor,
                                      ),
                                    ),
                                    Text(
                                      'Pay toplamı: ${money(customEval.sumCents)}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onSurface.withValues(
                                          alpha: 0.72,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (!customEval.allValid)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Seçili her üye için sıfırdan büyük tutar girin.',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: tone(context, amber),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      style: TextStyle(color: tone(context, red), fontSize: 13),
                    ),
                  ],
                  if (busy) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: canSave ? submit : null,
            child: Text(busy ? 'Kaydediliyor…' : 'Kaydet'),
          ),
        ],
      ),
    );
  }
}

Future<bool?> showMutualDebtDialog(
  BuildContext context, {
  required SharedLedgerRepository repo,
  SharedObligation? editing,
}) => showDialog<bool>(
  context: context,
  builder: (_) => _MutualDebtDialog(repo: repo, editing: editing),
);

class _MutualDebtDialog extends StatefulWidget {
  final SharedLedgerRepository repo;
  final SharedObligation? editing;
  const _MutualDebtDialog({required this.repo, this.editing});

  @override
  State<_MutualDebtDialog> createState() => _MutualDebtDialogState();
}

class _MutualDebtDialogState extends State<_MutualDebtDialog> {
  final formKey = GlobalKey<FormState>();
  final lookupController = TextEditingController();
  late final amountController = TextEditingController(
    text: widget.editing == null
        ? ''
        : formatCentsForInput(widget.editing!.cents),
  );
  late final descriptionController = TextEditingController(
    text: widget.editing?.description ?? '',
  );
  late DateTime dueDate = widget.editing == null
      ? DateTime.now()
      : safeParseSharedDate(widget.editing!.dueDate);
  bool creatorIsCreditor = true;
  SharedProfile? foundUser;
  bool lookingUp = false;
  bool busy = false;
  String? error;

  bool get isEditing => widget.editing != null;

  @override
  void dispose() {
    lookupController.dispose();
    amountController.dispose();
    descriptionController.dispose();
    super.dispose();
  }

  Future<void> findUser() async {
    if (busy || lookingUp) return;
    final query = lookupController.text.trim();
    if (query.isEmpty) {
      setState(() => error = 'Kullanıcı kodu (PD-XXXXXX) veya e-posta girin.');
      return;
    }
    setState(() {
      lookingUp = true;
      error = null;
      foundUser = null;
    });
    try {
      final profile = await widget.repo.lookupUser(query);
      if (mounted) {
        setState(() {
          foundUser = profile;
          lookingUp = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = sharedErrorText(e);
          lookingUp = false;
        });
      }
    }
  }

  Future<void> scanUserQr() async {
    if (busy || lookingUp) return;
    final scanned = await scanEvdeyimQrCode(
      context,
      title: 'Kullanıcı QR kodu tara',
      hint: 'Karşı tarafın EvdeyimSendeyim kullanıcı QR kodunu okutun.',
      parse: EvdeyimQrCodec.parseUserIdentifier,
    );
    if (scanned != null && mounted) {
      lookupController.value = TextEditingValue(
        text: scanned,
        selection: TextSelection.collapsed(offset: scanned.length),
      );
      await findUser();
    }
  }

  Future<void> pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: dueDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (picked != null && mounted) {
      setState(() => dueDate = picked);
    }
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate() || busy) return;
    if (!isEditing && foundUser == null) {
      setState(() => error = 'Önce karşı tarafı "Kullanıcıyı bul" ile doğrulayın.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final cents = parseCents(amountController.text);
      if (isEditing) {
        await widget.repo.updateMutualDebt(
          obligationId: widget.editing!.id,
          cents: cents,
          description: descriptionController.text.trim(),
          dueDate: dateText(dueDate),
        );
        if (mounted) {
          notice(
            context,
            'Kayıt güncellendi; karşı taraftan yeniden onay istendi.',
          );
          Navigator.pop(context, true);
        }
      } else {
        await widget.repo.createMutualDebt(
          counterpartyId: foundUser!.userId,
          cents: cents,
          description: descriptionController.text.trim(),
          dueDate: dateText(dueDate),
          creatorIsCreditor: creatorIsCreditor,
        );
        if (mounted) {
          notice(
            context,
            '${foundUser!.displayName} için onay isteği gönderildi.',
          );
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = sharedErrorText(e);
          busy = false;
        });
      }
    }
  }

  Widget directionOption({
    required bool value,
    required String title,
    required String subtitle,
    required Color accent,
    required IconData icon,
  }) {
    final selected = creatorIsCreditor == value;
    final resolved = tone(context, accent);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? resolved.withValues(alpha: 0.12)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? resolved : scheme.outlineVariant,
          width: selected ? 1.4 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : () => setState(() => creatorIsCreditor = value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, color: resolved, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: selected ? resolved : scheme.onSurface,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 20,
                color: selected ? resolved : scheme.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.repo.currentUserId ?? '';
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(
          isEditing ? 'Karşılıklı borcu düzenle' : 'Karşılıklı borç iste',
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isEditing) ...[
                    evdeyimInfoBanner(
                      context,
                      'Değişiklik karşı taraf yeniden onaylayana kadar aktif olmaz.',
                      accent: amber,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Karşı taraf: ${widget.editing!.counterpartyName(me)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                  ] else ...[
                    TextField(
                      controller: lookupController,
                      enabled: !busy && !lookingUp,
                      decoration: const InputDecoration(
                        labelText: 'Kullanıcı kodu veya e-posta',
                        hintText: 'PD-XXXXXX veya ornek@eposta.com',
                      ),
                      onChanged: (_) {
                        if (foundUser != null) {
                          setState(() => foundUser = null);
                        }
                      },
                      onSubmitted: (_) => findUser(),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: (busy || lookingUp) ? null : findUser,
                          icon: lookingUp
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.person_search_outlined,
                                  size: 18,
                                ),
                          label: Text(
                            lookingUp ? 'Aranıyor…' : 'Kullanıcıyı bul',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: (busy || lookingUp) ? null : scanUserQr,
                          icon: const Icon(Icons.qr_code_scanner, size: 18),
                          label: const Text('QR ile tara'),
                        ),
                      ],
                    ),
                    if (foundUser != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            evdeyimInitialAvatar(
                              context,
                              foundUser!.displayName,
                              size: 36,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    foundUser!.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    foundUser!.userCode,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      color: scheme.onSurface.withValues(
                                        alpha: 0.72,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.check_circle_outline,
                              color: tone(context, green),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    directionOption(
                      value: true,
                      title: 'Bana borçlu (Alacağım)',
                      subtitle: 'Karşı taraf onayladığında alacağın olur.',
                      accent: green,
                      icon: Icons.south_west_rounded,
                    ),
                    const SizedBox(height: 8),
                    directionOption(
                      value: false,
                      title: 'Ben borçluyum (Vereceğim)',
                      subtitle: 'Karşı taraf onayladığında vereceğin olur.',
                      accent: red,
                      icon: Icons.north_east_rounded,
                    ),
                    const SizedBox(height: 14),
                  ],
                  TextFormField(
                    controller: amountController,
                    enabled: !busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Tutar (₺)',
                      hintText: '500,00',
                    ),
                    validator: (v) {
                      try {
                        parseCents(v ?? '');
                        return null;
                      } catch (e) {
                        return sharedErrorText(e);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: descriptionController,
                    enabled: !busy,
                    maxLines: 2,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Açıklama',
                      hintText: 'Örn. Konser bileti',
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Kısa bir açıklama girin.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: busy ? null : pickDate,
                    icon: const Icon(Icons.calendar_month_outlined, size: 18),
                    label: Text('Tarih / vade: ${dateText(dueDate)}'),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      style: TextStyle(color: tone(context, red), fontSize: 13),
                    ),
                  ],
                  if (busy) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: busy ? null : submit,
            child: Text(
              busy
                  ? 'Gönderiliyor…'
                  : isEditing
                  ? 'Güncelle'
                  : 'İstek gönder',
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> showReasonDialog(
  BuildContext context, {
  required String title,
  required String label,
  required String confirmText,
  bool requiredReason = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _ReasonDialog(
    title: title,
    label: label,
    confirmText: confirmText,
    requiredReason: requiredReason,
  ),
);

class _ReasonDialog extends StatefulWidget {
  final String title;
  final String label;
  final String confirmText;
  final bool requiredReason;

  const _ReasonDialog({
    required this.title,
    required this.label,
    required this.confirmText,
    required this.requiredReason,
  });

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final formKey = GlobalKey<FormState>();
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    if (!formKey.currentState!.validate()) return;
    Navigator.pop(context, controller.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: widget.label),
            validator: (v) {
              if (widget.requiredReason && (v == null || v.trim().isEmpty)) {
                return 'Bu alan zorunludur.';
              }
              return null;
            },
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Vazgeç'),
      ),
      FilledButton(onPressed: submit, child: Text(widget.confirmText)),
    ],
  );
}
