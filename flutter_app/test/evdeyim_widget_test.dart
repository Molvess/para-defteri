import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:para_defteri_flutter/app.dart';
import 'package:para_defteri_flutter/evdeyim_dialogs.dart';
import 'package:para_defteri_flutter/evdeyim_group_page.dart';
import 'package:para_defteri_flutter/evdeyim_page.dart';
import 'package:para_defteri_flutter/ledger.dart';
import 'package:para_defteri_flutter/shared_models.dart';
import 'package:para_defteri_flutter/shared_repository.dart';
import 'package:para_defteri_flutter/store.dart';

class _PinnedUserRepository implements SharedLedgerRepository {
  final InMemorySharedRepository backing;
  final String fixedUserId;

  const _PinnedUserRepository(this.backing, this.fixedUserId);

  Future<T> _asPinned<T>(Future<T> Function() work) async {
    final prev = backing.currentUserId;
    backing.switchUser(fixedUserId);
    try {
      return await work();
    } finally {
      backing.switchUser(prev);
    }
  }

  @override
  bool get isSignedIn => true;

  @override
  String? get currentUserId => fixedUserId;

  @override
  Stream<void> watchChanges({Duration interval = const Duration(seconds: 8)}) =>
      backing.watchChanges(interval: interval);

  @override
  Future<EvdeyimOverview> fetchOverview() => _asPinned(backing.fetchOverview);

  @override
  Future<SharedProfile> updateDisplayName(String displayName) =>
      _asPinned(() => backing.updateDisplayName(displayName));

  @override
  Future<SharedProfile> lookupUser(String identifier) =>
      _asPinned(() => backing.lookupUser(identifier));

  @override
  Future<SharedGroup> createGroup({
    required String name,
    String description = '',
  }) => _asPinned(
    () => backing.createGroup(name: name, description: description),
  );

  @override
  Future<GroupInvite> rotateGroupInvite(
    String groupId, {
    int ttlHours = 168,
    int? maxUses,
  }) => _asPinned(
    () => backing.rotateGroupInvite(
      groupId,
      ttlHours: ttlHours,
      maxUses: maxUses,
    ),
  );

  @override
  Future<void> revokeGroupInvite(String groupId) =>
      _asPinned(() => backing.revokeGroupInvite(groupId));

  @override
  Future<({String groupId, String groupName, bool alreadyMember})>
  joinGroupByCode(String code) => _asPinned(() => backing.joinGroupByCode(code));

  @override
  Future<void> leaveGroup(String groupId) =>
      _asPinned(() => backing.leaveGroup(groupId));

  @override
  Future<({String expenseId, int createdObligations})> createGroupExpense({
    required String groupId,
    required String title,
    required int totalCents,
    required String expenseDate,
    required String payerId,
    required SplitMode splitMode,
    required List<ExpenseShareInput> shares,
  }) => _asPinned(
    () => backing.createGroupExpense(
      groupId: groupId,
      title: title,
      totalCents: totalCents,
      expenseDate: expenseDate,
      payerId: payerId,
      splitMode: splitMode,
      shares: shares,
    ),
  );

  @override
  Future<({String expenseId, int reapprovalCount})> updateGroupExpense({
    required String expenseId,
    required String title,
    required int totalCents,
    required String expenseDate,
    required String payerId,
    required SplitMode splitMode,
    required List<ExpenseShareInput> shares,
  }) => _asPinned(
    () => backing.updateGroupExpense(
      expenseId: expenseId,
      title: title,
      totalCents: totalCents,
      expenseDate: expenseDate,
      payerId: payerId,
      splitMode: splitMode,
      shares: shares,
    ),
  );

  @override
  Future<String> createMutualDebt({
    required String counterpartyId,
    required int cents,
    required String description,
    required String dueDate,
    required bool creatorIsCreditor,
  }) => _asPinned(
    () => backing.createMutualDebt(
      counterpartyId: counterpartyId,
      cents: cents,
      description: description,
      dueDate: dueDate,
      creatorIsCreditor: creatorIsCreditor,
    ),
  );

  @override
  Future<void> updateMutualDebt({
    required String obligationId,
    required int cents,
    required String description,
    required String dueDate,
  }) => _asPinned(
    () => backing.updateMutualDebt(
      obligationId: obligationId,
      cents: cents,
      description: description,
      dueDate: dueDate,
    ),
  );

  @override
  Future<void> respondObligation({
    required String obligationId,
    required bool approve,
    String? reason,
  }) => _asPinned(
    () => backing.respondObligation(
      obligationId: obligationId,
      approve: approve,
      reason: reason,
    ),
  );

  @override
  Future<void> markObligationPaid({
    required String obligationId,
    String? note,
  }) => _asPinned(
    () => backing.markObligationPaid(obligationId: obligationId, note: note),
  );

  @override
  Future<void> confirmObligationPayment({
    required String obligationId,
    required bool confirm,
    String? reason,
  }) => _asPinned(
    () => backing.confirmObligationPayment(
      obligationId: obligationId,
      confirm: confirm,
      reason: reason,
    ),
  );

  @override
  Future<void> cancelObligation(String obligationId) =>
      _asPinned(() => backing.cancelObligation(obligationId));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  Future<LedgerStore> openStore() =>
      LedgerStore.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);

  Widget shell(Widget child, {Key? key, ThemeData? theme}) => MaterialApp(
    key: key,
    theme: theme ?? lightTheme(),
    locale: const Locale('tr'),
    supportedLocales: const [Locale('tr')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: child,
  );

  InMemorySharedRepository buildRepo({
    String? initialUserId = 'u-ahmet',
    bool schemaNotDeployed = false,
  }) => InMemorySharedRepository(
    users: const [
      InMemorySharedUser(
        userId: 'u-ahmet',
        email: 'ahmet@example.com',
        displayName: 'Ahmet',
        userCode: 'PD-AHMET1',
      ),
      InMemorySharedUser(
        userId: 'u-mehmet',
        email: 'mehmet@example.com',
        displayName: 'Mehmet',
        userCode: 'PD-MEHMT2',
      ),
      InMemorySharedUser(
        userId: 'u-ayse',
        email: 'ayse@example.com',
        displayName: 'Ayşe',
        userCode: 'PD-AYSE33',
      ),
    ],
    initialUserId: initialUserId,
    simulateSchemaNotDeployed: schemaNotDeployed,
  );

  testWidgets('Signed-out view shows info card and triggers onOpenAccount', (
    tester,
  ) async {
    final repo = buildRepo(initialUserId: null);
    var accountOpened = 0;

    await tester.pumpWidget(
      shell(
        EvdeyimSendeyimPage(
          repository: repo,
          onOpenAccount: () => accountOpened++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bulut hesabı gerekli'), findsOneWidget);
    expect(
      find.textContaining('mevcut borçlarınız, IBAN\'larınız'),
      findsOneWidget,
    );

    await tester.tap(find.text('Hesap ve yedekleme ekranını aç'));
    await tester.pumpAndSettle();
    expect(accountOpened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'schemaNotDeployed shows safe Turkish warning and recovers on retry',
    (tester) async {
      final repo = buildRepo(schemaNotDeployed: true);

      await tester.pumpWidget(shell(EvdeyimSendeyimPage(repository: repo)));
      await tester.pumpAndSettle();

      expect(find.text('Sunucu şeması henüz uygulanmamış'), findsOneWidget);
      expect(find.text('Tekrar dene'), findsOneWidget);
      expect(tester.takeException(), isNull);

      repo.simulateSchemaNotDeployed = false;
      await tester.tap(find.text('Tekrar dene'));
      await tester.pumpAndSettle();

      expect(find.text('Bekleyenler'), findsOneWidget);
      expect(find.text('Gruplar'), findsOneWidget);
      expect(find.text('Bireysel'), findsOneWidget);
      expect(find.textContaining('PD-AHMET1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Full UI flow: tabs, profile code, create/join group, equal & custom expense live calc, approve/dispute/paid/confirm',
    (tester) async {
      tester.view.physicalSize = const Size(430, 920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = buildRepo(initialUserId: 'u-ahmet');
      await tester.pumpWidget(shell(EvdeyimSendeyimPage(repository: repo)));
      await tester.pumpAndSettle();

      // 3 tabs + profile code strip.
      expect(find.text('Bekleyenler'), findsOneWidget);
      expect(find.text('Gruplar'), findsOneWidget);
      expect(find.text('Bireysel'), findsOneWidget);
      expect(find.textContaining('Ahmet'), findsWidgets);
      expect(find.textContaining('PD-AHMET1'), findsOneWidget);

      // Go to Gruplar tab and create a group.
      await tester.tap(find.text('Gruplar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grup oluştur'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Grup adı'),
        'Yemek Grubu',
      );
      await tester.tap(find.text('Oluştur'));
      await tester.pumpAndSettle();
      expect(find.text('Yemek Grubu'), findsOneWidget);

      final group = (await repo.fetchOverview()).groups.single;
      final inviteCode = group.activeInvite!.code;

      // Switch to Mehmet, join via UI dialog using the invite code.
      repo.switchUser('u-mehmet');
      await tester.pumpWidget(
        shell(
          EvdeyimSendeyimPage(repository: repo),
          key: const ValueKey('app-mehmet-join'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gruplar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kodla katıl'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Davet kodu'),
        inviteCode,
      );
      await tester.tap(find.text('Gruba katıl'));
      await tester.pumpAndSettle();
      expect(find.text('Yemek Grubu'), findsOneWidget);

      // Also add Ayşe to the group.
      repo.switchUser('u-ayse');
      await repo.joinGroupByCode(inviteCode);

      // Switch back to Ahmet, open group detail, add an EQUAL expense (1.200 TL / 3 = 400 TL each).
      repo.switchUser('u-ahmet');
      await tester.pumpWidget(
        shell(
          EvdeyimSendeyimPage(repository: repo),
          key: const ValueKey('app-ahmet-main'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gruplar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yemek Grubu'));
      await tester.pumpAndSettle();

      expect(find.text(inviteCode), findsOneWidget);
      await tester.tap(find.text('Harcama ekle'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Başlık / açıklama'),
        'Akşam yemeği',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Toplam tutar (₺)'),
        '1200',
      );
      await tester.pumpAndSettle();

      // Equal split live preview shows 400,00 ₺ per member and payer note.
      expect(find.textContaining('kendi payı — borç oluşmaz'), findsOneWidget);
      expect(find.text('400,00 ₺'), findsNWidgets(3));

      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('Akşam yemeği'), findsOneWidget);
      expect(
        find.textContaining('Ödeyenin kendi payı (Ahmet): 400,00 ₺'),
        findsOneWidget,
      );

      // Add a second expense using CUSTOM split mode with live remaining validation.
      await tester.tap(find.text('Harcama ekle'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Başlık / açıklama'),
        'Tatlı',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Toplam tutar (₺)'),
        '300',
      );
      await tester.pumpAndSettle();

      final customSegment = find.text('Özel pay');
      await tester.ensureVisible(customSegment);
      await tester.tap(customSegment);
      await tester.pumpAndSettle();

      // Prefilled equal values total 300 -> Kalan: 0,00 ₺ and Save enabled.
      expect(find.text('Kalan: 0,00 ₺'), findsOneWidget);
      final payFields = find.widgetWithText(TextField, 'Pay (₺)');
      expect(payFields, findsNWidgets(3));

      // Change first share to 150 -> unbalanced (Kalan: -50,00 ₺), Save disabled!
      await tester.enterText(payFields.at(0), '150');
      await tester.pumpAndSettle();
      expect(find.text('Kalan: -50,00 ₺'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Kaydet'))
            .onPressed,
        isNull,
      );

      // Balance custom shares: 150 + 100 + 50 = 300 -> Kalan: 0,00 ₺, Save enabled!
      await tester.enterText(payFields.at(1), '100');
      await tester.enterText(payFields.at(2), '50');
      await tester.pumpAndSettle();
      expect(find.text('Kalan: 0,00 ₺'), findsOneWidget);
      final saveButton = find.widgetWithText(FilledButton, 'Kaydet');
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(find.text('Tatlı'), findsOneWidget);

      // Switch to Mehmet: approve 'Akşam yemeği', dispute 'Tatlı', then mark 'Akşam yemeği' paid!
      repo.switchUser('u-mehmet');
      await tester.pumpWidget(
        shell(
          EvdeyimSendeyimPage(repository: repo),
          key: const ValueKey('app-mehmet-act'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Onayınızı bekleyen istekler'), findsOneWidget);
      // Dispute the first card (newest: 'Tatlı') with reason dialog.
      await tester.tap(find.text('İtiraz et').first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'İtiraz gerekçesi'),
        'Tatlı almadım',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('İtiraz et'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Tatlı almadım'), findsOneWidget);

      // Approve the remaining pending obligation ('Akşam yemeği').
      await tester.tap(find.text('Onayla').first);
      await tester.pumpAndSettle();

      // Open group detail as Mehmet and click 'Ödedim' on the active 400 TL share.
      await tester.tap(find.text('Gruplar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yemek Grubu'));
      await tester.pumpAndSettle();

      final markPaidBtn = find.text('Ödedim');
      await tester.scrollUntilVisible(
        markPaidBtn,
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(markPaidBtn.first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          'Ödeme notu (isteğe bağlı, örn. FAST / elden)',
        ),
        'FAST',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Ödedim'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ödeme onayı bekliyor'), findsOneWidget);

      // Switch back to Ahmet: Bekleyenler tab shows 'Borçlu ödediğini bildirdi.' -> tap 'Teslim aldım'.
      repo.switchUser('u-ahmet');
      await tester.pumpWidget(
        shell(
          EvdeyimSendeyimPage(repository: repo),
          key: const ValueKey('app-ahmet-confirm'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ödeme onayları'), findsOneWidget);
      expect(find.text('Borçlu ödediğini bildirdi.'), findsOneWidget);
      await tester.tap(find.text('Teslim aldım').first);
      await tester.pumpAndSettle();
      expect(find.text('Ödeme onayları'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Mutual tab lookup, creation and direction filters work via UI', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = buildRepo(initialUserId: 'u-ahmet');
    await tester.pumpWidget(shell(EvdeyimSendeyimPage(repository: repo)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bireysel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Karşılıklı borç iste'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Kullanıcı kodu veya e-posta'),
      'PD-MEHMT2',
    );
    await tester.tap(find.text('Kullanıcıyı bul'));
    await tester.pumpAndSettle();
    expect(find.text('Mehmet'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Tutar (₺)'),
      '500',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Açıklama'),
      'Konser bileti',
    );
    await tester.tap(find.text('İstek gönder'));
    await tester.pumpAndSettle();

    expect(find.text('Konser bileti'), findsOneWidget);
    expect(find.text('+ 500,00 ₺'), findsOneWidget);

    // Filter to 'Borç' -> receivable disappears; back to 'Alacak' -> reappears.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Borç'));
    await tester.pumpAndSettle();
    expect(find.text('Konser bileti'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Alacak'));
    await tester.pumpAndSettle();
    expect(find.text('Konser bileti'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dark and light themes render EvdeyimSendeyimPage cleanly', (
    tester,
  ) async {
    final repo = buildRepo(initialUserId: 'u-ahmet');
    await repo.createMutualDebt(
      counterpartyId: 'u-mehmet',
      cents: 25000,
      description: 'Bilet',
      dueDate: '30/12/2026',
      creatorIsCreditor: true,
    );
    repo.switchUser('u-mehmet');

    for (final entry in [('dark', darkTheme()), ('light', lightTheme())]) {
      await tester.pumpWidget(
        shell(
          EvdeyimSendeyimPage(
            key: ValueKey('theme-${entry.$1}'),
            repository: repo,
          ),
          theme: entry.$2,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bilet'), findsOneWidget);
      expect(find.text('Onayla'), findsOneWidget);
      expect(find.text('İtiraz et'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'LedgerApp shows AppBar EvdeyimSendeyim icon, live pending Badge, tools menu item, and silent fallback on schema error',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(openStore))!;
      addTearDown(store.db.close);

      final repo = buildRepo(initialUserId: 'u-ahmet');
      await repo.createMutualDebt(
        counterpartyId: 'u-mehmet',
        cents: 35000,
        description: 'Kira katkısı',
        dueDate: '30/12/2026',
        creatorIsCreditor: true,
      );
      repo.switchUser('u-mehmet');

      await tester.pumpWidget(
        LedgerApp(store: store, sharedRepository: repo),
      );
      await tester.pumpAndSettle();

      // AppBar icon + Badge with count 1.
      final appBarButton = find.byTooltip('EvdeyimSendeyim');
      expect(appBarButton, findsOneWidget);
      final badge = tester.widget<Badge>(
        find.descendant(of: appBarButton, matching: find.byType(Badge)),
      );
      expect(badge.isLabelVisible, isTrue);
      expect(find.descendant(of: appBarButton, matching: find.text('1')), findsOneWidget);

      // Tools bottom sheet also contains EvdeyimSendeyim.
      await tester.tap(find.byTooltip('Yedekleme ve aktarım'));
      await tester.pumpAndSettle();
      expect(find.text('EvdeyimSendeyim'), findsOneWidget);
      expect(
        find.text('Grup harcamaları ve karşılıklı borçlar'),
        findsOneWidget,
      );

      // Tap EvdeyimSendeyim from tools sheet -> opens page, approve debt, return -> badge clears to 0!
      await tester.tap(find.text('EvdeyimSendeyim'));
      await tester.pumpAndSettle();
      expect(find.text('Kira katkısı'), findsOneWidget);

      await tester.tap(find.text('Onayla'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      final refreshedBadge = tester.widget<Badge>(
        find.descendant(
          of: find.byTooltip('EvdeyimSendeyim'),
          matching: find.byType(Badge),
        ),
      );
      expect(refreshedBadge.isLabelVisible, isFalse);

      // Silent fallback when schema is not deployed: badge stays hidden, no crash or snackbar.
      final schemaRepo = buildRepo(
        initialUserId: 'u-mehmet',
        schemaNotDeployed: true,
      );
      await tester.pumpWidget(
        LedgerApp(
          key: const ValueKey('schema-fallback'),
          store: store,
          sharedRepository: schemaRepo,
        ),
      );
      await tester.pumpAndSettle();

      final silentBadge = tester.widget<Badge>(
        find.descendant(
          of: find.byTooltip('EvdeyimSendeyim'),
          matching: find.byType(Badge),
        ),
      );
      expect(silentBadge.isLabelVisible, isFalse);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Silent live update refreshes EvdeyimSendeyimPage and EvdeyimGroupPage automatically without pressing Refresh',
    (tester) async {
      tester.view.physicalSize = const Size(430, 920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final backing = buildRepo(initialUserId: 'u-ahmet');
      final ahmetRepo = _PinnedUserRepository(backing, 'u-ahmet');
      final mehmetRepo = _PinnedUserRepository(backing, 'u-mehmet');

      final obApprove = await ahmetRepo.createMutualDebt(
        counterpartyId: 'u-mehmet',
        cents: 50000,
        description: 'Konser bileti',
        dueDate: '30/12/2026',
        creatorIsCreditor: true,
      );
      final obDispute = await ahmetRepo.createMutualDebt(
        counterpartyId: 'u-mehmet',
        cents: 12000,
        description: 'Taksi ücreti',
        dueDate: '30/12/2026',
        creatorIsCreditor: true,
      );

      await tester.pumpWidget(
        shell(EvdeyimSendeyimPage(repository: ahmetRepo)),
      );
      await tester.pumpAndSettle();

      // Initially both debts are pending counterparty approval; active receivable is 0.
      expect(find.text('Karşı taraftan onay bekleyenler'), findsOneWidget);
      expect(find.text('İtiraz edilen kayıtlar'), findsNothing);
      expect(find.text('+ 500,00 ₺'), findsOneWidget);
      expect(find.text('500,00 ₺'), findsNothing);

      // Mehmet approves in the background -> Ahmet's page updates WITHOUT tapping Refresh!
      await mehmetRepo.respondObligation(obligationId: obApprove, approve: true);
      await tester.pumpAndSettle();

      // Active receivable tile now reflects 500,00 ₺ and 'Konser bileti' left the pending list.
      expect(find.text('Konser bileti'), findsNothing);
      expect(find.text('500,00 ₺'), findsOneWidget);
      expect(find.text('+500,00 ₺'), findsOneWidget);

      // Mehmet disputes the second debt in the background -> updates automatically!
      await mehmetRepo.respondObligation(
        obligationId: obDispute,
        approve: false,
        reason: 'Ben binmedim',
      );
      await tester.pumpAndSettle();

      expect(find.text('İtiraz edilen kayıtlar'), findsOneWidget);
      expect(find.text('İtiraz / not: Ben binmedim'), findsOneWidget);

      // Also verify EvdeyimGroupPage updates silently when Mehmet approves a group share.
      final group = await ahmetRepo.createGroup(name: 'Canlı Grup');
      await mehmetRepo.joinGroupByCode(group.activeInvite!.code);
      await ahmetRepo.createGroupExpense(
        groupId: group.id,
        title: 'Kahve',
        totalCents: 20000,
        expenseDate: '27/12/2026',
        payerId: 'u-ahmet',
        splitMode: SplitMode.equal,
        shares: const [
          ExpenseShareInput(userId: 'u-ahmet', cents: 10000),
          ExpenseShareInput(userId: 'u-mehmet', cents: 10000),
        ],
      );
      final groupObId = (await ahmetRepo.fetchOverview()).obligations
          .firstWhere((o) => o.groupId == group.id)
          .id;

      await tester.pumpWidget(
        shell(
          EvdeyimGroupPage(repository: ahmetRepo, groupId: group.id),
          key: const ValueKey('live-group-page'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Onay bekliyor'), findsOneWidget);

      await mehmetRepo.respondObligation(obligationId: groupObId, approve: true);
      await tester.pumpAndSettle();
      expect(find.text('Onay bekliyor'), findsNothing);
      expect(find.text('Aktif'), findsOneWidget);
      expect(find.text('+100,00 ₺'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Clickable balance metrics open showBalanceBreakdownDialog on both overview and group detail',
    (tester) async {
      tester.view.physicalSize = const Size(430, 920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = buildRepo(initialUserId: 'u-ahmet');

      // Group: Ahmet paid 900 TL (Ahmet/Mehmet/Ayşe = 300 each); Mehmet approves (+300 receivable), Ayşe stays pending.
      final group = await repo.createGroup(name: 'Akşam Ekibi');
      final code = group.activeInvite!.code;
      repo.switchUser('u-mehmet');
      await repo.joinGroupByCode(code);
      repo.switchUser('u-ayse');
      await repo.joinGroupByCode(code);

      repo.switchUser('u-ahmet');
      await repo.createGroupExpense(
        groupId: group.id,
        title: 'Yemek',
        totalCents: 90000,
        expenseDate: '27/12/2026',
        payerId: 'u-ahmet',
        splitMode: SplitMode.equal,
        shares: const [
          ExpenseShareInput(userId: 'u-ahmet', cents: 30000),
          ExpenseShareInput(userId: 'u-mehmet', cents: 30000),
          ExpenseShareInput(userId: 'u-ayse', cents: 30000),
        ],
      );
      // Group expense 2: Ayşe paid 200 TL (Ahmet/Ayşe = 100 each); Ahmet approves (-100 payable).
      repo.switchUser('u-ayse');
      await repo.createGroupExpense(
        groupId: group.id,
        title: 'Tatlı',
        totalCents: 20000,
        expenseDate: '27/12/2026',
        payerId: 'u-ayse',
        splitMode: SplitMode.equal,
        shares: const [
          ExpenseShareInput(userId: 'u-ahmet', cents: 10000),
          ExpenseShareInput(userId: 'u-ayse', cents: 10000),
        ],
      );

      final obs = (await repo.fetchOverview()).obligations;
      final mehmetGroupOb = obs
          .firstWhere((o) => o.groupId == group.id && o.debtorId == 'u-mehmet')
          .id;
      final ahmetGroupOb = obs
          .firstWhere((o) => o.groupId == group.id && o.debtorId == 'u-ahmet')
          .id;

      repo.switchUser('u-mehmet');
      await repo.respondObligation(obligationId: mehmetGroupOb, approve: true);
      repo.switchUser('u-ahmet');
      await repo.respondObligation(obligationId: ahmetGroupOb, approve: true);

      // Mutual debts: Mehmet owes Ahmet 250 TL (active), Ahmet owes Ayşe 150 TL (active).
      final mutualRec = await repo.createMutualDebt(
        counterpartyId: 'u-mehmet',
        cents: 25000,
        description: 'Sinema bileti',
        dueDate: '28/12/2026',
        creatorIsCreditor: true,
      );
      final mutualPay = await repo.createMutualDebt(
        counterpartyId: 'u-ayse',
        cents: 15000,
        description: 'Kitap',
        dueDate: '29/12/2026',
        creatorIsCreditor: false,
      );
      repo.switchUser('u-mehmet');
      await repo.respondObligation(obligationId: mutualRec, approve: true);
      repo.switchUser('u-ayse');
      await repo.respondObligation(obligationId: mutualPay, approve: true);

      repo.switchUser('u-ahmet');
      await tester.pumpWidget(shell(EvdeyimSendeyimPage(repository: repo)));
      await tester.pumpAndSettle();

      Finder inDialog(Finder inner) =>
          find.descendant(of: find.byType(AlertDialog), matching: inner);

      // 1. General Aktif Alacak breakdown (300 group + 250 mutual = 550 TL).
      await tester.tap(find.text('Aktif Alacak'));
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Aktif Alacak Özeti')), findsOneWidget);
      expect(inDialog(find.text('+550,00 ₺')), findsOneWidget);
      expect(inDialog(find.text('2 kalem')), findsOneWidget);
      expect(inDialog(find.text('Akşam Ekibi · Yemek')), findsOneWidget);
      expect(inDialog(find.text('Bireysel · Sinema bileti')), findsOneWidget);
      expect(inDialog(find.text('+300,00 ₺')), findsOneWidget);
      expect(inDialog(find.text('+250,00 ₺')), findsOneWidget);
      await tester.tap(inDialog(find.text('Kapat')));
      await tester.pumpAndSettle();

      // 2. General Aktif Verecek breakdown (100 group + 150 mutual = 250 TL).
      await tester.tap(find.text('Aktif Verecek'));
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Aktif Verecek Özeti')), findsOneWidget);
      expect(inDialog(find.text('−250,00 ₺')), findsOneWidget);
      expect(inDialog(find.text('2 kalem')), findsOneWidget);
      expect(inDialog(find.text('Akşam Ekibi · Tatlı')), findsOneWidget);
      expect(inDialog(find.text('Bireysel · Kitap')), findsOneWidget);
      await tester.tap(inDialog(find.text('Kapat')));
      await tester.pumpAndSettle();

      // 3. General Net Durum breakdown (+550 - 250 = +300 TL).
      await tester.tap(find.text('Net Durum'));
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Net Durum Özeti')), findsOneWidget);
      expect(inDialog(find.text('+550,00 ₺')), findsOneWidget);
      expect(inDialog(find.text('−250,00 ₺')), findsOneWidget);
      expect(inDialog(find.text('+300,00 ₺')), findsOneWidget);
      expect(inDialog(find.text('+550,00 ₺ net alacak')), findsOneWidget);
      expect(inDialog(find.text('−250,00 ₺ net verecek')), findsOneWidget);
      await tester.tap(inDialog(find.text('Kapat')));
      await tester.pumpAndSettle();

      // 4. Open group detail and verify group-scoped breakdowns exclude mutual debts!
      await tester.tap(find.text('Gruplar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Akşam Ekibi'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Aktif Alacak'));
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Aktif Alacak Özeti')), findsOneWidget);
      expect(
        inDialog(find.textContaining('Akşam Ekibi · Bu para kimden')),
        findsOneWidget,
      );
      expect(inDialog(find.text('1 kalem')), findsOneWidget);
      expect(inDialog(find.text('Akşam Ekibi · Yemek')), findsOneWidget);
      expect(inDialog(find.text('Bireysel · Sinema bileti')), findsNothing);
      await tester.tap(inDialog(find.text('Kapat')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Aktif Verecek'));
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Aktif Verecek Özeti')), findsOneWidget);
      expect(inDialog(find.text('1 kalem')), findsOneWidget);
      expect(inDialog(find.text('Akşam Ekibi · Tatlı')), findsOneWidget);
      expect(inDialog(find.text('Bireysel · Kitap')), findsNothing);
      await tester.tap(inDialog(find.text('Kapat')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Net Durum'));
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Net Durum Özeti')), findsOneWidget);
      expect(inDialog(find.text('+300,00 ₺ net alacak')), findsOneWidget);
      expect(inDialog(find.text('−100,00 ₺ net verecek')), findsOneWidget);
      await tester.tap(inDialog(find.text('Kapat')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'QR show dialogs, QR scan buttons and Join Group auto-hyphen formatter work across UI',
    (tester) async {
      tester.view.physicalSize = const Size(430, 920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = buildRepo(initialUserId: 'u-ahmet');
      final group = await repo.createGroup(name: 'QR Test Grubu');
      final inviteCode = group.activeInvite!.code;

      await tester.pumpWidget(shell(EvdeyimSendeyimPage(repository: repo)));
      await tester.pumpAndSettle();

      // 1. Profile strip QR show dialog.
      await tester.tap(find.byTooltip('Kullanıcı QR kodunu göster'));
      await tester.pumpAndSettle();
      expect(find.text('Kullanıcı QR kodu'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('PD-AHMET1'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Kapat'));
      await tester.pumpAndSettle();

      // 2. Group invite card QR show dialog.
      await tester.tap(find.text('Gruplar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('QR Test Grubu'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Davet QR kodunu göster'));
      await tester.pumpAndSettle();
      expect(find.text('Grup davet QR kodu'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(inviteCode),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Kapat'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // 3. Join group dialog: typing ABCD automatically produces ABCD- + QR scan button visible.
      await tester.tap(find.text('Kodla katıl'));
      await tester.pumpAndSettle();
      final inviteField = find.widgetWithText(TextFormField, 'Davet kodu');
      await tester.enterText(inviteField, 'abcd');
      await tester.pumpAndSettle();
      final editable = tester.widget<EditableText>(
        find.descendant(of: inviteField, matching: find.byType(EditableText)),
      );
      expect(editable.controller.text, 'ABCD-');
      expect(find.text('QR ile tara'), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_scanner), findsOneWidget);
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();

      // 4. Mutual debt dialog: QR scan button visible.
      await tester.tap(find.text('Bireysel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Karşılıklı borç iste'));
      await tester.pumpAndSettle();
      expect(find.text('QR ile tara'), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_scanner), findsOneWidget);
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Join Group dialog auto-submits immediately when QR scan returns XXXX-XXXX invite code',
    (tester) async {
      final repo = buildRepo(initialUserId: 'u-ahmet');
      final group = await repo.createGroup(name: 'Otomatik QR Grubu');
      final inviteCode = group.activeInvite!.code;

      repo.switchUser('u-mehmet');
      ({String groupId, String groupName, bool alreadyMember})? joinResult;

      await tester.pumpWidget(
        shell(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    joinResult = await showJoinGroupDialog(
                      context,
                      repo,
                      scanQr: () async => inviteCode,
                    );
                  },
                  child: const Text('Aç'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Aç'));
      await tester.pumpAndSettle();
      expect(find.text('Davet koduyla katıl'), findsOneWidget);

      // Tap QR scan: dialog receives XXXX-XXXX and immediately submits & closes without tapping "Gruba katıl".
      await tester.tap(find.text('QR ile tara'));
      await tester.pumpAndSettle();

      expect(find.text('Davet koduyla katıl'), findsNothing);
      expect(joinResult, isNotNull);
      expect(joinResult!.groupId, group.id);
      expect(joinResult!.groupName, 'Otomatik QR Grubu');
      expect(joinResult!.alreadyMember, isFalse);

      final overview = await repo.fetchOverview();
      expect(overview.groups.any((g) => g.id == group.id), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Logo 12-tap Easter Egg displays stylized symbols and preserves MIT Lisansı & YAZAR: MOLVESS',
    (tester) async {
      final store = (await tester.runAsync(openStore))!;
      addTearDown(store.db.close);

      for (final entry in [('dark', darkTheme()), ('light', lightTheme())]) {
        await tester.pumpWidget(
          shell(
            LedgerHome(key: ValueKey('egg-${entry.$1}'), store: store),
            theme: entry.$2,
          ),
        );
        await tester.pumpAndSettle();

        final logo = find.descendant(
          of: find.byType(AppBar),
          matching: find.text('₺'),
        );
        expect(logo, findsOneWidget);

        // 11 taps should not open the Easter Egg dialog yet.
        for (var i = 0; i < 11; i++) {
          await tester.tap(logo);
          await tester.pump(const Duration(milliseconds: 30));
        }
        await tester.pumpAndSettle();
        expect(find.text('YAZAR: MOLVESS'), findsNothing);

        // 12th tap opens the Easter Egg dialog!
        await tester.tap(logo);
        await tester.pumpAndSettle();

        final dialog = find.byType(AlertDialog);
        expect(dialog, findsOneWidget);
        expect(find.text('MIT Lisansı'), findsOneWidget);
        expect(find.text('YAZAR: MOLVESS'), findsOneWidget);
        expect(find.text('GitHub deposunu aç'), findsOneWidget);

        final dialogText = tester
            .widgetList<RichText>(
              find.descendant(of: dialog, matching: find.byType(RichText)),
            )
            .map((w) => w.text.toPlainText())
            .join('\n');

        for (final symbol in const [r'$', '#', '_', '*', '-', "'", '~']) {
          expect(
            dialogText.contains(symbol),
            isTrue,
            reason: 'Easter Egg dialog must contain symbol "$symbol"',
          );
        }

        await tester.tap(find.text('Kapat'));
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Narrow screen (360x640, 1.3x text scale) UI stress test produces zero RenderFlex overflows in dark and light themes',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final capturedErrors = <String>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        capturedErrors.add(details.toString());
      };

      final store = (await tester.runAsync(openStore))!;
      addTearDown(store.db.close);
      await tester.runAsync(
        () => store.saveDebt(
          const Debt(
            id: 'stress-1',
            name: 'Abdurrahman Uzunisimli',
            cents: 125050,
            description: 'Ortak ev kirası ve fatura paylaşımı',
            date: '27/12/2026',
            income: true,
            paid: false,
            createdAt: 1,
          ),
        ),
      );

      final repo = InMemorySharedRepository(
        users: const [
          InMemorySharedUser(
            userId: 'u-ahmet',
            email: 'ahmet@example.com',
            displayName: 'Abdurrahman Çokuzunsoyadı',
            userCode: 'PD-AHMET1',
          ),
          InMemorySharedUser(
            userId: 'u-mehmet',
            email: 'mehmet@example.com',
            displayName: 'Mehmet Uzunadlı',
            userCode: 'PD-MEHMT2',
          ),
          InMemorySharedUser(
            userId: 'u-ayse',
            email: 'ayse@example.com',
            displayName: 'Ayşe Yılmaz',
            userCode: 'PD-AYSE33',
          ),
        ],
        initialUserId: 'u-ahmet',
      );

      final group = await repo.createGroup(
        name: 'İstanbul Boğaziçi Hafta Sonu Yemek Ekibi',
        description: 'Ortak akşam yemeği, kahve ve ulaşım harcamaları',
      );
      final inviteCode = group.activeInvite!.code;
      repo.switchUser('u-mehmet');
      await repo.joinGroupByCode(inviteCode);
      repo.switchUser('u-ayse');
      await repo.joinGroupByCode(inviteCode);

      repo.switchUser('u-ahmet');
      await repo.createGroupExpense(
        groupId: group.id,
        title: 'Boğaz Akşam Yemeği ve Tatlı',
        totalCents: 180000,
        expenseDate: '27/12/2026',
        payerId: 'u-ahmet',
        splitMode: SplitMode.equal,
        shares: const [
          ExpenseShareInput(userId: 'u-ahmet', cents: 60000),
          ExpenseShareInput(userId: 'u-mehmet', cents: 60000),
          ExpenseShareInput(userId: 'u-ayse', cents: 60000),
        ],
      );
      final groupObs = (await repo.fetchOverview()).obligations;
      final mehmetOb = groupObs
          .firstWhere((o) => o.debtorId == 'u-mehmet')
          .id;
      final ayseOb = groupObs.firstWhere((o) => o.debtorId == 'u-ayse').id;

      repo.switchUser('u-mehmet');
      await repo.respondObligation(obligationId: mehmetOb, approve: true);
      await repo.markObligationPaid(
        obligationId: mehmetOb,
        note: 'FAST ile gönderildi',
      );
      repo.switchUser('u-ayse');
      await repo.respondObligation(
        obligationId: ayseOb,
        approve: false,
        reason: 'Tatlıyı ben almadım',
      );

      // Incoming approval for Ahmet from Ayşe + active mutual payable.
      final incomingForAhmet = await repo.createMutualDebt(
        counterpartyId: 'u-ahmet',
        cents: 24500,
        description: 'Havaalanı servis bileti',
        dueDate: '28/12/2026',
        creatorIsCreditor: true,
      );
      final activePayable = await repo.createMutualDebt(
        counterpartyId: 'u-ahmet',
        cents: 15000,
        description: 'Kitap seti',
        dueDate: '29/12/2026',
        creatorIsCreditor: true,
      );
      repo.switchUser('u-ahmet');
      await repo.respondObligation(obligationId: activePayable, approve: true);
      expect(incomingForAhmet, isNotEmpty);

      Widget scaledShell(Widget child, {required Key key, required ThemeData theme}) =>
          MaterialApp(
            key: key,
            theme: theme,
            locale: const Locale('tr'),
            supportedLocales: const [Locale('tr')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, inner) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: inner!,
            ),
            home: child,
          );

      Future<void> tapEnsure(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      try {
        for (final entry in [('dark', darkTheme()), ('light', lightTheme())]) {
          final mode = entry.$1;
          final theme = entry.$2;

          // 1. LedgerHome + Tools sheet + Logo Easter Egg dialog.
          await tester.pumpWidget(
            scaledShell(
              LedgerHome(store: store, sharedRepository: repo),
              key: ValueKey('stress-home-$mode'),
              theme: theme,
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byTooltip('Yedekleme ve aktarım'));
          await tester.pumpAndSettle();
          Navigator.of(tester.element(find.text('Defter araçları'))).pop();
          await tester.pumpAndSettle();

          final logo = find.descendant(
            of: find.byType(AppBar),
            matching: find.text('₺'),
          );
          for (var i = 0; i < 12; i++) {
            await tester.tap(logo);
            await tester.pump(const Duration(milliseconds: 25));
          }
          await tester.pumpAndSettle();
          await tester.tap(find.text('Kapat'));
          await tester.pumpAndSettle();

          // 2. EvdeyimSendeyimPage (all 3 tabs + all dialogs).
          await tester.pumpWidget(
            scaledShell(
              EvdeyimSendeyimPage(repository: repo),
              key: ValueKey('stress-evdeyim-$mode'),
              theme: theme,
            ),
          );
          await tester.pumpAndSettle();

          // Profile QR dialog & display name dialog.
          await tester.tap(find.byTooltip('Kullanıcı QR kodunu göster'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Kapat'));
          await tester.pumpAndSettle();

          await tester.tap(find.byTooltip('Görünen adı düzenle'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Vazgeç'));
          await tester.pumpAndSettle();

          // All 3 balance breakdown dialogs on Bekleyenler tab.
          for (final metric in const [
            'Aktif Alacak',
            'Aktif Verecek',
            'Net Durum',
          ]) {
            await tapEnsure(find.text(metric));
            await tester.tap(find.text('Kapat'));
            await tester.pumpAndSettle();
          }

          // Tab 2: Gruplar + Create Group + Join Group dialogs.
          await tester.tap(find.text('Gruplar'));
          await tester.pumpAndSettle();
          await tapEnsure(find.text('Grup oluştur'));
          await tester.tap(find.text('Vazgeç'));
          await tester.pumpAndSettle();

          await tapEnsure(find.text('Kodla katıl'));
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Davet kodu'),
            'abcd',
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Vazgeç'));
          await tester.pumpAndSettle();

          // Tab 3: Bireysel + Mutual Debt dialog.
          await tester.tap(find.text('Bireysel'));
          await tester.pumpAndSettle();
          await tapEnsure(find.text('Karşılıklı borç iste'));
          await tester.tap(find.text('Vazgeç'));
          await tester.pumpAndSettle();

          // 3. EvdeyimGroupPage (expenses + invite code + QR + breakdowns + add expense dialog).
          await tester.pumpWidget(
            scaledShell(
              EvdeyimGroupPage(repository: repo, groupId: group.id),
              key: ValueKey('stress-group-$mode'),
              theme: theme,
            ),
          );
          await tester.pumpAndSettle();

          for (final metric in const [
            'Aktif Alacak',
            'Aktif Verecek',
            'Net Durum',
          ]) {
            await tapEnsure(find.text(metric));
            await tester.tap(find.text('Kapat'));
            await tester.pumpAndSettle();
          }

          await tapEnsure(find.byTooltip('Davet QR kodunu göster'));
          await tester.tap(find.text('Kapat'));
          await tester.pumpAndSettle();

          await tapEnsure(find.text('Kodu yenile'));
          await tester.tap(find.text('Vazgeç'));
          await tester.pumpAndSettle();

          await tapEnsure(find.textContaining('Üyeler ('));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Harcama ekle'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Toplam tutar (₺)'),
            '900',
          );
          await tester.pumpAndSettle();
          await tapEnsure(find.text('Özel pay'));
          await tester.tap(find.text('Vazgeç'));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        }
      } finally {
        FlutterError.onError = previousOnError;
      }

      expect(
        capturedErrors,
        isEmpty,
        reason: capturedErrors.join('\n---\n'),
      );
    },
  );
}
