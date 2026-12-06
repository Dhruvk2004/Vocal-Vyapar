// The homes' data: the sample reads (owner sees the shop, a helper only their own entries, the
// summary is the owner's) and the loader (loading, a failure with nothing on screen, a failed
// refresh keeping the old list, a late answer ignored).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/ledger/approvals.dart';
import 'package:vocal_vyapar/ledger/ledger_reads.dart';
import 'package:vocal_vyapar/ledger/sample_ledger.dart';
import 'package:vocal_vyapar/ledger/today_loader.dart';
import 'package:vocal_vyapar/ui/display_format.dart';

/// Reads that answer what the test says, when it says.
class ScriptedReads implements LedgerReads {
  final entryAnswers = <Completer<List<LedgerEntry>>>[];
  Object? summaryError;
  int summaryCalls = 0;

  @override
  bool get isSample => false;

  @override
  Future<List<LedgerEntry>> todayEntries() {
    final c = Completer<List<LedgerEntry>>();
    entryAnswers.add(c);
    return c.future;
  }

  @override
  Future<TodaySummary> todaySummary() async {
    summaryCalls++;
    if (summaryError != null) throw summaryError!;
    return const TodaySummary(
      salesToday: '10.00',
      totalDue: '0.00',
      customersWithDues: 0,
    );
  }

  @override
  Future<CreditList> creditList() => throw UnimplementedError();

  @override
  Future<List<StockItem>> stockList() => throw UnimplementedError();

  @override
  Future<Bill> bill(String entryId) => throw UnimplementedError();

  @override
  Future<CustomerStatement> statement(String customerId) =>
      throw UnimplementedError();
}

final today = DateTime(2026, 12, 3, 15);

void main() {
  group('sample reads', () {
    test(
      'the owner sees the whole shop, newest first, and the summary',
      () async {
        final reads = SampleLedgerReads(role: ShopRole.owner, now: () => today);
        final entries = await reads.todayEntries();

        expect(reads.isSample, isTrue);
        expect(entries.map((e) => e.enteredBy).toSet(), {
          SampleLedgerReads.owner,
          SampleLedgerReads.helper,
        });
        for (var i = 1; i < entries.length; i++) {
          expect(entries[i].time.isBefore(entries[i - 1].time), isTrue);
        }
        expect(entries.every((e) => e.time.day == today.day), isTrue);
        // Every status but expired: the sample's held sale only expires if left unanswered.
        expect(
          EntryStatus.values
              .where((s) => s != EntryStatus.expired)
              .every((s) => entries.any((e) => e.status == s)),
          isTrue,
        );
        expect((await reads.todaySummary()).customersWithDues, 5);
      },
    );

    test('a helper sees only their own entries, and no summary', () async {
      final reads = SampleLedgerReads(role: ShopRole.helper, now: () => today);
      final entries = await reads.todayEntries();

      expect(entries, isNotEmpty);
      expect(
        entries.every((e) => e.enteredBy == SampleLedgerReads.helper),
        isTrue,
      );
      expect(reads.todaySummary, throwsA(isA<LedgerReadException>()));
    });

    test('money stays the decimal strings it was given', () async {
      final entries = await SampleLedgerReads(
        role: ShopRole.owner,
      ).todayEntries();
      expect(
        entries.every((e) => RegExp(r'^\d+\.\d\d$').hasMatch(e.amount)),
        isTrue,
      );
    });
  });

  group('sample approvals', () {
    Future<LedgerEntry> khanBhai(SampleLedgerReads reads) async =>
        (await reads.todayEntries()).singleWhere(
          (e) => e.customer == 'Khan bhai',
        );

    test('the held sale carries its approval until it is answered', () async {
      final approvals = SampleApprovals(now: () => today);
      final reads = SampleLedgerReads(
        role: ShopRole.owner,
        now: () => today,
        approvals: approvals,
      );
      var e = await khanBhai(reads);
      expect(e.status, EntryStatus.pending);
      expect(e.approvalId, SampleApprovals.khanBhai);

      expect(
        await approvals.decide(SampleApprovals.khanBhai, Decision.approve),
        ApprovalStatus.approved,
      );
      e = await khanBhai(reads);
      expect(e.status, EntryStatus.saved);
      expect(e.approvalId, isNull);
      expect(e.amount, '100.00');

      expect(
        await approvals.decide(SampleApprovals.khanBhai, Decision.reject),
        ApprovalStatus.approved,
        reason: 'the first answer stands',
      );
    });

    test('a rejected sale shows as rejected', () async {
      final approvals = SampleApprovals(now: () => today);
      await approvals.decide(SampleApprovals.khanBhai, Decision.reject);
      final e = await khanBhai(
        SampleLedgerReads(
          role: ShopRole.helper,
          now: () => today,
          approvals: approvals,
        ),
      );
      expect(e.status, EntryStatus.rejected);
    });

    test('unknown ids are not found', () async {
      final approvals = SampleApprovals();
      await expectLater(
        approvals.fetch('apr-x'),
        throwsA(isA<ApprovalException>()),
      );
      await expectLater(
        approvals.decide('apr-x', Decision.approve),
        throwsA(isA<ApprovalException>()),
      );
    });

    test('the detail adds up as sent, held 38 s ago', () async {
      final d = await SampleApprovals(
        now: () => today,
      ).fetch(SampleApprovals.khanBhai);
      expect(today.difference(d.heldSince), const Duration(seconds: 38));
      expect(d.status, ApprovalStatus.pending);
      expect(
        [d.limit, d.previousDue, d.thisCredit, d.newDue, d.overBy],
        ['250.00', '210.00', '100.00', '310.00', '60.00'],
      );
    });
  });

  test('sample bills agree with the entries and the credit list', () {
    final entries = {for (final e in SampleLedgerReads.entries(today)) e.id: e};
    final dues = {
      for (final c in SampleLedgerReads.credit.customers) c.name: c.due,
    };
    for (final MapEntry(key: id, value: b) in SampleLedgerReads.bills(
      today,
    ).entries) {
      final e = entries[id]!;
      expect(b.total, e.amount, reason: id);
      expect(b.payment, e.payment, reason: id);
      expect(b.customer, e.customer, reason: id);
      expect(b.items.map((i) => (i.name, i.qty)), [
        for (final i in e.items) (i.name, i.qty),
      ], reason: id);
      // Khan bhai's held sale isn't in the credit list's due until approved.
      if (b.customer case final c? when id != 'txn-0078') {
        expect(b.totalDue, dues[c], reason: id);
      }
      expect(b.thisCredit != null, e.payment == PaymentKind.credit);
    }
  });

  group('loader', () {
    late ScriptedReads reads;

    setUp(() => reads = ScriptedReads());

    test('owner: entries and summary; helper: entries only', () async {
      final owner = TodayLoader(reads, role: ShopRole.owner);
      final loading = owner.load();
      expect(owner.loading, isTrue);
      reads.entryAnswers.last.complete([]);
      await loading;

      expect(owner.loading, isFalse);
      expect(owner.entries, isEmpty);
      expect(owner.summary?.salesToday, '10.00');

      final helper = TodayLoader(reads, role: ShopRole.helper);
      final h = helper.load();
      reads.entryAnswers.last.complete([]);
      await h;
      expect(reads.summaryCalls, 1, reason: 'only the owner asks for it');
      expect(helper.summary, isNull);
    });

    test('a failure with nothing on screen says why', () async {
      final loader = TodayLoader(reads, role: ShopRole.helper);
      final loading = loader.load();
      reads.entryAnswers.last.completeError(
        const LedgerReadException('unreachable'),
      );
      await loading;

      expect(loader.entries, isNull);
      expect(loader.problem, contains('Can’t reach the server'));
    });

    test(
      'a failed refresh keeps the list, and the next one clears the problem',
      () async {
        final loader = TodayLoader(reads, role: ShopRole.owner);
        var l = loader.load();
        reads.entryAnswers.last.complete(SampleLedgerReads.entries(today));
        await l;

        reads.summaryError = Exception('500');
        l = loader.load();
        reads.entryAnswers.last.complete([]);
        await l;
        expect(loader.entries, hasLength(7), reason: 'old list kept');
        expect(loader.problem, isNotNull);

        reads.summaryError = null;
        l = loader.load();
        reads.entryAnswers.last.complete([]);
        await l;
        expect(loader.entries, isEmpty);
        expect(loader.problem, isNull);
      },
    );

    test('an older, slower answer is ignored', () async {
      final loader = TodayLoader(reads, role: ShopRole.helper);
      final first = loader.load();
      final second = loader.load();
      reads.entryAnswers[1].complete([]);
      await second;
      reads.entryAnswers[0].complete(SampleLedgerReads.entries(today));
      await first;

      expect(loader.entries, isEmpty);
    });
  });

  test('entry times on the phone clock', () {
    expect(formatClock(DateTime(2026, 12, 3, 9, 5)), '9:05 am');
    expect(formatClock(DateTime(2026, 12, 3, 12, 0)), '12:00 pm');
    expect(formatClock(DateTime(2026, 12, 3, 0, 30)), '12:30 am');
    expect(formatClock(DateTime(2026, 12, 3, 13, 40)), '1:40 pm');
  });
}
