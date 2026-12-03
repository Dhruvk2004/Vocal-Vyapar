// The homes' data: the sample reads (owner sees the shop, a helper only their own entries, the
// summary is the owner's) and the loader (loading, a failure with nothing on screen, a failed
// refresh keeping the old list, a late answer ignored).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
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
        expect(
          EntryStatus.values.every((s) => entries.any((e) => e.status == s)),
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
