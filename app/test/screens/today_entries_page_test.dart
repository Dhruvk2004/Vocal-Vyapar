// S29's own states: no entries yet, a failed load, and the count line.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/ledger/ledger_reads.dart';
import 'package:vocal_vyapar/ledger/sample_ledger.dart';
import 'package:vocal_vyapar/ledger/today_loader.dart';
import 'package:vocal_vyapar/screens/entries/today_entries_page.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

class ListReads implements LedgerReads {
  ListReads(this.answer);

  Future<List<LedgerEntry>> Function() answer;

  @override
  bool get isSample => false;

  @override
  Future<List<LedgerEntry>> todayEntries() => answer();

  @override
  Future<TodaySummary> todaySummary() => throw UnimplementedError();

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

void main() {
  Future<void> pump(WidgetTester tester, ListReads reads) async {
    final today = TodayLoader(reads, role: ShopRole.helper);
    addTearDown(today.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSaafTheme(),
        home: TodayEntriesPage(today: today, showEnteredBy: false),
      ),
    );
    await today.load();
    await tester.pumpAndSettle();
  }

  testWidgets('no entries yet', (tester) async {
    await pump(tester, ListReads(() async => []));
    expect(find.text('No entries yet today.'), findsOneWidget);
    expect(find.text('My entries today'), findsOneWidget);
  });

  testWidgets('a failure says why', (tester) async {
    await pump(
      tester,
      ListReads(() async => throw const LedgerReadException('unreachable')),
    );
    expect(find.textContaining('Can’t reach the server'), findsOneWidget);
    expect(find.byType(FullEntryRow), findsNothing);
  });

  test('the count line names only the statuses there are', () {
    final all = SampleLedgerReads.entries(DateTime(2026, 12, 3));
    expect(entryCounts(all), '4 saved · 1 waiting · 1 rejected · 1 undone');
    expect(
      entryCounts(all.where((e) => e.status == EntryStatus.saved).toList()),
      '4 saved',
    );
    expect(entryCounts([]), '');
  });
}
