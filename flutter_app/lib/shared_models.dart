import 'ledger.dart';

const int _maxSharedCents = 900000000000000;

enum ObligationStatus {
  pendingApproval('pending_approval', 'Onay bekliyor'),
  active('active', 'Aktif'),
  disputed('disputed', 'İtiraz edildi'),
  paymentPending('payment_pending', 'Ödeme onayı bekliyor'),
  settled('settled', 'Ödendi'),
  cancelled('cancelled', 'İptal edildi');

  final String wireValue;
  final String label;

  const ObligationStatus(this.wireValue, this.label);

  factory ObligationStatus.fromWire(String value) {
    for (final status in values) {
      if (status.wireValue == value) return status;
    }
    throw FormatException('Bilinmeyen borç durumu: $value');
  }
}

enum SplitMode {
  equal('equal', 'Eşit bölüştür'),
  custom('custom', 'Özel pay');

  final String wireValue;
  final String label;

  const SplitMode(this.wireValue, this.label);

  factory SplitMode.fromWire(String value) {
    for (final mode in values) {
      if (mode.wireValue == value) return mode;
    }
    throw FormatException('Bilinmeyen bölüştürme modu: $value');
  }
}

enum GroupRole {
  admin('admin', 'Yönetici'),
  member('member', 'Üye');

  final String wireValue;
  final String label;

  const GroupRole(this.wireValue, this.label);

  factory GroupRole.fromWire(String value) {
    for (final role in values) {
      if (role.wireValue == value) return role;
    }
    throw FormatException('Bilinmeyen grup rolü: $value');
  }
}

class SharedProfile {
  final String userId;
  final String displayName;
  final String userCode;

  const SharedProfile({
    required this.userId,
    required this.displayName,
    required this.userCode,
  });

  factory SharedProfile.fromJson(Map<String, dynamic> json) => SharedProfile(
    userId: _readString(json, 'user_id'),
    displayName: _readString(json, 'display_name'),
    userCode: _readString(json, 'user_code'),
  );

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'display_name': displayName,
    'user_code': userCode,
  };

  SharedProfile copyWith({
    String? userId,
    String? displayName,
    String? userCode,
  }) => SharedProfile(
    userId: userId ?? this.userId,
    displayName: displayName ?? this.displayName,
    userCode: userCode ?? this.userCode,
  );
}

class GroupInvite {
  final String code;
  final DateTime expiresAt;
  final int useCount;
  final int? maxUses;

  const GroupInvite({
    required this.code,
    required this.expiresAt,
    required this.useCount,
    this.maxUses,
  });

  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now);

  bool get isExpired => isExpiredAt(DateTime.now());

  bool get isExhausted => maxUses != null && useCount >= maxUses!;

  bool isUsableAt(DateTime now) => !isExpiredAt(now) && !isExhausted;

  bool get isUsable => !isExpired && !isExhausted;

  factory GroupInvite.fromJson(Map<String, dynamic> json) => GroupInvite(
    code: _readString(json, 'code'),
    expiresAt: _readDateTime(json, 'expires_at'),
    useCount: _readInt(json, 'use_count', fallback: 0),
    maxUses: _readNullableInt(json, 'max_uses'),
  );

  Map<String, dynamic> toJson() => {
    'code': code,
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'use_count': useCount,
    'max_uses': maxUses,
  };
}

class GroupMember {
  final String userId;
  final String displayName;
  final String userCode;
  final GroupRole role;
  final DateTime joinedAt;

  const GroupMember({
    required this.userId,
    required this.displayName,
    required this.userCode,
    required this.role,
    required this.joinedAt,
  });

  bool get isAdmin => role == GroupRole.admin;

  factory GroupMember.fromJson(Map<String, dynamic> json) => GroupMember(
    userId: _readString(json, 'user_id'),
    displayName: _readString(json, 'display_name'),
    userCode: _readString(json, 'user_code'),
    role: GroupRole.fromWire(_readString(json, 'role')),
    joinedAt: _readDateTime(json, 'joined_at'),
  );

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'display_name': displayName,
    'user_code': userCode,
    'role': role.wireValue,
    'joined_at': joinedAt.toUtc().toIso8601String(),
  };
}

class GroupExpense {
  final String id;
  final String groupId;
  final String title;
  final int totalCents;
  final String expenseDate;
  final String payerId;
  final String payerName;
  final int payerShareCents;
  final SplitMode splitMode;
  final int version;
  final String createdBy;
  final DateTime createdAt;
  final DateTime updatedAt;

  const GroupExpense({
    required this.id,
    required this.groupId,
    required this.title,
    required this.totalCents,
    required this.expenseDate,
    required this.payerId,
    required this.payerName,
    required this.payerShareCents,
    required this.splitMode,
    required this.version,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });

  bool canEdit(String me, {required bool isGroupAdmin}) =>
      isGroupAdmin || createdBy == me || payerId == me;

  factory GroupExpense.fromJson(Map<String, dynamic> json) => GroupExpense(
    id: _readString(json, 'id'),
    groupId: _readString(json, 'group_id'),
    title: _readString(json, 'title'),
    totalCents: _readInt(json, 'total_cents'),
    expenseDate: _readString(json, 'expense_date'),
    payerId: _readString(json, 'payer_id'),
    payerName: _readString(json, 'payer_name'),
    payerShareCents: _readInt(json, 'payer_share_cents', fallback: 0),
    splitMode: SplitMode.fromWire(_readString(json, 'split_mode')),
    version: _readInt(json, 'version', fallback: 1),
    createdBy: _readString(json, 'created_by'),
    createdAt: _readDateTime(json, 'created_at'),
    updatedAt: _readDateTime(json, 'updated_at'),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'group_id': groupId,
    'title': title,
    'total_cents': totalCents,
    'expense_date': expenseDate,
    'payer_id': payerId,
    'payer_name': payerName,
    'payer_share_cents': payerShareCents,
    'split_mode': splitMode.wireValue,
    'version': version,
    'created_by': createdBy,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };
}

class SharedGroup {
  final String id;
  final String name;
  final String description;
  final String createdBy;
  final GroupRole myRole;
  final DateTime createdAt;
  final GroupInvite? activeInvite;
  final List<GroupMember> members;
  final List<GroupExpense> expenses;

  const SharedGroup({
    required this.id,
    required this.name,
    required this.description,
    required this.createdBy,
    required this.myRole,
    required this.createdAt,
    this.activeInvite,
    required this.members,
    required this.expenses,
  });

  bool get isAdmin => myRole == GroupRole.admin;

  factory SharedGroup.fromJson(Map<String, dynamic> json) {
    final inviteRaw = json['active_invite'];
    return SharedGroup(
      id: _readString(json, 'id'),
      name: _readString(json, 'name'),
      description: _readNullableString(json, 'description') ?? '',
      createdBy: _readString(json, 'created_by'),
      myRole: GroupRole.fromWire(_readString(json, 'my_role')),
      createdAt: _readDateTime(json, 'created_at'),
      activeInvite: inviteRaw == null
          ? null
          : GroupInvite.fromJson(_asMap(inviteRaw, 'active_invite')),
      members: List<GroupMember>.unmodifiable(
        _asMapList(json['members'], 'members').map(GroupMember.fromJson),
      ),
      expenses: List<GroupExpense>.unmodifiable(
        _asMapList(json['expenses'], 'expenses').map(GroupExpense.fromJson),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'created_by': createdBy,
    'my_role': myRole.wireValue,
    'created_at': createdAt.toUtc().toIso8601String(),
    'active_invite': activeInvite?.toJson(),
    'members': members.map((m) => m.toJson()).toList(),
    'expenses': expenses.map((e) => e.toJson()).toList(),
  };
}

class SharedObligation {
  final String id;
  final String? groupId;
  final String? groupName;
  final String? expenseId;
  final String creditorId;
  final String creditorName;
  final String debtorId;
  final String debtorName;
  final String createdBy;
  final String approvalRequiredBy;
  final int cents;
  final int? previousCents;
  final String description;
  final String dueDate;
  final ObligationStatus status;
  final String? disputeReason;
  final String? paymentNote;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? approvedAt;
  final DateTime? paymentMarkedAt;
  final DateTime? settledAt;

  const SharedObligation({
    required this.id,
    this.groupId,
    this.groupName,
    this.expenseId,
    required this.creditorId,
    required this.creditorName,
    required this.debtorId,
    required this.debtorName,
    required this.createdBy,
    required this.approvalRequiredBy,
    required this.cents,
    this.previousCents,
    required this.description,
    required this.dueDate,
    required this.status,
    this.disputeReason,
    this.paymentNote,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    this.approvedAt,
    this.paymentMarkedAt,
    this.settledAt,
  });

  bool isCreditor(String me) => creditorId == me;

  bool isDebtor(String me) => debtorId == me;

  bool isParticipant(String me) => creditorId == me || debtorId == me;

  bool get isGroup => groupId != null;

  bool needsMyApproval(String me) =>
      status == ObligationStatus.pendingApproval && approvalRequiredBy == me;

  bool needsMyPaymentConfirmation(String me) =>
      status == ObligationStatus.paymentPending && creditorId == me;

  bool canMarkPaid(String me) =>
      status == ObligationStatus.active && debtorId == me;

  bool canCancel(String me) =>
      createdBy == me &&
      (status == ObligationStatus.pendingApproval ||
          status == ObligationStatus.disputed);

  bool canEditMutual(String me) =>
      !isGroup &&
      (creditorId == me || debtorId == me) &&
      status != ObligationStatus.settled &&
      status != ObligationStatus.cancelled;

  bool get isOpen =>
      status == ObligationStatus.active ||
      status == ObligationStatus.paymentPending;

  bool get isActionable =>
      status == ObligationStatus.pendingApproval ||
      status == ObligationStatus.paymentPending ||
      status == ObligationStatus.disputed;

  String counterpartyName(String me) =>
      isCreditor(me) ? debtorName : creditorName;

  String counterpartyId(String me) => isCreditor(me) ? debtorId : creditorId;

  factory SharedObligation.fromJson(Map<String, dynamic> json) =>
      SharedObligation(
        id: _readString(json, 'id'),
        groupId: _readNullableString(json, 'group_id'),
        groupName: _readNullableString(json, 'group_name'),
        expenseId: _readNullableString(json, 'expense_id'),
        creditorId: _readString(json, 'creditor_id'),
        creditorName: _readString(json, 'creditor_name'),
        debtorId: _readString(json, 'debtor_id'),
        debtorName: _readString(json, 'debtor_name'),
        createdBy: _readString(json, 'created_by'),
        approvalRequiredBy: _readString(json, 'approval_required_by'),
        cents: _readInt(json, 'cents'),
        previousCents: _readNullableInt(json, 'previous_cents'),
        description: _readString(json, 'description'),
        dueDate: _readString(json, 'due_date'),
        status: ObligationStatus.fromWire(_readString(json, 'status')),
        disputeReason: _readNullableString(json, 'dispute_reason'),
        paymentNote: _readNullableString(json, 'payment_note'),
        version: _readInt(json, 'version', fallback: 1),
        createdAt: _readDateTime(json, 'created_at'),
        updatedAt: _readDateTime(json, 'updated_at'),
        approvedAt: _readNullableDateTime(json, 'approved_at'),
        paymentMarkedAt: _readNullableDateTime(json, 'payment_marked_at'),
        settledAt: _readNullableDateTime(json, 'settled_at'),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'group_id': groupId,
    'group_name': groupName,
    'expense_id': expenseId,
    'creditor_id': creditorId,
    'creditor_name': creditorName,
    'debtor_id': debtorId,
    'debtor_name': debtorName,
    'created_by': createdBy,
    'approval_required_by': approvalRequiredBy,
    'cents': cents,
    'previous_cents': previousCents,
    'description': description,
    'due_date': dueDate,
    'status': status.wireValue,
    'dispute_reason': disputeReason,
    'payment_note': paymentNote,
    'version': version,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'approved_at': approvedAt?.toUtc().toIso8601String(),
    'payment_marked_at': paymentMarkedAt?.toUtc().toIso8601String(),
    'settled_at': settledAt?.toUtc().toIso8601String(),
  };
}

class SharedEvent {
  final int id;
  final String? groupId;
  final String? expenseId;
  final String? obligationId;
  final String actorId;
  final String actorName;
  final String eventType;
  final String detail;
  final DateTime createdAt;

  const SharedEvent({
    required this.id,
    this.groupId,
    this.expenseId,
    this.obligationId,
    required this.actorId,
    required this.actorName,
    required this.eventType,
    required this.detail,
    required this.createdAt,
  });

  factory SharedEvent.fromJson(Map<String, dynamic> json) => SharedEvent(
    id: _readInt(json, 'id'),
    groupId: _readNullableString(json, 'group_id'),
    expenseId: _readNullableString(json, 'expense_id'),
    obligationId: _readNullableString(json, 'obligation_id'),
    actorId: _readString(json, 'actor_id'),
    actorName: _readString(json, 'actor_name'),
    eventType: _readString(json, 'event_type'),
    detail: _readNullableString(json, 'detail') ?? '',
    createdAt: _readDateTime(json, 'created_at'),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'group_id': groupId,
    'expense_id': expenseId,
    'obligation_id': obligationId,
    'actor_id': actorId,
    'actor_name': actorName,
    'event_type': eventType,
    'detail': detail,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

class ExpenseShareInput {
  final String userId;
  final int cents;

  const ExpenseShareInput({required this.userId, required this.cents});

  factory ExpenseShareInput.fromJson(Map<String, dynamic> json) =>
      ExpenseShareInput(
        userId: _readString(json, 'user_id'),
        cents: _readInt(json, 'cents'),
      );

  Map<String, dynamic> toJson() => {'user_id': userId, 'cents': cents};
}

class SharedBalanceSummary {
  final int activeReceivableCents;
  final int activePayableCents;
  final int pendingApprovalReceivableCents;
  final int pendingApprovalPayableCents;
  final int settledReceivableCents;
  final int settledPayableCents;

  const SharedBalanceSummary({
    required this.activeReceivableCents,
    required this.activePayableCents,
    required this.pendingApprovalReceivableCents,
    required this.pendingApprovalPayableCents,
    required this.settledReceivableCents,
    required this.settledPayableCents,
  });

  static const SharedBalanceSummary zero = SharedBalanceSummary(
    activeReceivableCents: 0,
    activePayableCents: 0,
    pendingApprovalReceivableCents: 0,
    pendingApprovalPayableCents: 0,
    settledReceivableCents: 0,
    settledPayableCents: 0,
  );

  int get netActiveCents => activeReceivableCents - activePayableCents;
}

class EvdeyimOverview {
  final SharedProfile profile;
  final List<SharedGroup> groups;
  final List<SharedObligation> obligations;
  final List<SharedEvent> events;

  const EvdeyimOverview({
    required this.profile,
    required this.groups,
    required this.obligations,
    required this.events,
  });

  factory EvdeyimOverview.fromJson(Map<String, dynamic> json) =>
      EvdeyimOverview(
        profile: SharedProfile.fromJson(_asMap(json['profile'], 'profile')),
        groups: List<SharedGroup>.unmodifiable(
          _asMapList(json['groups'], 'groups').map(SharedGroup.fromJson),
        ),
        obligations: List<SharedObligation>.unmodifiable(
          _asMapList(
            json['obligations'],
            'obligations',
          ).map(SharedObligation.fromJson),
        ),
        events: List<SharedEvent>.unmodifiable(
          _asMapList(json['events'], 'events').map(SharedEvent.fromJson),
        ),
      );

  int get actionRequiredCount {
    final me = profile.userId;
    var count = 0;
    for (final o in obligations) {
      if (_isActionRequiredFor(o, me)) count++;
    }
    return count;
  }

  int groupActionRequiredCount(String groupId) {
    final me = profile.userId;
    var count = 0;
    for (final o in obligations) {
      if (o.groupId == groupId && _isActionRequiredFor(o, me)) count++;
    }
    return count;
  }

  SharedBalanceSummary balanceSummary({String? groupId}) =>
      SplitCalculator.summarize(obligations, profile.userId, groupId: groupId);

  List<SharedObligation> groupObligations(String groupId) =>
      obligations.where((o) => o.groupId == groupId).toList();

  List<SharedObligation> expenseObligations(String expenseId) =>
      obligations.where((o) => o.expenseId == expenseId).toList();

  List<SharedObligation> get mutualObligations =>
      obligations.where((o) => !o.isGroup).toList();

  SharedGroup? groupById(String groupId) {
    for (final group in groups) {
      if (group.id == groupId) return group;
    }
    return null;
  }

  static bool _isActionRequiredFor(SharedObligation o, String me) {
    if (o.needsMyApproval(me)) return true;
    if (o.needsMyPaymentConfirmation(me)) return true;
    if (o.status == ObligationStatus.disputed &&
        (o.createdBy == me || o.isCreditor(me) || o.isDebtor(me))) {
      return true;
    }
    return false;
  }
}

class SplitCalculator {
  const SplitCalculator._();

  static Map<String, int> equalSplit({
    required int totalCents,
    required List<String> participantIds,
    String? payerId,
  }) {
    if (totalCents <= 0 || totalCents > _maxSharedCents) {
      throw const FormatException(
        'Toplam tutar sıfırdan büyük ve desteklenen aralıkta olmalı.',
      );
    }
    if (participantIds.isEmpty) {
      throw const FormatException('En az bir katılımcı seçin.');
    }
    final seen = <String>{};
    for (final id in participantIds) {
      if (id.trim().isEmpty) {
        throw const FormatException('Geçersiz katılımcı kimliği.');
      }
      if (!seen.add(id)) {
        throw const FormatException('Aynı üye birden fazla kez seçilemez.');
      }
    }
    final count = participantIds.length;
    final base = totalCents ~/ count;
    if (base <= 0) {
      throw const FormatException(
        'Toplam tutar her katılımcıya en az 0,01 ₺ düşecek kadar büyük olmalı.',
      );
    }
    final remainder = totalCents % count;

    // Deterministic priority order independent of caller list order:
    // payer first (when included), then remaining participants sorted by id.
    final priority = <String>[
      if (payerId != null && seen.contains(payerId)) payerId,
      ...(participantIds.where((id) => id != payerId).toList()..sort()),
    ];
    final extraReceivers = priority.take(remainder).toSet();

    return {
      for (final id in participantIds)
        id: base + (extraReceivers.contains(id) ? 1 : 0),
    };
  }

  static List<ExpenseShareInput> equalShareInputs({
    required int totalCents,
    required List<String> participantIds,
    String? payerId,
  }) {
    final split = equalSplit(
      totalCents: totalCents,
      participantIds: participantIds,
      payerId: payerId,
    );
    return [
      for (final entry in split.entries)
        ExpenseShareInput(userId: entry.key, cents: entry.value),
    ];
  }

  static void validateCustomShares({
    required int totalCents,
    required List<ExpenseShareInput> shares,
  }) {
    if (totalCents <= 0 || totalCents > _maxSharedCents) {
      throw const FormatException(
        'Toplam tutar sıfırdan büyük ve desteklenen aralıkta olmalı.',
      );
    }
    if (shares.isEmpty) {
      throw const FormatException('En az bir katılımcı payı girin.');
    }
    final seen = <String>{};
    var sum = 0;
    for (final share in shares) {
      if (share.userId.trim().isEmpty) {
        throw const FormatException('Geçersiz katılımcı kimliği.');
      }
      if (!seen.add(share.userId)) {
        throw const FormatException('Aynı üye için birden fazla pay girilemez.');
      }
      if (share.cents <= 0 || share.cents > _maxSharedCents) {
        throw const FormatException(
          'Her katılımcının payı sıfırdan büyük olmalı.',
        );
      }
      sum += share.cents;
    }
    if (sum != totalCents) {
      final diff = totalCents - sum;
      final label = diff > 0 ? 'eksik' : 'fazla';
      throw FormatException(
        'Payların toplamı harcama tutarına eşit olmalı ($label: ${money(diff.abs())}).',
      );
    }
  }

  static SharedBalanceSummary summarize(
    List<SharedObligation> obligations,
    String me, {
    String? groupId,
  }) {
    var activeReceivable = 0;
    var activePayable = 0;
    var pendingReceivable = 0;
    var pendingPayable = 0;
    var settledReceivable = 0;
    var settledPayable = 0;

    for (final o in obligations) {
      if (groupId != null && o.groupId != groupId) continue;
      final isCreditor = o.isCreditor(me);
      final isDebtor = o.isDebtor(me);
      if (!isCreditor && !isDebtor) continue;

      switch (o.status) {
        case ObligationStatus.active:
        case ObligationStatus.paymentPending:
          if (isCreditor) {
            activeReceivable += o.cents;
          } else {
            activePayable += o.cents;
          }
        case ObligationStatus.pendingApproval:
          if (isCreditor) {
            pendingReceivable += o.cents;
          } else {
            pendingPayable += o.cents;
          }
        case ObligationStatus.settled:
          if (isCreditor) {
            settledReceivable += o.cents;
          } else {
            settledPayable += o.cents;
          }
        case ObligationStatus.disputed:
        case ObligationStatus.cancelled:
          break;
      }
    }

    return SharedBalanceSummary(
      activeReceivableCents: activeReceivable,
      activePayableCents: activePayable,
      pendingApprovalReceivableCents: pendingReceivable,
      pendingApprovalPayableCents: pendingPayable,
      settledReceivableCents: settledReceivable,
      settledPayableCents: settledPayable,
    );
  }
}

class SharedLedgerException implements Exception {
  final String message;
  final bool schemaNotDeployed;
  final bool authRequired;

  const SharedLedgerException(
    this.message, {
    this.schemaNotDeployed = false,
    this.authRequired = false,
  });

  @override
  String toString() => message;
}

Map<String, dynamic> _asMap(Object? value, String fieldName) {
  if (value is Map) return Map<String, dynamic>.from(value);
  throw FormatException('Geçersiz sunucu alanı ($fieldName).');
}

List<Map<String, dynamic>> _asMapList(Object? value, String fieldName) {
  if (value == null) return const [];
  if (value is List) {
    return value.map((item) => _asMap(item, fieldName)).toList();
  }
  throw FormatException('Geçersiz sunucu listesi ($fieldName).');
}

String _readString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('Eksik veya geçersiz metin alanı: $key');
}

String? _readNullableString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Geçersiz metin alanı: $key');
}

int _readInt(Map<String, dynamic> json, String key, {int? fallback}) {
  final value = json[key];
  if (value == null && fallback != null) return fallback;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Eksik veya geçersiz sayı alanı: $key');
}

int? _readNullableInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Geçersiz sayı alanı: $key');
}

DateTime _readDateTime(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is DateTime) return value;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Eksik veya geçersiz tarih alanı: $key');
}

DateTime? _readNullableDateTime(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Geçersiz tarih alanı: $key');
}
