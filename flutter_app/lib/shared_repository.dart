import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_feedback.dart';
import 'ledger.dart';
import 'shared_models.dart';

const String _schemaNotDeployedMessage =
    'EvdeyimSendeyim sunucu tabloları henüz Supabase projesine uygulanmamış. SQL migration dosyasını uyguladıktan sonra tekrar deneyin.';
const String _authRequiredMessage =
    'EvdeyimSendeyim kullanmak için bulut hesabınıza giriş yapın.';
const int _maxSharedCents = 900000000000000;
const int _maxDisplayNameChanges = 10;
const String _displayNameLimitReachedMessage =
    'Görünen ad değiştirme sınırına ulaştınız. Yardım için yöneticiyle iletişime geçin.';
const String _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

abstract interface class SharedLedgerRepository {
  bool get isSignedIn;
  String? get currentUserId;

  Stream<void> watchChanges({Duration interval = const Duration(seconds: 8)});

  Future<EvdeyimOverview> fetchOverview();

  Future<SharedProfile> updateDisplayName(String displayName);

  Future<SharedProfile> lookupUser(String identifier);

  Future<SharedGroup> createGroup({
    required String name,
    String description = '',
  });

  Future<GroupInvite> rotateGroupInvite(
    String groupId, {
    int ttlHours = 168,
    int? maxUses,
  });

  Future<void> revokeGroupInvite(String groupId);

  Future<({String groupId, String groupName, bool alreadyMember})>
  joinGroupByCode(String code);

  Future<void> leaveGroup(String groupId);

  Future<({String expenseId, int createdObligations})> createGroupExpense({
    required String groupId,
    required String title,
    required int totalCents,
    required String expenseDate,
    required String payerId,
    required SplitMode splitMode,
    required List<ExpenseShareInput> shares,
  });

  Future<({String expenseId, int reapprovalCount})> updateGroupExpense({
    required String expenseId,
    required String title,
    required int totalCents,
    required String expenseDate,
    required String payerId,
    required SplitMode splitMode,
    required List<ExpenseShareInput> shares,
  });

  Future<String> createMutualDebt({
    required String counterpartyId,
    required int cents,
    required String description,
    required String dueDate,
    required bool creatorIsCreditor,
  });

  Future<void> updateMutualDebt({
    required String obligationId,
    required int cents,
    required String description,
    required String dueDate,
  });

  Future<void> respondObligation({
    required String obligationId,
    required bool approve,
    String? reason,
  });

  Future<void> markObligationPaid({
    required String obligationId,
    String? note,
  });

  Future<void> confirmObligationPayment({
    required String obligationId,
    required bool confirm,
    String? reason,
  });

  Future<void> cancelObligation(String obligationId);
}

class SupabaseSharedRepository implements SharedLedgerRepository {
  final SupabaseClient client;
  final StreamController<void> _localMutations =
      StreamController<void>.broadcast();

  SupabaseSharedRepository(this.client);

  @override
  bool get isSignedIn => client.auth.currentUser != null;

  @override
  String? get currentUserId => client.auth.currentUser?.id;

  void _notifyChanged() {
    if (!_localMutations.isClosed) {
      _localMutations.add(null);
    }
  }

  @override
  Stream<void> watchChanges({Duration interval = const Duration(seconds: 8)}) {
    late StreamController<void> controller;
    StreamSubscription<void>? localSub;
    Timer? timer;

    controller = StreamController<void>(
      onListen: () {
        localSub = _localMutations.stream.listen((_) {
          if (!controller.isClosed) {
            controller.add(null);
          }
        });
        if (interval > Duration.zero) {
          timer = Timer.periodic(interval, (_) {
            if (!controller.isClosed && !controller.isPaused && isSignedIn) {
              controller.add(null);
            }
          });
        }
      },
      onPause: () {
        localSub?.pause();
      },
      onResume: () {
        localSub?.resume();
      },
      onCancel: () async {
        timer?.cancel();
        timer = null;
        final sub = localSub;
        localSub = null;
        await sub?.cancel();
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      },
    );

    return controller.stream;
  }

  String _requireUserId() {
    final userId = client.auth.currentUser?.id;
    if (userId == null) {
      throw const SharedLedgerException(
        _authRequiredMessage,
        authRequired: true,
      );
    }
    return userId;
  }

  Future<T> _run<T>(Future<T> Function() action) async {
    _requireUserId();
    try {
      return await action();
    } on SharedLedgerException {
      rethrow;
    } on FormatException catch (e) {
      throw SharedLedgerException(e.message);
    } on PostgrestException catch (e) {
      throw _translatePostgrestError(e);
    } on AuthException catch (e) {
      final retryable =
          e is AuthRetryableFetchException ||
          e.message.toLowerCase().contains('network') ||
          e.message.toLowerCase().contains('socket');
      throw SharedLedgerException(
        friendlyAuthError(e),
        authRequired: !retryable,
      );
    } on SocketException {
      throw const SharedLedgerException(
        'Bağlantı kurulamadı. İnternet bağlantınızı kontrol edip tekrar deneyin.',
      );
    } on TimeoutException {
      throw const SharedLedgerException(
        'Sunucu yanıt vermedi. İnternetinizi kontrol edip tekrar deneyin.',
      );
    } catch (e) {
      final text = e.toString().toLowerCase();
      if (text.contains('socketexception') ||
          text.contains('clientexception') ||
          text.contains('failed host lookup') ||
          text.contains('connection closed')) {
        throw const SharedLedgerException(
          'Bağlantı kurulamadı. İnternet bağlantınızı kontrol edip tekrar deneyin.',
        );
      }
      throw const SharedLedgerException(
        'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
      );
    }
  }

  SharedLedgerException _translatePostgrestError(PostgrestException error) {
    final code = error.code;
    final message = error.message.trim();
    final lower = message.toLowerCase();

    if (code == 'PGRST202' ||
        code == '42883' ||
        code == '42P01' ||
        lower.contains('could not find the function') ||
        (lower.contains('relation') && lower.contains('does not exist')) ||
        (lower.contains('function') && lower.contains('does not exist'))) {
      return const SharedLedgerException(
        _schemaNotDeployedMessage,
        schemaNotDeployed: true,
      );
    }

    if (code == 'PGRST301' ||
        lower.contains('jwt expired') ||
        lower.contains('invalid jwt') ||
        lower.contains('not authenticated') ||
        lower.contains('giriş yap')) {
      return const SharedLedgerException(
        'Oturumunuz sona ermiş görünüyor. Hesabınıza tekrar giriş yapın.',
        authRequired: true,
      );
    }

    if (code == 'P0001') {
      return SharedLedgerException(
        message.isEmpty ? 'İşlem gerçekleştirilemedi.' : message,
      );
    }

    if (code == '23505') {
      return const SharedLedgerException(
        'Bu kayıt zaten mevcut. Ekranı yenileyip tekrar deneyin.',
      );
    }

    if (code == '22P02') {
      return const SharedLedgerException('Geçersiz kayıt kimliği gönderildi.');
    }

    if (code == '23503') {
      return const SharedLedgerException(
        'İlişkili kayıt bulunamadı. Ekranı yenileyip tekrar deneyin.',
      );
    }

    if (code == '42501') {
      return const SharedLedgerException('Bu işlem için yetkiniz yok.');
    }

    if (message.isNotEmpty) {
      return SharedLedgerException(message);
    }
    return const SharedLedgerException(
      'Sunucu işlemi tamamlanamadı. Lütfen tekrar deneyin.',
    );
  }

  Map<String, dynamic> _asMap(Object? raw, String rpcName) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    throw SharedLedgerException('Sunucudan beklenmeyen yanıt alındı ($rpcName).');
  }

  @override
  Future<EvdeyimOverview> fetchOverview() => _run(() async {
    final raw = await client.rpc('get_evdeyim_overview');
    return EvdeyimOverview.fromJson(_asMap(raw, 'get_evdeyim_overview'));
  });

  @override
  Future<SharedProfile> updateDisplayName(String displayName) => _run(() async {
    final trimmed = _validateDisplayName(displayName);
    final raw = await client.rpc(
      'ensure_shared_profile',
      params: {'p_display_name': trimmed},
    );
    final profile = SharedProfile.fromJson(
      _asMap(raw, 'ensure_shared_profile'),
    );
    _notifyChanged();
    return profile;
  });

  @override
  Future<SharedProfile> lookupUser(String identifier) => _run(() async {
    final trimmed = identifier.trim();
    if (trimmed.isEmpty) {
      throw const SharedLedgerException('Kullanıcı kodu veya e-posta girin.');
    }
    final raw = await client.rpc(
      'lookup_shared_user',
      params: {'p_identifier': trimmed},
    );
    return SharedProfile.fromJson(_asMap(raw, 'lookup_shared_user'));
  });

  @override
  Future<SharedGroup> createGroup({
    required String name,
    String description = '',
  }) => _run(() async {
    final trimmedName = _validateGroupName(name);
    final trimmedDesc = description.trim();
    final raw = await client.rpc(
      'create_shared_group',
      params: {'p_name': trimmedName, 'p_description': trimmedDesc},
    );
    final data = _asMap(raw, 'create_shared_group');
    if (data.containsKey('members') && data.containsKey('my_role')) {
      final group = SharedGroup.fromJson(data);
      _notifyChanged();
      return group;
    }
    final groupId = data['id'] as String?;
    if (groupId == null || groupId.isEmpty) {
      throw const SharedLedgerException('Grup oluşturuldu ancak kimlik okunamadı.');
    }
    final overview = await fetchOverview();
    final matched = overview.groupById(groupId);
    if (matched != null) {
      _notifyChanged();
      return matched;
    }
    final createdAt = DateTime.parse(data['created_at'] as String);
    final inviteCode = data['invite_code'] as String?;
    final inviteExpires = data['invite_expires_at'] as String?;
    final group = SharedGroup(
      id: groupId,
      name: data['name'] as String? ?? trimmedName,
      description: data['description'] as String? ?? trimmedDesc,
      createdBy: data['created_by'] as String? ?? overview.profile.userId,
      myRole: GroupRole.admin,
      createdAt: createdAt,
      activeInvite: inviteCode != null && inviteExpires != null
          ? GroupInvite(
              code: inviteCode,
              expiresAt: DateTime.parse(inviteExpires),
              useCount: 0,
            )
          : null,
      members: [
        GroupMember(
          userId: overview.profile.userId,
          displayName: overview.profile.displayName,
          userCode: overview.profile.userCode,
          role: GroupRole.admin,
          joinedAt: createdAt,
        ),
      ],
      expenses: const [],
    );
    _notifyChanged();
    return group;
  });

  @override
  Future<GroupInvite> rotateGroupInvite(
    String groupId, {
    int ttlHours = 168,
    int? maxUses,
  }) => _run(() async {
    _validateInviteConfig(ttlHours: ttlHours, maxUses: maxUses);
    final raw = await client.rpc(
      'rotate_group_invite',
      params: {
        'p_group_id': groupId,
        'p_ttl_hours': ttlHours,
        'p_max_uses': maxUses,
      },
    );
    final invite = GroupInvite.fromJson(_asMap(raw, 'rotate_group_invite'));
    _notifyChanged();
    return invite;
  });

  @override
  Future<void> revokeGroupInvite(String groupId) => _run(() async {
    await client.rpc('revoke_group_invite', params: {'p_group_id': groupId});
    _notifyChanged();
  });

  @override
  Future<({String groupId, String groupName, bool alreadyMember})>
  joinGroupByCode(String code) => _run(() async {
    final normalized = _normalizeInviteCode(code);
    if (normalized.isEmpty) {
      throw const SharedLedgerException('Geçerli bir davet kodu girin.');
    }
    final raw = await client.rpc(
      'join_group_by_code',
      params: {'p_code': code.trim()},
    );
    final data = _asMap(raw, 'join_group_by_code');
    final result = (
      groupId: data['group_id'] as String,
      groupName: data['group_name'] as String,
      alreadyMember: data['already_member'] as bool? ?? false,
    );
    _notifyChanged();
    return result;
  });

  @override
  Future<void> leaveGroup(String groupId) => _run(() async {
    await client.rpc('leave_shared_group', params: {'p_group_id': groupId});
    _notifyChanged();
  });

  @override
  Future<({String expenseId, int createdObligations})> createGroupExpense({
    required String groupId,
    required String title,
    required int totalCents,
    required String expenseDate,
    required String payerId,
    required SplitMode splitMode,
    required List<ExpenseShareInput> shares,
  }) => _run(() async {
    final trimmedTitle = _validateExpenseInput(
      title: title,
      totalCents: totalCents,
      expenseDate: expenseDate,
      shares: shares,
    );
    final raw = await client.rpc(
      'create_group_expense',
      params: {
        'p_group_id': groupId,
        'p_title': trimmedTitle,
        'p_total_cents': totalCents,
        'p_expense_date': expenseDate,
        'p_payer_id': payerId,
        'p_split_mode': splitMode.wireValue,
        'p_shares': shares.map((s) => s.toJson()).toList(),
      },
    );
    final data = _asMap(raw, 'create_group_expense');
    final result = (
      expenseId: data['expense_id'] as String,
      createdObligations: (data['created_obligations'] as num).toInt(),
    );
    _notifyChanged();
    return result;
  });

  @override
  Future<({String expenseId, int reapprovalCount})> updateGroupExpense({
    required String expenseId,
    required String title,
    required int totalCents,
    required String expenseDate,
    required String payerId,
    required SplitMode splitMode,
    required List<ExpenseShareInput> shares,
  }) => _run(() async {
    final trimmedTitle = _validateExpenseInput(
      title: title,
      totalCents: totalCents,
      expenseDate: expenseDate,
      shares: shares,
    );
    final raw = await client.rpc(
      'update_group_expense',
      params: {
        'p_expense_id': expenseId,
        'p_title': trimmedTitle,
        'p_total_cents': totalCents,
        'p_expense_date': expenseDate,
        'p_payer_id': payerId,
        'p_split_mode': splitMode.wireValue,
        'p_shares': shares.map((s) => s.toJson()).toList(),
      },
    );
    final data = _asMap(raw, 'update_group_expense');
    final result = (
      expenseId: data['expense_id'] as String,
      reapprovalCount: (data['reapproval_count'] as num).toInt(),
    );
    _notifyChanged();
    return result;
  });

  @override
  Future<String> createMutualDebt({
    required String counterpartyId,
    required int cents,
    required String description,
    required String dueDate,
    required bool creatorIsCreditor,
  }) => _run(() async {
    final trimmedDesc = _validateMutualInput(
      cents: cents,
      description: description,
      dueDate: dueDate,
    );
    final raw = await client.rpc(
      'create_mutual_debt',
      params: {
        'p_counterparty_id': counterpartyId,
        'p_cents': cents,
        'p_description': trimmedDesc,
        'p_due_date': dueDate,
        'p_creator_is_creditor': creatorIsCreditor,
      },
    );
    final data = _asMap(raw, 'create_mutual_debt');
    final obligationId = data['obligation_id'] as String;
    _notifyChanged();
    return obligationId;
  });

  @override
  Future<void> updateMutualDebt({
    required String obligationId,
    required int cents,
    required String description,
    required String dueDate,
  }) => _run(() async {
    final trimmedDesc = _validateMutualInput(
      cents: cents,
      description: description,
      dueDate: dueDate,
    );
    await client.rpc(
      'update_mutual_debt',
      params: {
        'p_obligation_id': obligationId,
        'p_cents': cents,
        'p_description': trimmedDesc,
        'p_due_date': dueDate,
      },
    );
    _notifyChanged();
  });

  @override
  Future<void> respondObligation({
    required String obligationId,
    required bool approve,
    String? reason,
  }) => _run(() async {
    await client.rpc(
      'respond_shared_obligation',
      params: {
        'p_obligation_id': obligationId,
        'p_approve': approve,
        'p_reason': _cleanOptional(reason),
      },
    );
    _notifyChanged();
  });

  @override
  Future<void> markObligationPaid({
    required String obligationId,
    String? note,
  }) => _run(() async {
    await client.rpc(
      'mark_obligation_paid',
      params: {'p_obligation_id': obligationId, 'p_note': _cleanOptional(note)},
    );
    _notifyChanged();
  });

  @override
  Future<void> confirmObligationPayment({
    required String obligationId,
    required bool confirm,
    String? reason,
  }) => _run(() async {
    await client.rpc(
      'confirm_obligation_payment',
      params: {
        'p_obligation_id': obligationId,
        'p_confirm': confirm,
        'p_reason': _cleanOptional(reason),
      },
    );
    _notifyChanged();
  });

  @override
  Future<void> cancelObligation(String obligationId) => _run(() async {
    await client.rpc(
      'cancel_shared_obligation',
      params: {'p_obligation_id': obligationId},
    );
    _notifyChanged();
  });
}

class InMemorySharedUser {
  final String userId;
  final String email;
  final String displayName;
  final String? userCode;

  const InMemorySharedUser({
    required this.userId,
    required this.email,
    required this.displayName,
    this.userCode,
  });
}

class InMemorySharedRepository implements SharedLedgerRepository {
  final DateTime Function() _now;
  final Map<String, _MemUser> _users = {};
  final Map<String, _MemGroup> _groups = {};
  final Map<String, _MemExpense> _expenses = {};
  final Map<String, _MemObligation> _obligations = {};
  final List<_MemEvent> _events = [];
  final Set<String> _usedUserCodes = {};
  final Set<String> _usedInviteCodes = {};
  final Map<String, int> _displayNameChangeCounts = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  String? _currentUserId;
  int _idSeq = 1;
  int _eventSeq = 1;
  int _codeSeed = 17;

  bool simulateSchemaNotDeployed;

  InMemorySharedRepository({
    List<InMemorySharedUser> users = const [],
    String? initialUserId,
    DateTime Function()? now,
    this.simulateSchemaNotDeployed = false,
  }) : _now = now ?? DateTime.now {
    for (final user in users) {
      registerUser(
        userId: user.userId,
        email: user.email,
        displayName: user.displayName,
        userCode: user.userCode,
      );
    }
    if (initialUserId != null) {
      switchUser(initialUserId);
    }
  }

  @override
  bool get isSignedIn => _currentUserId != null;

  @override
  String? get currentUserId => _currentUserId;

  @override
  Stream<void> watchChanges({Duration interval = const Duration(seconds: 8)}) =>
      _changes.stream;

  void _notifyChanged() {
    if (!_changes.isClosed) {
      _changes.add(null);
    }
  }

  void adminResetDisplayNameLimit([String? userId]) {
    if (userId == null) {
      _displayNameChangeCounts.clear();
    } else {
      _displayNameChangeCounts.remove(userId);
    }
  }

  SharedProfile registerUser({
    required String userId,
    required String email,
    required String displayName,
    String? userCode,
  }) {
    final trimmedId = userId.trim();
    if (trimmedId.isEmpty) {
      throw ArgumentError.value(userId, 'userId', 'Kullanıcı kimliği boş olamaz.');
    }
    final normalizedEmail = email.trim().toLowerCase();
    final trimmedName = _validateDisplayName(displayName);
    final code = (userCode?.trim().toUpperCase().isNotEmpty ?? false)
        ? userCode!.trim().toUpperCase()
        : _nextUserCode();
    if (!_usedUserCodes.add(code)) {
      throw StateError('Yinelenen kullanıcı kodu: $code');
    }
    final user = _MemUser(
      userId: trimmedId,
      email: normalizedEmail,
      displayName: trimmedName,
      userCode: code,
    );
    _users[trimmedId] = user;
    return user.toProfile();
  }

  void switchUser(String? userId) {
    if (userId == null) {
      _currentUserId = null;
      return;
    }
    if (!_users.containsKey(userId)) {
      throw ArgumentError.value(
        userId,
        'userId',
        'Kayıtlı olmayan simülasyon kullanıcısı.',
      );
    }
    _currentUserId = userId;
  }

  void signOut() => _currentUserId = null;

  SharedProfile profileOf(String userId) {
    final user = _users[userId];
    if (user == null) {
      throw StateError('Kullanıcı bulunamadı: $userId');
    }
    return user.toProfile();
  }

  String _requireActor() {
    if (simulateSchemaNotDeployed) {
      throw const SharedLedgerException(
        _schemaNotDeployedMessage,
        schemaNotDeployed: true,
      );
    }
    final me = _currentUserId;
    if (me == null || !_users.containsKey(me)) {
      throw const SharedLedgerException(
        _authRequiredMessage,
        authRequired: true,
      );
    }
    return me;
  }

  String _nextId(String prefix) => '$prefix-${_idSeq++}';

  String _nextUserCode() {
    while (true) {
      final candidate = 'PD-${_randomCode(6)}';
      if (!_usedUserCodes.contains(candidate)) return candidate;
    }
  }

  String _nextInviteCode() {
    while (true) {
      final raw = _randomCode(8);
      final formatted = '${raw.substring(0, 4)}-${raw.substring(4)}';
      if (_usedInviteCodes.add(raw)) return formatted;
    }
  }

  String _randomCode(int length) {
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      _codeSeed = (_codeSeed * 1103515245 + 12345) & 0x7fffffff;
      buffer.write(_codeAlphabet[_codeSeed % _codeAlphabet.length]);
    }
    return buffer.toString();
  }

  void _recordEvent({
    String? groupId,
    String? expenseId,
    String? obligationId,
    required String actorId,
    required String eventType,
    required String detail,
  }) {
    _events.add(
      _MemEvent(
        id: _eventSeq++,
        groupId: groupId,
        expenseId: expenseId,
        obligationId: obligationId,
        actorId: actorId,
        eventType: eventType,
        detail: detail,
        createdAt: _now().toUtc(),
      ),
    );
  }

  String _displayNameOf(String userId) =>
      _users[userId]?.displayName ?? 'Kullanıcı';

  _MemGroup _requireActiveGroup(String groupId) {
    final group = _groups[groupId];
    if (group == null || group.archived) {
      throw const SharedLedgerException('Grup bulunamadı.');
    }
    return group;
  }

  _MemMember _requireMember(_MemGroup group, String userId) {
    final member = group.members[userId];
    if (member == null) {
      throw const SharedLedgerException('Bu grubun üyesi değilsiniz.');
    }
    return member;
  }

  void _requireAdmin(_MemGroup group, String userId) {
    final member = _requireMember(group, userId);
    if (member.role != GroupRole.admin) {
      throw const SharedLedgerException(
        'Bu işlemi yalnızca grup yöneticisi yapabilir.',
      );
    }
  }

  SharedGroup _buildGroupSnapshot(_MemGroup group, String me) {
    final myMember = group.members[me]!;
    final members = group.members.values.toList()
      ..sort((a, b) {
        final cmp = a.joinedAt.compareTo(b.joinedAt);
        return cmp != 0 ? cmp : a.userId.compareTo(b.userId);
      });
    final expenses =
        _expenses.values.where((e) => e.groupId == group.id).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    GroupInvite? visibleInvite;
    if (myMember.role == GroupRole.admin) {
      for (var i = group.invites.length - 1; i >= 0; i--) {
        final invite = group.invites[i];
        if (invite.revokedAt == null) {
          visibleInvite = invite.toModel();
          break;
        }
      }
    }

    return SharedGroup(
      id: group.id,
      name: group.name,
      description: group.description,
      createdBy: group.createdBy,
      myRole: myMember.role,
      createdAt: group.createdAt,
      activeInvite: visibleInvite,
      members: List<GroupMember>.unmodifiable(
        members.map((m) {
          final user = _users[m.userId]!;
          return GroupMember(
            userId: user.userId,
            displayName: user.displayName,
            userCode: user.userCode,
            role: m.role,
            joinedAt: m.joinedAt,
          );
        }),
      ),
      expenses: List<GroupExpense>.unmodifiable(
        expenses.map(
          (e) => GroupExpense(
            id: e.id,
            groupId: e.groupId,
            title: e.title,
            totalCents: e.totalCents,
            expenseDate: e.expenseDate,
            payerId: e.payerId,
            payerName: _displayNameOf(e.payerId),
            payerShareCents: e.payerShareCents,
            splitMode: e.splitMode,
            version: e.version,
            createdBy: e.createdBy,
            createdAt: e.createdAt,
            updatedAt: e.updatedAt,
          ),
        ),
      ),
    );
  }

  SharedObligation _buildObligationSnapshot(_MemObligation ob) {
    final group = ob.groupId == null ? null : _groups[ob.groupId!];
    return SharedObligation(
      id: ob.id,
      groupId: ob.groupId,
      groupName: group?.name,
      expenseId: ob.expenseId,
      creditorId: ob.creditorId,
      creditorName: _displayNameOf(ob.creditorId),
      debtorId: ob.debtorId,
      debtorName: _displayNameOf(ob.debtorId),
      createdBy: ob.createdBy,
      approvalRequiredBy: ob.approvalRequiredBy,
      cents: ob.cents,
      previousCents: ob.previousCents,
      description: ob.description,
      dueDate: ob.dueDate,
      status: ob.status,
      disputeReason: ob.disputeReason,
      paymentNote: ob.paymentNote,
      version: ob.version,
      createdAt: ob.createdAt,
      updatedAt: ob.updatedAt,
      approvedAt: ob.approvedAt,
      paymentMarkedAt: ob.paymentMarkedAt,
      settledAt: ob.settledAt,
    );
  }

  @override
  Future<EvdeyimOverview> fetchOverview() async {
    final me = _requireActor();
    final profile = _users[me]!.toProfile();

    final myGroups =
        _groups.values
            .where((g) => !g.archived && g.members.containsKey(me))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final myGroupIds = myGroups.map((g) => g.id).toSet();

    final visibleObligations =
        _obligations.values.where((o) {
          if (o.groupId != null) {
            return myGroupIds.contains(o.groupId) ||
                o.creditorId == me ||
                o.debtorId == me;
          }
          return o.creditorId == me || o.debtorId == me;
        }).toList()..sort((a, b) {
          final cmp = b.updatedAt.compareTo(a.updatedAt);
          return cmp != 0 ? cmp : b.id.compareTo(a.id);
        });

    final visibleEvents =
        _events.where((e) {
          if (e.groupId != null) return myGroupIds.contains(e.groupId);
          if (e.obligationId != null) {
            final ob = _obligations[e.obligationId!];
            return ob != null && (ob.creditorId == me || ob.debtorId == me);
          }
          return e.actorId == me;
        }).toList()..sort((a, b) => b.id.compareTo(a.id));

    return EvdeyimOverview(
      profile: profile,
      groups: List<SharedGroup>.unmodifiable(
        myGroups.map((g) => _buildGroupSnapshot(g, me)),
      ),
      obligations: List<SharedObligation>.unmodifiable(
        visibleObligations.map(_buildObligationSnapshot),
      ),
      events: List<SharedEvent>.unmodifiable(
        visibleEvents
            .take(100)
            .map(
              (e) => SharedEvent(
                id: e.id,
                groupId: e.groupId,
                expenseId: e.expenseId,
                obligationId: e.obligationId,
                actorId: e.actorId,
                actorName: _displayNameOf(e.actorId),
                eventType: e.eventType,
                detail: e.detail,
                createdAt: e.createdAt,
              ),
            ),
      ),
    );
  }

  @override
  Future<SharedProfile> updateDisplayName(String displayName) async {
    final me = _requireActor();
    final trimmed = _validateDisplayName(displayName);
    final user = _users[me]!;
    if (trimmed != user.displayName) {
      final used = _displayNameChangeCounts[me] ?? 0;
      if (used >= _maxDisplayNameChanges) {
        throw const SharedLedgerException(_displayNameLimitReachedMessage);
      }
      _displayNameChangeCounts[me] = used + 1;
      user.displayName = trimmed;
      _notifyChanged();
    }
    return user.toProfile();
  }

  @override
  Future<SharedProfile> lookupUser(String identifier) async {
    final me = _requireActor();
    final trimmed = identifier.trim();
    if (trimmed.isEmpty) {
      throw const SharedLedgerException('Kullanıcı kodu veya e-posta girin.');
    }
    final upperCode = trimmed.toUpperCase().replaceAll(' ', '');
    final lowerEmail = trimmed.toLowerCase();

    _MemUser? found;
    for (final user in _users.values) {
      if (user.userCode.toUpperCase() == upperCode ||
          user.email == lowerEmail) {
        found = user;
        break;
      }
    }
    if (found == null) {
      throw const SharedLedgerException(
        'Bu kullanıcı kodu veya e-posta ile kayıtlı hesap bulunamadı.',
      );
    }
    if (found.userId == me) {
      throw const SharedLedgerException(
        'Kendinizi karşı taraf olarak seçemezsiniz.',
      );
    }
    return found.toProfile();
  }

  @override
  Future<SharedGroup> createGroup({
    required String name,
    String description = '',
  }) async {
    final me = _requireActor();
    final trimmedName = _validateGroupName(name);
    final trimmedDesc = description.trim();
    final now = _now().toUtc();
    final groupId = _nextId('grp');

    final invite = _MemInvite(
      id: _nextId('inv'),
      groupId: groupId,
      code: _nextInviteCode(),
      createdBy: me,
      expiresAt: now.add(const Duration(hours: 168)),
      maxUses: null,
      createdAt: now,
    );

    final group = _MemGroup(
      id: groupId,
      name: trimmedName,
      description: trimmedDesc,
      createdBy: me,
      createdAt: now,
      members: {
        me: _MemMember(userId: me, role: GroupRole.admin, joinedAt: now),
      },
      invites: [invite],
    );
    _groups[groupId] = group;
    _recordEvent(
      groupId: groupId,
      actorId: me,
      eventType: 'group_created',
      detail: trimmedName,
    );
    _notifyChanged();
    return _buildGroupSnapshot(group, me);
  }

  @override
  Future<GroupInvite> rotateGroupInvite(
    String groupId, {
    int ttlHours = 168,
    int? maxUses,
  }) async {
    final me = _requireActor();
    _validateInviteConfig(ttlHours: ttlHours, maxUses: maxUses);
    final group = _requireActiveGroup(groupId);
    _requireAdmin(group, me);

    final now = _now().toUtc();
    for (final invite in group.invites) {
      invite.revokedAt ??= now;
    }

    final created = _MemInvite(
      id: _nextId('inv'),
      groupId: group.id,
      code: _nextInviteCode(),
      createdBy: me,
      expiresAt: now.add(Duration(hours: ttlHours)),
      maxUses: maxUses,
      createdAt: now,
    );
    group.invites.add(created);
    _recordEvent(
      groupId: group.id,
      actorId: me,
      eventType: 'invite_rotated',
      detail: 'Yeni davet kodu oluşturuldu.',
    );
    _notifyChanged();
    return created.toModel();
  }

  @override
  Future<void> revokeGroupInvite(String groupId) async {
    final me = _requireActor();
    final group = _requireActiveGroup(groupId);
    _requireAdmin(group, me);

    final now = _now().toUtc();
    for (final invite in group.invites) {
      invite.revokedAt ??= now;
    }
    _recordEvent(
      groupId: group.id,
      actorId: me,
      eventType: 'invite_revoked',
      detail: 'Aktif davet kodu iptal edildi.',
    );
    _notifyChanged();
  }

  @override
  Future<({String groupId, String groupName, bool alreadyMember})>
  joinGroupByCode(String code) async {
    final me = _requireActor();
    final normalized = _normalizeInviteCode(code);
    if (normalized.isEmpty) {
      throw const SharedLedgerException('Geçerli bir davet kodu girin.');
    }

    _MemGroup? matchedGroup;
    _MemInvite? matchedInvite;
    for (final group in _groups.values) {
      for (final invite in group.invites) {
        if (_normalizeInviteCode(invite.code) == normalized) {
          matchedGroup = group;
          matchedInvite = invite;
          break;
        }
      }
      if (matchedInvite != null) break;
    }

    if (matchedGroup == null || matchedInvite == null) {
      throw const SharedLedgerException('Davet kodu geçersiz veya iptal edilmiş.');
    }
    if (matchedGroup.archived || matchedInvite.revokedAt != null) {
      throw const SharedLedgerException('Bu davet kodu iptal edilmiş.');
    }
    final now = _now().toUtc();
    if (!matchedInvite.expiresAt.isAfter(now)) {
      throw const SharedLedgerException('Bu davet kodunun süresi dolmuş.');
    }
    if (matchedInvite.maxUses != null &&
        matchedInvite.useCount >= matchedInvite.maxUses!) {
      throw const SharedLedgerException(
        'Bu davet kodunun kullanım limiti dolmuş.',
      );
    }

    if (matchedGroup.members.containsKey(me)) {
      return (
        groupId: matchedGroup.id,
        groupName: matchedGroup.name,
        alreadyMember: true,
      );
    }

    matchedGroup.members[me] = _MemMember(
      userId: me,
      role: GroupRole.member,
      joinedAt: now,
    );
    matchedInvite.useCount++;
    _recordEvent(
      groupId: matchedGroup.id,
      actorId: me,
      eventType: 'member_joined',
      detail: '${_displayNameOf(me)} gruba katıldı.',
    );
    _notifyChanged();
    return (
      groupId: matchedGroup.id,
      groupName: matchedGroup.name,
      alreadyMember: false,
    );
  }

  @override
  Future<void> leaveGroup(String groupId) async {
    final me = _requireActor();
    final group = _requireActiveGroup(groupId);
    final leavingMember = _requireMember(group, me);

    final hasUnresolved = _obligations.values.any(
      (o) =>
          o.groupId == group.id &&
          (o.creditorId == me || o.debtorId == me) &&
          (o.status == ObligationStatus.pendingApproval ||
              o.status == ObligationStatus.active ||
              o.status == ObligationStatus.disputed ||
              o.status == ObligationStatus.paymentPending),
    );
    if (hasUnresolved) {
      throw const SharedLedgerException(
        'Bu grupta açık veya onay bekleyen borcunuz varken gruptan ayrılamazsınız.',
      );
    }

    group.members.remove(me);
    final now = _now().toUtc();
    if (group.members.isEmpty) {
      group.archived = true;
      for (final invite in group.invites) {
        invite.revokedAt ??= now;
      }
    } else if (leavingMember.role == GroupRole.admin &&
        !group.members.values.any((m) => m.role == GroupRole.admin)) {
      final remaining = group.members.values.toList()
        ..sort((a, b) {
          final cmp = a.joinedAt.compareTo(b.joinedAt);
          return cmp != 0 ? cmp : a.userId.compareTo(b.userId);
        });
      remaining.first.role = GroupRole.admin;
    }

    _recordEvent(
      groupId: group.id,
      actorId: me,
      eventType: 'member_left',
      detail: '${_displayNameOf(me)} gruptan ayrıldı.',
    );
    _notifyChanged();
  }

  @override
  Future<({String expenseId, int createdObligations})> createGroupExpense({
    required String groupId,
    required String title,
    required int totalCents,
    required String expenseDate,
    required String payerId,
    required SplitMode splitMode,
    required List<ExpenseShareInput> shares,
  }) async {
    final me = _requireActor();
    final group = _requireActiveGroup(groupId);
    _requireMember(group, me);

    final trimmedTitle = _validateExpenseInput(
      title: title,
      totalCents: totalCents,
      expenseDate: expenseDate,
      shares: shares,
    );
    if (!group.members.containsKey(payerId)) {
      throw const SharedLedgerException('Ödeyen kişi bu grubun üyesi olmalı.');
    }
    for (final share in shares) {
      if (!group.members.containsKey(share.userId)) {
        throw const SharedLedgerException(
          'Paylaşım listesindeki herkes bu grubun üyesi olmalı.',
        );
      }
    }

    final now = _now().toUtc();
    var payerShareCents = 0;
    for (final share in shares) {
      if (share.userId == payerId) {
        payerShareCents = share.cents;
        break;
      }
    }

    final expenseId = _nextId('exp');
    final expense = _MemExpense(
      id: expenseId,
      groupId: group.id,
      title: trimmedTitle,
      totalCents: totalCents,
      expenseDate: expenseDate,
      payerId: payerId,
      payerShareCents: payerShareCents,
      splitMode: splitMode,
      version: 1,
      createdBy: me,
      createdAt: now,
      updatedAt: now,
    );
    _expenses[expenseId] = expense;

    var createdObligations = 0;
    for (final share in shares) {
      if (share.userId == payerId) continue;
      final obId = _nextId('obl');
      _obligations[obId] = _MemObligation(
        id: obId,
        groupId: group.id,
        expenseId: expenseId,
        creditorId: payerId,
        debtorId: share.userId,
        createdBy: me,
        approvalRequiredBy: share.userId,
        cents: share.cents,
        description: trimmedTitle,
        dueDate: expenseDate,
        status: ObligationStatus.pendingApproval,
        version: 1,
        createdAt: now,
        updatedAt: now,
      );
      createdObligations++;
    }

    _recordEvent(
      groupId: group.id,
      expenseId: expenseId,
      actorId: me,
      eventType: 'expense_created',
      detail: '$trimmedTitle · ${money(totalCents)}',
    );
    _notifyChanged();
    return (expenseId: expenseId, createdObligations: createdObligations);
  }

  @override
  Future<({String expenseId, int reapprovalCount})> updateGroupExpense({
    required String expenseId,
    required String title,
    required int totalCents,
    required String expenseDate,
    required String payerId,
    required SplitMode splitMode,
    required List<ExpenseShareInput> shares,
  }) async {
    final me = _requireActor();
    final expense = _expenses[expenseId];
    if (expense == null) {
      throw const SharedLedgerException('Harcama bulunamadı.');
    }
    final group = _requireActiveGroup(expense.groupId);
    final member = _requireMember(group, me);
    final canEdit =
        expense.createdBy == me ||
        expense.payerId == me ||
        member.role == GroupRole.admin;
    if (!canEdit) {
      throw const SharedLedgerException(
        'Bu harcamayı yalnızca ekleyen, ödeyen veya grup yöneticisi düzenleyebilir.',
      );
    }

    final trimmedTitle = _validateExpenseInput(
      title: title,
      totalCents: totalCents,
      expenseDate: expenseDate,
      shares: shares,
    );
    if (!group.members.containsKey(payerId)) {
      throw const SharedLedgerException('Ödeyen kişi bu grubun üyesi olmalı.');
    }
    for (final share in shares) {
      if (!group.members.containsKey(share.userId)) {
        throw const SharedLedgerException(
          'Paylaşım listesindeki herkes bu grubun üyesi olmalı.',
        );
      }
    }

    var newPayerShareCents = 0;
    final newDebtorShares = <String, int>{};
    for (final share in shares) {
      if (share.userId == payerId) {
        newPayerShareCents = share.cents;
      } else {
        newDebtorShares[share.userId] = share.cents;
      }
    }

    final existingByDebtor = <String, _MemObligation>{};
    for (final ob in _obligations.values) {
      if (ob.expenseId == expense.id) {
        existingByDebtor[ob.debtorId] = ob;
      }
    }

    // Validate settled protection before applying any mutation.
    for (final old in existingByDebtor.values) {
      if (old.status != ObligationStatus.settled) continue;
      final nextCents = newDebtorShares[old.debtorId];
      if (nextCents == null) {
        throw const SharedLedgerException(
          'Ödenmiş bir pay harcamadan çıkarılamaz.',
        );
      }
      if (nextCents != old.cents) {
        throw const SharedLedgerException(
          'Ödenmiş bir payın tutarı değiştirilemez.',
        );
      }
      if (old.creditorId != payerId) {
        throw const SharedLedgerException(
          'Ödenmiş pay varken ödeyen kişi değiştirilemez.',
        );
      }
    }

    final now = _now().toUtc();
    final titleChanged = trimmedTitle != expense.title;
    final dateChanged = expenseDate != expense.expenseDate;
    var reapprovalCount = 0;

    // Handle removed participants.
    for (final entry in existingByDebtor.entries) {
      final debtorId = entry.key;
      final old = entry.value;
      if (newDebtorShares.containsKey(debtorId)) continue;
      if (old.status != ObligationStatus.cancelled) {
        old.status = ObligationStatus.cancelled;
        old.paymentMarkedAt = null;
        old.paymentNote = null;
        old.updatedAt = now;
      }
    }

    // Handle existing & newly added participants.
    for (final entry in newDebtorShares.entries) {
      final debtorId = entry.key;
      final newCents = entry.value;
      final old = existingByDebtor[debtorId];

      if (old == null) {
        final obId = _nextId('obl');
        _obligations[obId] = _MemObligation(
          id: obId,
          groupId: group.id,
          expenseId: expense.id,
          creditorId: payerId,
          debtorId: debtorId,
          createdBy: me,
          approvalRequiredBy: debtorId,
          cents: newCents,
          description: trimmedTitle,
          dueDate: expenseDate,
          status: ObligationStatus.pendingApproval,
          version: 1,
          createdAt: now,
          updatedAt: now,
        );
        reapprovalCount++;
        continue;
      }

      if (old.status == ObligationStatus.settled) {
        continue;
      }

      if (old.status == ObligationStatus.cancelled) {
        old.creditorId = payerId;
        old.createdBy = me;
        old.cents = newCents;
        old.previousCents = null;
        old.description = trimmedTitle;
        old.dueDate = expenseDate;
        old.status = ObligationStatus.pendingApproval;
        old.approvalRequiredBy = debtorId;
        old.disputeReason = null;
        old.paymentNote = null;
        old.approvedAt = null;
        old.paymentMarkedAt = null;
        old.settledAt = null;
        old.version++;
        old.updatedAt = now;
        reapprovalCount++;
        continue;
      }

      final changed =
          old.cents != newCents ||
          old.creditorId != payerId ||
          titleChanged ||
          dateChanged;
      if (changed) {
        old.previousCents = old.cents;
        old.cents = newCents;
        old.creditorId = payerId;
        old.description = trimmedTitle;
        old.dueDate = expenseDate;
        old.status = ObligationStatus.pendingApproval;
        old.approvalRequiredBy = debtorId;
        old.disputeReason = null;
        old.paymentNote = null;
        old.approvedAt = null;
        old.paymentMarkedAt = null;
        old.version++;
        old.updatedAt = now;
        reapprovalCount++;
      }
    }

    expense.title = trimmedTitle;
    expense.totalCents = totalCents;
    expense.expenseDate = expenseDate;
    expense.payerId = payerId;
    expense.payerShareCents = newPayerShareCents;
    expense.splitMode = splitMode;
    expense.version++;
    expense.updatedAt = now;

    _recordEvent(
      groupId: group.id,
      expenseId: expense.id,
      actorId: me,
      eventType: 'expense_updated',
      detail: '$trimmedTitle (v${expense.version}) · ${money(totalCents)}',
    );
    _notifyChanged();
    return (expenseId: expense.id, reapprovalCount: reapprovalCount);
  }

  @override
  Future<String> createMutualDebt({
    required String counterpartyId,
    required int cents,
    required String description,
    required String dueDate,
    required bool creatorIsCreditor,
  }) async {
    final me = _requireActor();
    if (!_users.containsKey(counterpartyId)) {
      throw const SharedLedgerException('Karşı taraf kullanıcı bulunamadı.');
    }
    if (counterpartyId == me) {
      throw const SharedLedgerException(
        'Kendinizle karşılıklı borç oluşturamazsınız.',
      );
    }
    final trimmedDesc = _validateMutualInput(
      cents: cents,
      description: description,
      dueDate: dueDate,
    );

    final now = _now().toUtc();
    final obId = _nextId('obl');
    _obligations[obId] = _MemObligation(
      id: obId,
      creditorId: creatorIsCreditor ? me : counterpartyId,
      debtorId: creatorIsCreditor ? counterpartyId : me,
      createdBy: me,
      approvalRequiredBy: counterpartyId,
      cents: cents,
      description: trimmedDesc,
      dueDate: dueDate,
      status: ObligationStatus.pendingApproval,
      version: 1,
      createdAt: now,
      updatedAt: now,
    );

    _recordEvent(
      obligationId: obId,
      actorId: me,
      eventType: 'mutual_debt_created',
      detail: '$trimmedDesc · ${money(cents)}',
    );
    _notifyChanged();
    return obId;
  }

  @override
  Future<void> updateMutualDebt({
    required String obligationId,
    required int cents,
    required String description,
    required String dueDate,
  }) async {
    final me = _requireActor();
    final ob = _obligations[obligationId];
    if (ob == null) {
      throw const SharedLedgerException('Borç kaydı bulunamadı.');
    }
    if (ob.groupId != null || ob.expenseId != null) {
      throw const SharedLedgerException(
        'Grup harcaması payları yalnızca harcama düzenleme üzerinden güncellenebilir.',
      );
    }
    if (ob.creditorId != me && ob.debtorId != me) {
      throw const SharedLedgerException('Bu borç kaydını düzenleme yetkiniz yok.');
    }
    if (ob.status == ObligationStatus.settled ||
        ob.status == ObligationStatus.cancelled) {
      throw const SharedLedgerException(
        'Ödenmiş veya iptal edilmiş borç düzenlenemez.',
      );
    }
    final trimmedDesc = _validateMutualInput(
      cents: cents,
      description: description,
      dueDate: dueDate,
    );

    final now = _now().toUtc();
    final counterparty = ob.creditorId == me ? ob.debtorId : ob.creditorId;
    ob.previousCents = ob.cents;
    ob.cents = cents;
    ob.description = trimmedDesc;
    ob.dueDate = dueDate;
    ob.status = ObligationStatus.pendingApproval;
    ob.approvalRequiredBy = counterparty;
    ob.disputeReason = null;
    ob.paymentNote = null;
    ob.approvedAt = null;
    ob.paymentMarkedAt = null;
    ob.version++;
    ob.updatedAt = now;

    _recordEvent(
      obligationId: ob.id,
      actorId: me,
      eventType: 'mutual_debt_updated',
      detail: '$trimmedDesc (v${ob.version}) · ${money(cents)}',
    );
    _notifyChanged();
  }

  @override
  Future<void> respondObligation({
    required String obligationId,
    required bool approve,
    String? reason,
  }) async {
    final me = _requireActor();
    final ob = _obligations[obligationId];
    if (ob == null) {
      throw const SharedLedgerException('Borç kaydı bulunamadı.');
    }
    if (ob.approvalRequiredBy != me) {
      throw const SharedLedgerException('Bu borç için onay yetkisi sizde değil.');
    }
    if (ob.status != ObligationStatus.pendingApproval) {
      throw const SharedLedgerException(
        'Bu borç şu anda onay bekleyen durumda değil.',
      );
    }

    final now = _now().toUtc();
    if (approve) {
      ob.status = ObligationStatus.active;
      ob.approvedAt = now;
      ob.previousCents = null;
      ob.disputeReason = null;
      ob.updatedAt = now;
      _recordEvent(
        groupId: ob.groupId,
        expenseId: ob.expenseId,
        obligationId: ob.id,
        actorId: me,
        eventType: 'obligation_approved',
        detail: '${ob.description} onaylandı.',
      );
    } else {
      final cleanedReason = _cleanOptional(reason);
      ob.status = ObligationStatus.disputed;
      ob.disputeReason = cleanedReason;
      ob.updatedAt = now;
      _recordEvent(
        groupId: ob.groupId,
        expenseId: ob.expenseId,
        obligationId: ob.id,
        actorId: me,
        eventType: 'obligation_disputed',
        detail: cleanedReason == null
            ? '${ob.description} kaydına itiraz edildi.'
            : '${ob.description} kaydına itiraz edildi: $cleanedReason',
      );
    }
    _notifyChanged();
  }

  @override
  Future<void> markObligationPaid({
    required String obligationId,
    String? note,
  }) async {
    final me = _requireActor();
    final ob = _obligations[obligationId];
    if (ob == null) {
      throw const SharedLedgerException('Borç kaydı bulunamadı.');
    }
    if (ob.debtorId != me) {
      throw const SharedLedgerException(
        'Ödeme bildirimini yalnızca borçlu yapabilir.',
      );
    }
    if (ob.status != ObligationStatus.active) {
      throw const SharedLedgerException(
        'Yalnızca aktif borçlar için ödeme bildirilebilir.',
      );
    }

    final now = _now().toUtc();
    final cleanedNote = _cleanOptional(note);
    ob.status = ObligationStatus.paymentPending;
    ob.paymentNote = cleanedNote;
    ob.paymentMarkedAt = now;
    ob.updatedAt = now;

    _recordEvent(
      groupId: ob.groupId,
      expenseId: ob.expenseId,
      obligationId: ob.id,
      actorId: me,
      eventType: 'payment_marked',
      detail: cleanedNote == null
          ? '${ob.description} için ödeme bildirildi.'
          : '${ob.description} için ödeme bildirildi: $cleanedNote',
    );
    _notifyChanged();
  }

  @override
  Future<void> confirmObligationPayment({
    required String obligationId,
    required bool confirm,
    String? reason,
  }) async {
    final me = _requireActor();
    final ob = _obligations[obligationId];
    if (ob == null) {
      throw const SharedLedgerException('Borç kaydı bulunamadı.');
    }
    if (ob.creditorId != me) {
      throw const SharedLedgerException(
        'Ödemeyi yalnızca alacaklı onaylayabilir.',
      );
    }
    if (ob.status != ObligationStatus.paymentPending) {
      throw const SharedLedgerException(
        'Bu borç için bekleyen bir ödeme bildirimi yok.',
      );
    }

    final now = _now().toUtc();
    if (confirm) {
      ob.status = ObligationStatus.settled;
      ob.settledAt = now;
      ob.disputeReason = null;
      ob.updatedAt = now;
      _recordEvent(
        groupId: ob.groupId,
        expenseId: ob.expenseId,
        obligationId: ob.id,
        actorId: me,
        eventType: 'payment_confirmed',
        detail: '${ob.description} ödemesi teslim alındı.',
      );
    } else {
      final cleanedReason = _cleanOptional(reason);
      ob.status = ObligationStatus.active;
      ob.paymentMarkedAt = null;
      ob.disputeReason = cleanedReason;
      ob.updatedAt = now;
      _recordEvent(
        groupId: ob.groupId,
        expenseId: ob.expenseId,
        obligationId: ob.id,
        actorId: me,
        eventType: 'payment_rejected',
        detail: cleanedReason == null
            ? '${ob.description} ödemesi onaylanmadı.'
            : '${ob.description} ödemesi onaylanmadı: $cleanedReason',
      );
    }
    _notifyChanged();
  }

  @override
  Future<void> cancelObligation(String obligationId) async {
    final me = _requireActor();
    final ob = _obligations[obligationId];
    if (ob == null) {
      throw const SharedLedgerException('Borç kaydı bulunamadı.');
    }
    if (ob.createdBy != me) {
      throw const SharedLedgerException(
        'Bu talebi yalnızca oluşturan kişi iptal edebilir.',
      );
    }
    if (ob.status != ObligationStatus.pendingApproval &&
        ob.status != ObligationStatus.disputed) {
      throw const SharedLedgerException(
        'Onaylanmış veya ödenmiş borç iptal edilemez.',
      );
    }

    ob.status = ObligationStatus.cancelled;
    ob.updatedAt = _now().toUtc();
    _recordEvent(
      groupId: ob.groupId,
      expenseId: ob.expenseId,
      obligationId: ob.id,
      actorId: me,
      eventType: 'obligation_cancelled',
      detail: '${ob.description} talebi iptal edildi.',
    );
    _notifyChanged();
  }
}

class _MemUser {
  final String userId;
  final String email;
  String displayName;
  final String userCode;

  _MemUser({
    required this.userId,
    required this.email,
    required this.displayName,
    required this.userCode,
  });

  SharedProfile toProfile() => SharedProfile(
    userId: userId,
    displayName: displayName,
    userCode: userCode,
  );
}

class _MemMember {
  final String userId;
  GroupRole role;
  final DateTime joinedAt;

  _MemMember({
    required this.userId,
    required this.role,
    required this.joinedAt,
  });
}

class _MemInvite {
  final String id;
  final String groupId;
  final String code;
  final String createdBy;
  final DateTime expiresAt;
  final int? maxUses;
  int useCount = 0;
  DateTime? revokedAt;
  final DateTime createdAt;

  _MemInvite({
    required this.id,
    required this.groupId,
    required this.code,
    required this.createdBy,
    required this.expiresAt,
    required this.maxUses,
    required this.createdAt,
  });

  GroupInvite toModel() => GroupInvite(
    code: code,
    expiresAt: expiresAt,
    useCount: useCount,
    maxUses: maxUses,
  );
}

class _MemGroup {
  final String id;
  final String name;
  final String description;
  final String createdBy;
  bool archived = false;
  final DateTime createdAt;
  final Map<String, _MemMember> members;
  final List<_MemInvite> invites;

  _MemGroup({
    required this.id,
    required this.name,
    required this.description,
    required this.createdBy,
    required this.createdAt,
    required this.members,
    required this.invites,
  });
}

class _MemExpense {
  final String id;
  final String groupId;
  String title;
  int totalCents;
  String expenseDate;
  String payerId;
  int payerShareCents;
  SplitMode splitMode;
  int version;
  final String createdBy;
  final DateTime createdAt;
  DateTime updatedAt;

  _MemExpense({
    required this.id,
    required this.groupId,
    required this.title,
    required this.totalCents,
    required this.expenseDate,
    required this.payerId,
    required this.payerShareCents,
    required this.splitMode,
    required this.version,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });
}

class _MemObligation {
  final String id;
  final String? groupId;
  final String? expenseId;
  String creditorId;
  final String debtorId;
  String createdBy;
  String approvalRequiredBy;
  int cents;
  int? previousCents;
  String description;
  String dueDate;
  ObligationStatus status;
  String? disputeReason;
  String? paymentNote;
  int version;
  final DateTime createdAt;
  DateTime updatedAt;
  DateTime? approvedAt;
  DateTime? paymentMarkedAt;
  DateTime? settledAt;

  _MemObligation({
    required this.id,
    this.groupId,
    this.expenseId,
    required this.creditorId,
    required this.debtorId,
    required this.createdBy,
    required this.approvalRequiredBy,
    required this.cents,
    required this.description,
    required this.dueDate,
    required this.status,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
  });
}

class _MemEvent {
  final int id;
  final String? groupId;
  final String? expenseId;
  final String? obligationId;
  final String actorId;
  final String eventType;
  final String detail;
  final DateTime createdAt;

  const _MemEvent({
    required this.id,
    this.groupId,
    this.expenseId,
    this.obligationId,
    required this.actorId,
    required this.eventType,
    required this.detail,
    required this.createdAt,
  });
}

String _validateDisplayName(String displayName) {
  final trimmed = displayName.trim();
  if (trimmed.isEmpty) {
    throw const SharedLedgerException('Görünen ad boş olamaz.');
  }
  if (trimmed.length > 80) {
    throw const SharedLedgerException('Görünen ad en fazla 80 karakter olabilir.');
  }
  return trimmed;
}

String _validateGroupName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) {
    throw const SharedLedgerException('Grup adı boş olamaz.');
  }
  if (trimmed.length > 80) {
    throw const SharedLedgerException('Grup adı en fazla 80 karakter olabilir.');
  }
  return trimmed;
}

void _validateInviteConfig({required int ttlHours, required int? maxUses}) {
  if (ttlHours < 1 || ttlHours > 720) {
    throw const SharedLedgerException(
      'Davet süresi 1 ile 720 saat arasında olmalı.',
    );
  }
  if (maxUses != null && maxUses <= 0) {
    throw const SharedLedgerException(
      'Maksimum kullanım sayısı sıfırdan büyük olmalı.',
    );
  }
}

String _validateExpenseInput({
  required String title,
  required int totalCents,
  required String expenseDate,
  required List<ExpenseShareInput> shares,
}) {
  final trimmedTitle = title.trim();
  if (trimmedTitle.isEmpty) {
    throw const SharedLedgerException('Harcama başlığı boş olamaz.');
  }
  try {
    parseDate(expenseDate);
    SplitCalculator.validateCustomShares(
      totalCents: totalCents,
      shares: shares,
    );
  } on FormatException catch (e) {
    throw SharedLedgerException(e.message);
  }
  return trimmedTitle;
}

String _validateMutualInput({
  required int cents,
  required String description,
  required String dueDate,
}) {
  if (cents <= 0 || cents > _maxSharedCents) {
    throw const SharedLedgerException(
      'Tutar sıfırdan büyük ve desteklenen aralıkta olmalı.',
    );
  }
  final trimmedDesc = description.trim();
  if (trimmedDesc.isEmpty) {
    throw const SharedLedgerException('Açıklama boş olamaz.');
  }
  try {
    parseDate(dueDate);
  } on FormatException catch (e) {
    throw SharedLedgerException(e.message);
  }
  return trimmedDesc;
}

String? _cleanOptional(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

String _normalizeInviteCode(String code) =>
    code.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
