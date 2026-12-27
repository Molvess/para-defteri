import 'package:flutter_test/flutter_test.dart';
import 'package:para_defteri_flutter/shared_models.dart';
import 'package:para_defteri_flutter/shared_repository.dart';

void main() {
  group('SplitCalculator', () {
    test('equalSplit divides 120000 cents across 4 members evenly', () {
      final split = SplitCalculator.equalSplit(
        totalCents: 120000,
        participantIds: const ['u-ahmet', 'u-mehmet', 'u-ayse', 'u-fatma'],
        payerId: 'u-ahmet',
      );
      expect(split, {
        'u-ahmet': 30000,
        'u-mehmet': 30000,
        'u-ayse': 30000,
        'u-fatma': 30000,
      });
      expect(split.values.reduce((a, b) => a + b), 120000);
    });

    test(
      'equalSplit distributes 10000 cents across 3 members deterministically',
      () {
        final orderA = SplitCalculator.equalSplit(
          totalCents: 10000,
          participantIds: const ['u-c', 'u-a', 'u-b'],
          payerId: 'u-b',
        );
        final orderB = SplitCalculator.equalSplit(
          totalCents: 10000,
          participantIds: const ['u-a', 'u-b', 'u-c'],
          payerId: 'u-b',
        );
        expect(orderA, {'u-a': 3333, 'u-b': 3334, 'u-c': 3333});
        expect(orderB, orderA);
        expect(orderA.values.reduce((a, b) => a + b), 10000);

        final noPayerA = SplitCalculator.equalSplit(
          totalCents: 10001,
          participantIds: const ['u-3', 'u-1', 'u-2'],
        );
        final noPayerB = SplitCalculator.equalSplit(
          totalCents: 10001,
          participantIds: const ['u-2', 'u-3', 'u-1'],
        );
        expect(noPayerA, {'u-1': 3334, 'u-2': 3334, 'u-3': 3333});
        expect(noPayerB, noPayerA);
        expect(noPayerA.values.reduce((a, b) => a + b), 10001);
      },
    );

    test('equalSplit rejects invalid amounts, empty lists and duplicates', () {
      expect(
        () => SplitCalculator.equalSplit(
          totalCents: 0,
          participantIds: const ['u-1'],
        ),
        throwsFormatException,
      );
      expect(
        () => SplitCalculator.equalSplit(
          totalCents: -100,
          participantIds: const ['u-1'],
        ),
        throwsFormatException,
      );
      expect(
        () => SplitCalculator.equalSplit(
          totalCents: 2,
          participantIds: const ['u-1', 'u-2', 'u-3'],
        ),
        throwsFormatException,
      );
      expect(
        () => SplitCalculator.equalSplit(
          totalCents: 10000,
          participantIds: const [],
        ),
        throwsFormatException,
      );
      expect(
        () => SplitCalculator.equalSplit(
          totalCents: 10000,
          participantIds: const ['u-1', 'u-1'],
        ),
        throwsFormatException,
      );
      expect(
        () => SplitCalculator.equalSplit(
          totalCents: 10000,
          participantIds: const ['u-1', '   '],
        ),
        throwsFormatException,
      );
    });

    test('validateCustomShares checks sum, positivity and uniqueness', () {
      expect(
        () => SplitCalculator.validateCustomShares(
          totalCents: 120000,
          shares: const [
            ExpenseShareInput(userId: 'u-ahmet', cents: 40000),
            ExpenseShareInput(userId: 'u-mehmet', cents: 50000),
            ExpenseShareInput(userId: 'u-ayse', cents: 30000),
          ],
        ),
        returnsNormally,
      );

      expect(
        () => SplitCalculator.validateCustomShares(
          totalCents: 120000,
          shares: const [
            ExpenseShareInput(userId: 'u-ahmet', cents: 40000),
            ExpenseShareInput(userId: 'u-mehmet', cents: 50000),
          ],
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('eksik'),
          ),
        ),
      );

      expect(
        () => SplitCalculator.validateCustomShares(
          totalCents: 100000,
          shares: const [
            ExpenseShareInput(userId: 'u-ahmet', cents: 60000),
            ExpenseShareInput(userId: 'u-mehmet', cents: 50000),
          ],
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('fazla'),
          ),
        ),
      );

      expect(
        () => SplitCalculator.validateCustomShares(
          totalCents: 100000,
          shares: const [
            ExpenseShareInput(userId: 'u-ahmet', cents: 100000),
            ExpenseShareInput(userId: 'u-mehmet', cents: 0),
          ],
        ),
        throwsFormatException,
      );

      expect(
        () => SplitCalculator.validateCustomShares(
          totalCents: 100000,
          shares: const [
            ExpenseShareInput(userId: 'u-ahmet', cents: 110000),
            ExpenseShareInput(userId: 'u-mehmet', cents: -10000),
          ],
        ),
        throwsFormatException,
      );

      expect(
        () => SplitCalculator.validateCustomShares(
          totalCents: 100000,
          shares: const [
            ExpenseShareInput(userId: 'u-ahmet', cents: 50000),
            ExpenseShareInput(userId: 'u-ahmet', cents: 50000),
          ],
        ),
        throwsFormatException,
      );

      expect(
        () => SplitCalculator.validateCustomShares(
          totalCents: 100000,
          shares: const [],
        ),
        throwsFormatException,
      );
    });
  });

  group('Issue #1 Ahmet 1.200 TL dinner group workflow', () {
    late DateTime clock;
    late InMemorySharedRepository repo;

    setUp(() {
      clock = DateTime.utc(2026, 12, 27, 12, 0);
      repo = InMemorySharedRepository(
        now: () => clock,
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
          InMemorySharedUser(
            userId: 'u-fatma',
            email: 'fatma@example.com',
            displayName: 'Fatma',
            userCode: 'PD-FATMA4',
          ),
          InMemorySharedUser(
            userId: 'u-can',
            email: 'can@example.com',
            displayName: 'Can',
            userCode: 'PD-CAN555',
          ),
          InMemorySharedUser(
            userId: 'u-zeynep',
            email: 'zeynep@example.com',
            displayName: 'Zeynep',
            userCode: 'PD-ZEYNP6',
          ),
        ],
        initialUserId: 'u-ahmet',
      );
    });

    test(
      'full lifecycle: invites, 1200 TL equal split, partial approvals, selective re-approval, two-step payment & settled protection',
      () async {
        final group = await repo.createGroup(
          name: 'Akşam Yemeği Ekibi',
          description: 'Ortak yemek harcamaları',
        );
        expect(group.isAdmin, isTrue);
        expect(group.activeInvite, isNotNull);
        final initialCode = group.activeInvite!.code;

        // Signed-out users cannot join with an invite code.
        repo.signOut();
        await expectLater(
          repo.joinGroupByCode(initialCode),
          throwsA(
            isA<SharedLedgerException>().having(
              (e) => e.authRequired,
              'authRequired',
              isTrue,
            ),
          ),
        );

        // Three friends join with the active invite code (including lowercase/no-hyphen).
        repo.switchUser('u-mehmet');
        final joinMehmet = await repo.joinGroupByCode(
          initialCode.toLowerCase().replaceAll('-', ''),
        );
        expect(joinMehmet.groupId, group.id);
        expect(joinMehmet.alreadyMember, isFalse);

        // Joining again is idempotent.
        final joinMehmetAgain = await repo.joinGroupByCode(initialCode);
        expect(joinMehmetAgain.alreadyMember, isTrue);

        // Regular members cannot see or manage invite codes.
        final mehmetOverview = await repo.fetchOverview();
        expect(mehmetOverview.groupById(group.id)!.activeInvite, isNull);
        await expectLater(
          repo.rotateGroupInvite(group.id),
          throwsA(isA<SharedLedgerException>()),
        );

        repo.switchUser('u-ayse');
        clock = clock.add(const Duration(minutes: 1));
        await repo.joinGroupByCode(initialCode);

        repo.switchUser('u-fatma');
        clock = clock.add(const Duration(minutes: 1));
        await repo.joinGroupByCode(initialCode);

        // Rotate invite with 24h TTL and maxUses=1, verify old code is rejected.
        repo.switchUser('u-ahmet');
        final rotated = await repo.rotateGroupInvite(
          group.id,
          ttlHours: 24,
          maxUses: 1,
        );
        expect(rotated.code, isNot(initialCode));

        repo.switchUser('u-can');
        await expectLater(
          repo.joinGroupByCode(initialCode),
          throwsA(isA<SharedLedgerException>()),
        );

        // Advance clock past expiration -> expired invite is rejected.
        clock = clock.add(const Duration(hours: 25));
        await expectLater(
          repo.joinGroupByCode(rotated.code),
          throwsA(isA<SharedLedgerException>()),
        );

        // Admin creates a fresh invite, revokes it -> revoked code is rejected.
        repo.switchUser('u-ahmet');
        final tempInvite = await repo.rotateGroupInvite(group.id, ttlHours: 48);
        await repo.revokeGroupInvite(group.id);
        repo.switchUser('u-can');
        await expectLater(
          repo.joinGroupByCode(tempInvite.code),
          throwsA(isA<SharedLedgerException>()),
        );

        // Admin creates a 1.200 TL equal dinner expense for the 4 members.
        repo.switchUser('u-ahmet');
        final shares = SplitCalculator.equalShareInputs(
          totalCents: 120000,
          participantIds: const ['u-ahmet', 'u-mehmet', 'u-ayse', 'u-fatma'],
          payerId: 'u-ahmet',
        );
        final createdExpense = await repo.createGroupExpense(
          groupId: group.id,
          title: 'Akşam yemeği',
          totalCents: 120000,
          expenseDate: '27/12/2026',
          payerId: 'u-ahmet',
          splitMode: SplitMode.equal,
          shares: shares,
        );
        expect(createdExpense.createdObligations, 3);

        var ahmetOverview = await repo.fetchOverview();
        final exp = ahmetOverview.groupById(group.id)!.expenses.single;
        expect(exp.payerShareCents, 30000);
        expect(exp.totalCents, 120000);
        expect(exp.version, 1);

        final expenseObs = ahmetOverview.expenseObligations(exp.id);
        expect(expenseObs.length, 3);
        expect(expenseObs.any((o) => o.debtorId == 'u-ahmet'), isFalse);
        expect(
          expenseObs.every(
            (o) =>
                o.cents == 30000 &&
                o.status == ObligationStatus.pendingApproval &&
                o.approvalRequiredBy == o.debtorId,
          ),
          isTrue,
        );

        final mehmetObId = expenseObs
            .firstWhere((o) => o.debtorId == 'u-mehmet')
            .id;
        final ayseObId = expenseObs
            .firstWhere((o) => o.debtorId == 'u-ayse')
            .id;
        final fatmaObId = expenseObs
            .firstWhere((o) => o.debtorId == 'u-fatma')
            .id;

        // Ahmet cannot approve on Mehmet's behalf.
        await expectLater(
          repo.respondObligation(obligationId: mehmetObId, approve: true),
          throwsA(isA<SharedLedgerException>()),
        );

        // Mehmet approves -> active.
        repo.switchUser('u-mehmet');
        await repo.respondObligation(obligationId: mehmetObId, approve: true);

        // Ayşe disputes with a reason.
        repo.switchUser('u-ayse');
        await repo.respondObligation(
          obligationId: ayseObId,
          approve: false,
          reason: 'Tatlıyı paylaşmadım',
        );

        // Fatma stays pending_approval -> check partial balance calculation.
        repo.switchUser('u-ahmet');
        ahmetOverview = await repo.fetchOverview();
        final ahmetSummary = ahmetOverview.balanceSummary(groupId: group.id);
        expect(ahmetSummary.activeReceivableCents, 30000);
        expect(ahmetSummary.activePayableCents, 0);
        expect(ahmetSummary.pendingApprovalReceivableCents, 30000);
        expect(ahmetSummary.netActiveCents, 30000);
        // Ahmet sees Ayşe's disputed obligation as action required.
        expect(ahmetOverview.actionRequiredCount, 1);

        repo.switchUser('u-mehmet');
        final mehmetSummary = (await repo.fetchOverview()).balanceSummary(
          groupId: group.id,
        );
        expect(mehmetSummary.activePayableCents, 30000);
        expect(mehmetSummary.netActiveCents, -30000);

        // Can joins via a new valid invite so we can test add + remove on edit.
        repo.switchUser('u-ahmet');
        final canInvite = await repo.rotateGroupInvite(group.id, ttlHours: 24);
        repo.switchUser('u-can');
        await repo.joinGroupByCode(canInvite.code);

        // Regular member cannot edit Ahmet's expense.
        await expectLater(
          repo.updateGroupExpense(
            expenseId: exp.id,
            title: 'Akşam yemeği',
            totalCents: 120000,
            expenseDate: '27/12/2026',
            payerId: 'u-ahmet',
            splitMode: SplitMode.custom,
            shares: const [
              ExpenseShareInput(userId: 'u-ahmet', cents: 45000),
              ExpenseShareInput(userId: 'u-mehmet', cents: 30000),
              ExpenseShareInput(userId: 'u-ayse', cents: 20000),
              ExpenseShareInput(userId: 'u-can', cents: 25000),
            ],
          ),
          throwsA(isA<SharedLedgerException>()),
        );

        // Ahmet edits expense:
        // - Mehmet stays at 30000 -> active approval PRESERVED!
        // - Ayşe changes 30000 -> 20000 -> back to pending_approval with previousCents=30000
        // - Fatma removed -> cancelled
        // - Can added with 25000 -> pending_approval
        repo.switchUser('u-ahmet');
        final updateResult = await repo.updateGroupExpense(
          expenseId: exp.id,
          title: 'Akşam yemeği',
          totalCents: 120000,
          expenseDate: '27/12/2026',
          payerId: 'u-ahmet',
          splitMode: SplitMode.custom,
          shares: const [
            ExpenseShareInput(userId: 'u-ahmet', cents: 45000),
            ExpenseShareInput(userId: 'u-mehmet', cents: 30000),
            ExpenseShareInput(userId: 'u-ayse', cents: 20000),
            ExpenseShareInput(userId: 'u-can', cents: 25000),
          ],
        );
        expect(updateResult.reapprovalCount, 2);

        ahmetOverview = await repo.fetchOverview();
        final updatedExp = ahmetOverview.groupById(group.id)!.expenses.single;
        expect(updatedExp.version, 2);
        expect(updatedExp.payerShareCents, 45000);

        final afterEdit = {
          for (final o in ahmetOverview.expenseObligations(exp.id))
            o.debtorId: o,
        };
        expect(afterEdit['u-mehmet']!.status, ObligationStatus.active);
        expect(afterEdit['u-mehmet']!.previousCents, isNull);
        expect(afterEdit['u-mehmet']!.version, 1);

        expect(afterEdit['u-ayse']!.status, ObligationStatus.pendingApproval);
        expect(afterEdit['u-ayse']!.cents, 20000);
        expect(afterEdit['u-ayse']!.previousCents, 30000);
        expect(afterEdit['u-ayse']!.disputeReason, isNull);
        expect(afterEdit['u-ayse']!.version, 2);

        expect(afterEdit['u-fatma']!.id, fatmaObId);
        expect(afterEdit['u-fatma']!.status, ObligationStatus.cancelled);

        expect(afterEdit['u-can']!.status, ObligationStatus.pendingApproval);
        expect(afterEdit['u-can']!.cents, 25000);

        // Two-sided payment confirmation:
        // Creditor cannot mark paid.
        await expectLater(
          repo.markObligationPaid(obligationId: mehmetObId),
          throwsA(isA<SharedLedgerException>()),
        );

        // Mehmet marks paid -> payment_pending.
        repo.switchUser('u-mehmet');
        await repo.markObligationPaid(
          obligationId: mehmetObId,
          note: 'FAST ile gönderdim',
        );

        // Debtor cannot self-confirm payment.
        await expectLater(
          repo.confirmObligationPayment(obligationId: mehmetObId, confirm: true),
          throwsA(isA<SharedLedgerException>()),
        );

        // Ahmet rejects ("Almadım") -> back to active with reason.
        repo.switchUser('u-ahmet');
        await repo.confirmObligationPayment(
          obligationId: mehmetObId,
          confirm: false,
          reason: 'Hesapta görünmüyor',
        );
        var mehmetOb = (await repo.fetchOverview()).obligations.firstWhere(
          (o) => o.id == mehmetObId,
        );
        expect(mehmetOb.status, ObligationStatus.active);
        expect(mehmetOb.paymentMarkedAt, isNull);
        expect(mehmetOb.disputeReason, 'Hesapta görünmüyor');

        // Mehmet marks paid again -> Ahmet confirms ("Teslim aldım") -> settled.
        repo.switchUser('u-mehmet');
        await repo.markObligationPaid(
          obligationId: mehmetObId,
          note: 'Dekont paylaşıldı',
        );
        repo.switchUser('u-ahmet');
        await repo.confirmObligationPayment(
          obligationId: mehmetObId,
          confirm: true,
        );
        ahmetOverview = await repo.fetchOverview();
        mehmetOb = ahmetOverview.obligations.firstWhere(
          (o) => o.id == mehmetObId,
        );
        expect(mehmetOb.status, ObligationStatus.settled);
        expect(mehmetOb.settledAt, isNotNull);
        expect(
          ahmetOverview.balanceSummary(groupId: group.id).settledReceivableCents,
          30000,
        );

        // Settled share protection: cannot change Mehmet's amount, remove him, or change payer.
        await expectLater(
          repo.updateGroupExpense(
            expenseId: exp.id,
            title: 'Akşam yemeği',
            totalCents: 120000,
            expenseDate: '27/12/2026',
            payerId: 'u-ahmet',
            splitMode: SplitMode.custom,
            shares: const [
              ExpenseShareInput(userId: 'u-ahmet', cents: 50000),
              ExpenseShareInput(userId: 'u-mehmet', cents: 25000),
              ExpenseShareInput(userId: 'u-ayse', cents: 20000),
              ExpenseShareInput(userId: 'u-can', cents: 25000),
            ],
          ),
          throwsA(isA<SharedLedgerException>()),
        );
        await expectLater(
          repo.updateGroupExpense(
            expenseId: exp.id,
            title: 'Akşam yemeği',
            totalCents: 90000,
            expenseDate: '27/12/2026',
            payerId: 'u-ahmet',
            splitMode: SplitMode.custom,
            shares: const [
              ExpenseShareInput(userId: 'u-ahmet', cents: 45000),
              ExpenseShareInput(userId: 'u-ayse', cents: 20000),
              ExpenseShareInput(userId: 'u-can', cents: 25000),
            ],
          ),
          throwsA(isA<SharedLedgerException>()),
        );
        await expectLater(
          repo.updateGroupExpense(
            expenseId: exp.id,
            title: 'Akşam yemeği',
            totalCents: 120000,
            expenseDate: '27/12/2026',
            payerId: 'u-ayse',
            splitMode: SplitMode.custom,
            shares: const [
              ExpenseShareInput(userId: 'u-ahmet', cents: 45000),
              ExpenseShareInput(userId: 'u-mehmet', cents: 30000),
              ExpenseShareInput(userId: 'u-ayse', cents: 20000),
              ExpenseShareInput(userId: 'u-can', cents: 25000),
            ],
          ),
          throwsA(isA<SharedLedgerException>()),
        );
      },
    );
  });

  group('Individual mutual debt workflow', () {
    late InMemorySharedRepository repo;

    setUp(() {
      repo = InMemorySharedRepository(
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
        initialUserId: 'u-ahmet',
      );
    });

    test(
      'lookup by userCode/email, self-block, both directions, edit re-approval, cancel rules and settlement',
      () async {
        // Lookup by userCode (case-insensitive) and email.
        final byCode = await repo.lookupUser('pd-mehmt2');
        expect(byCode.userId, 'u-mehmet');
        expect(byCode.displayName, 'Mehmet');

        final byEmail = await repo.lookupUser('AYSE@example.com');
        expect(byEmail.userId, 'u-ayse');

        // Self lookup and self mutual debt are blocked.
        await expectLater(
          repo.lookupUser('PD-AHMET1'),
          throwsA(isA<SharedLedgerException>()),
        );
        await expectLater(
          repo.lookupUser('ahmet@example.com'),
          throwsA(isA<SharedLedgerException>()),
        );
        await expectLater(
          repo.createMutualDebt(
            counterpartyId: 'u-ahmet',
            cents: 50000,
            description: 'Kendime borç',
            dueDate: '30/12/2026',
            creatorIsCreditor: true,
          ),
          throwsA(isA<SharedLedgerException>()),
        );

        // Direction 1: Ahmet is creditor (500 TL receivable from Mehmet).
        final receivableId = await repo.createMutualDebt(
          counterpartyId: 'u-mehmet',
          cents: 50000,
          description: 'Konser bileti',
          dueDate: '30/12/2026',
          creatorIsCreditor: true,
        );

        // Direction 2: Ahmet is debtor (200 TL payable to Ayşe).
        final payableId = await repo.createMutualDebt(
          counterpartyId: 'u-ayse',
          cents: 20000,
          description: 'Kitap siparişi',
          dueDate: '31/12/2026',
          creatorIsCreditor: false,
        );

        // Mehmet approves receivable -> both sides see synchronized active balance.
        repo.switchUser('u-mehmet');
        await repo.respondObligation(obligationId: receivableId, approve: true);

        // Ayşe approves payable -> both sides see synchronized active balance.
        repo.switchUser('u-ayse');
        await repo.respondObligation(obligationId: payableId, approve: true);

        repo.switchUser('u-ahmet');
        final ahmetView = await repo.fetchOverview();
        final ahmetSum = ahmetView.balanceSummary();
        expect(ahmetSum.activeReceivableCents, 50000);
        expect(ahmetSum.activePayableCents, 20000);
        expect(ahmetSum.netActiveCents, 30000);

        repo.switchUser('u-mehmet');
        final mehmetView = await repo.fetchOverview();
        expect(mehmetView.balanceSummary().activePayableCents, 50000);
        expect(
          mehmetView.obligations
              .firstWhere((o) => o.id == receivableId)
              .isDebtor('u-mehmet'),
          isTrue,
        );

        repo.switchUser('u-ayse');
        final ayseView = await repo.fetchOverview();
        expect(ayseView.balanceSummary().activeReceivableCents, 20000);
        expect(
          ayseView.obligations
              .firstWhere((o) => o.id == payableId)
              .isCreditor('u-ayse'),
          isTrue,
        );

        // Active obligation cannot be cancelled unilaterally.
        repo.switchUser('u-ahmet');
        await expectLater(
          repo.cancelObligation(receivableId),
          throwsA(isA<SharedLedgerException>()),
        );

        // Editing an active mutual debt moves it back to pending_approval for counterparty.
        await repo.updateMutualDebt(
          obligationId: receivableId,
          cents: 45000,
          description: 'Konser bileti (indirimli)',
          dueDate: '30/12/2026',
        );
        final editedOb = (await repo.fetchOverview()).obligations.firstWhere(
          (o) => o.id == receivableId,
        );
        expect(editedOb.status, ObligationStatus.pendingApproval);
        expect(editedOb.previousCents, 50000);
        expect(editedOb.cents, 45000);
        expect(editedOb.approvalRequiredBy, 'u-mehmet');
        expect(editedOb.version, 2);

        // Creator cannot approve their own edit.
        await expectLater(
          repo.respondObligation(obligationId: receivableId, approve: true),
          throwsA(isA<SharedLedgerException>()),
        );

        // Mehmet approves edit -> active again -> marks paid -> Ahmet confirms -> settled.
        repo.switchUser('u-mehmet');
        await repo.respondObligation(obligationId: receivableId, approve: true);
        await repo.markObligationPaid(
          obligationId: receivableId,
          note: 'Elden ödendi',
        );
        repo.switchUser('u-ahmet');
        await repo.confirmObligationPayment(
          obligationId: receivableId,
          confirm: true,
        );
        final settledOb = (await repo.fetchOverview()).obligations.firstWhere(
          (o) => o.id == receivableId,
        );
        expect(settledOb.status, ObligationStatus.settled);
        expect(settledOb.settledAt, isNotNull);

        // Pending and disputed mutual requests CAN be cancelled by their creator.
        final pendingId = await repo.createMutualDebt(
          counterpartyId: 'u-mehmet',
          cents: 10000,
          description: 'Yanlış kayıt',
          dueDate: '30/12/2026',
          creatorIsCreditor: true,
        );
        repo.switchUser('u-mehmet');
        await expectLater(
          repo.cancelObligation(pendingId),
          throwsA(isA<SharedLedgerException>()),
        );
        repo.switchUser('u-ahmet');
        await repo.cancelObligation(pendingId);
        expect(
          (await repo.fetchOverview()).obligations
              .firstWhere((o) => o.id == pendingId)
              .status,
          ObligationStatus.cancelled,
        );

        final disputedId = await repo.createMutualDebt(
          counterpartyId: 'u-mehmet',
          cents: 15000,
          description: 'Taksi',
          dueDate: '30/12/2026',
          creatorIsCreditor: true,
        );
        repo.switchUser('u-mehmet');
        await repo.respondObligation(
          obligationId: disputedId,
          approve: false,
          reason: 'Ben binmedim',
        );
        repo.switchUser('u-ahmet');
        await repo.cancelObligation(disputedId);
        expect(
          (await repo.fetchOverview()).obligations
              .firstWhere((o) => o.id == disputedId)
              .status,
          ObligationStatus.cancelled,
        );
      },
    );
  });

  group('Group leaving, admin handover and user isolation', () {
    test(
      'blocks leaving with open debt, hands over admin role on leave, and isolates unrelated users',
      () async {
        var clock = DateTime.utc(2026, 12, 27, 10, 0);
        final repo = InMemorySharedRepository(
          now: () => clock,
          users: const [
            InMemorySharedUser(
              userId: 'u-admin',
              email: 'admin@example.com',
              displayName: 'Admin',
              userCode: 'PD-ADMIN1',
            ),
            InMemorySharedUser(
              userId: 'u-first',
              email: 'first@example.com',
              displayName: 'İlk Üye',
              userCode: 'PD-FIRST2',
            ),
            InMemorySharedUser(
              userId: 'u-second',
              email: 'second@example.com',
              displayName: 'İkinci Üye',
              userCode: 'PD-SECND3',
            ),
            InMemorySharedUser(
              userId: 'u-outsider',
              email: 'outsider@example.com',
              displayName: 'Dış Kullanıcı',
              userCode: 'PD-OUTSR4',
            ),
          ],
          initialUserId: 'u-admin',
        );

        final group = await repo.createGroup(name: 'Ev Grubu');
        final code = group.activeInvite!.code;

        clock = clock.add(const Duration(minutes: 5));
        repo.switchUser('u-first');
        await repo.joinGroupByCode(code);

        clock = clock.add(const Duration(minutes: 5));
        repo.switchUser('u-second');
        await repo.joinGroupByCode(code);

        // Create an expense between admin and first member.
        repo.switchUser('u-admin');
        await repo.createGroupExpense(
          groupId: group.id,
          title: 'Fatura',
          totalCents: 60000,
          expenseDate: '27/12/2026',
          payerId: 'u-admin',
          splitMode: SplitMode.equal,
          shares: const [
            ExpenseShareInput(userId: 'u-admin', cents: 30000),
            ExpenseShareInput(userId: 'u-first', cents: 30000),
          ],
        );

        // Neither admin nor first member can leave while obligation is unresolved.
        await expectLater(
          repo.leaveGroup(group.id),
          throwsA(isA<SharedLedgerException>()),
        );
        repo.switchUser('u-first');
        await expectLater(
          repo.leaveGroup(group.id),
          throwsA(isA<SharedLedgerException>()),
        );

        // Outsider cannot see group, obligations, events, or mutate anything in the group.
        repo.switchUser('u-outsider');
        final outsiderView = await repo.fetchOverview();
        expect(outsiderView.groups, isEmpty);
        expect(outsiderView.obligations, isEmpty);
        expect(outsiderView.events, isEmpty);
        await expectLater(
          repo.createGroupExpense(
            groupId: group.id,
            title: 'İzinsiz',
            totalCents: 10000,
            expenseDate: '27/12/2026',
            payerId: 'u-outsider',
            splitMode: SplitMode.equal,
            shares: const [
              ExpenseShareInput(userId: 'u-outsider', cents: 10000),
            ],
          ),
          throwsA(isA<SharedLedgerException>()),
        );

        // Settle the obligation between admin and first member.
        repo.switchUser('u-first');
        final obId = (await repo.fetchOverview()).obligations.single.id;
        await repo.respondObligation(obligationId: obId, approve: true);
        await repo.markObligationPaid(obligationId: obId);
        repo.switchUser('u-admin');
        await repo.confirmObligationPayment(obligationId: obId, confirm: true);

        // Admin leaves -> oldest remaining member (u-first) becomes admin.
        await repo.leaveGroup(group.id);
        expect((await repo.fetchOverview()).groups, isEmpty);

        repo.switchUser('u-first');
        final firstAfter = (await repo.fetchOverview()).groupById(group.id)!;
        expect(firstAfter.isAdmin, isTrue);
        expect(firstAfter.members.length, 2);

        // Remaining members leave -> group is archived and invite becomes invalid.
        await repo.leaveGroup(group.id);
        repo.switchUser('u-second');
        expect((await repo.fetchOverview()).groupById(group.id)!.isAdmin, isTrue);
        await repo.leaveGroup(group.id);
        expect((await repo.fetchOverview()).groups, isEmpty);

        repo.switchUser('u-outsider');
        await expectLater(
          repo.joinGroupByCode(code),
          throwsA(isA<SharedLedgerException>()),
        );
      },
    );

    test('simulateSchemaNotDeployed surfaces typed exception cleanly', () async {
      final repo = InMemorySharedRepository(
        users: const [
          InMemorySharedUser(
            userId: 'u-1',
            email: 'u1@example.com',
            displayName: 'Test',
          ),
        ],
        initialUserId: 'u-1',
        simulateSchemaNotDeployed: true,
      );
      await expectLater(
        repo.fetchOverview(),
        throwsA(
          isA<SharedLedgerException>().having(
            (e) => e.schemaNotDeployed,
            'schemaNotDeployed',
            isTrue,
          ),
        ),
      );
    });
  });

  group('Hidden display name limit and watchChanges stream', () {
    test(
      'enforces hidden 10 display name changes, ignores repeats, and resets via adminResetDisplayNameLimit',
      () async {
        final repo = InMemorySharedRepository(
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
          ],
          initialUserId: 'u-ahmet',
        );

        // Repeating the exact same name (with or without padding spaces) does not consume quota.
        for (var i = 0; i < 4; i++) {
          final same = await repo.updateDisplayName('  Ahmet  ');
          expect(same.displayName, 'Ahmet');
        }

        // 10 distinct changes succeed (with repeated names in between).
        for (var i = 1; i <= 10; i++) {
          final updated = await repo.updateDisplayName('Ahmet $i');
          expect(updated.displayName, 'Ahmet $i');
          final repeat = await repo.updateDisplayName('Ahmet $i');
          expect(repeat.displayName, 'Ahmet $i');
        }

        // 11th distinct change throws SharedLedgerException.
        await expectLater(
          repo.updateDisplayName('Ahmet 11'),
          throwsA(
            isA<SharedLedgerException>().having(
              (e) => e.message,
              'message',
              contains('sınırına ulaştınız'),
            ),
          ),
        );

        // Submitting the current name again still succeeds without error.
        expect((await repo.updateDisplayName('Ahmet 10')).displayName, 'Ahmet 10');

        // Limit is per-user: Mehmet is unaffected.
        repo.switchUser('u-mehmet');
        expect((await repo.updateDisplayName('Mehmet Yeni')).displayName, 'Mehmet Yeni');

        // Admin resets only u-ahmet -> Ahmet can change display name again!
        repo.adminResetDisplayNameLimit('u-ahmet');
        repo.switchUser('u-ahmet');
        final afterReset = await repo.updateDisplayName('Ahmet 11');
        expect(afterReset.displayName, 'Ahmet 11');

        // Exhaust Mehmet's remaining 9 changes, confirm block, then test global reset.
        repo.switchUser('u-mehmet');
        for (var i = 2; i <= 10; i++) {
          await repo.updateDisplayName('Mehmet $i');
        }
        await expectLater(
          repo.updateDisplayName('Mehmet 11'),
          throwsA(isA<SharedLedgerException>()),
        );

        repo.adminResetDisplayNameLimit();
        expect(
          (await repo.updateDisplayName('Mehmet 11')).displayName,
          'Mehmet 11',
        );
      },
    );

    test(
      'watchChanges emits immediately on approve, dispute, payment mark, and payment confirm',
      () async {
        final repo = InMemorySharedRepository(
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
          ],
          initialUserId: 'u-ahmet',
        );

        var events = 0;
        final sub = repo.watchChanges().listen((_) => events++);
        addTearDown(sub.cancel);

        Future<void> flush() => Future<void>.delayed(Duration.zero);

        // No-op display name update does not emit a spurious notification.
        await repo.updateDisplayName('Ahmet');
        await flush();
        expect(events, 0);

        // Create two mutual debts.
        final obApprove = await repo.createMutualDebt(
          counterpartyId: 'u-mehmet',
          cents: 40000,
          description: 'Bilet',
          dueDate: '30/12/2026',
          creatorIsCreditor: true,
        );
        await flush();
        expect(events, 1);

        final obDispute = await repo.createMutualDebt(
          counterpartyId: 'u-mehmet',
          cents: 15000,
          description: 'Taksi',
          dueDate: '30/12/2026',
          creatorIsCreditor: true,
        );
        await flush();
        expect(events, 2);

        // Approve emits notification.
        repo.switchUser('u-mehmet');
        await repo.respondObligation(obligationId: obApprove, approve: true);
        await flush();
        expect(events, 3);

        // Dispute emits notification.
        await repo.respondObligation(
          obligationId: obDispute,
          approve: false,
          reason: 'Tutar farklı',
        );
        await flush();
        expect(events, 4);

        // Mark paid emits notification.
        await repo.markObligationPaid(obligationId: obApprove, note: 'FAST');
        await flush();
        expect(events, 5);

        // Confirm payment emits notification.
        repo.switchUser('u-ahmet');
        await repo.confirmObligationPayment(
          obligationId: obApprove,
          confirm: true,
        );
        await flush();
        expect(events, 6);
      },
    );
  });
}
