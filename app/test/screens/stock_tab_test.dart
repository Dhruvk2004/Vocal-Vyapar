// The owner's Stock tab (S27): oversold and out first (red), then low (amber), then the rest; the
// counts on top; quantities as sent with a real minus; an all-OK shop; a failed load and pull to
// retry; and the new-stock mic.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/ledger/ledger_reads.dart';
import 'package:vocal_vyapar/ledger/read_loader.dart';
import 'package:vocal_vyapar/ledger/sample_ledger.dart';
import 'package:vocal_vyapar/screens/home/home_parts.dart';
import 'package:vocal_vyapar/screens/stock/stock_tab.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

const allOk = [
  StockItem(
    name: 'Parle-G',
    left: '25',
    reorderLevel: '10',
    status: StockStatus.ok,
  ),
  StockItem(
    name: 'Lays',
    left: '20',
    reorderLevel: '8',
    status: StockStatus.ok,
  ),
];

void main() {
  Future<void> pump(
    WidgetTester tester,
    Future<List<StockItem>> Function() read, {
    VoidCallback? onSpeak,
    Size size = const Size(390, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final loader = ReadLoader<List<StockItem>>(
      read,
      isSample: true,
      what: 'the stock list',
    );
    addTearDown(loader.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSaafTheme(),
        home: Scaffold(
          body: StockTab(stock: loader, onSpeak: onSpeak),
        ),
      ),
    );
    await loader.load();
    await tester.pumpAndSettle();
  }

  testWidgets('needs-a-look first: oversold, then low; then the rest', (
    tester,
  ) async {
    await pump(tester, () async => SampleLedgerReads.stock);

    final cards = tester
        .widgetList<StockAlertCard>(find.byType(StockAlertCard))
        .map((c) => c.item.name)
        .toList();
    expect(cards, ['Amul Taaza 500ml', 'Water bottle 1L', 'Maggi']);
    expect(find.text('Oversold · please recount'), findsOneWidget);
    expect(find.text('−1'), findsOneWidget, reason: 'a real minus sign');
    expect(find.text('Low · reorder at 6'), findsNWidgets(2));
    expect(find.text('All others OK'), findsOneWidget);
    for (final name in ['Parle-G', 'Rice 5 kg', 'Tata Namak 1kg', 'Lays']) {
      expect(find.textContaining(name, findRichText: true), findsOneWidget);
    }
    // Every row says its reorder level (3 alert cards + 4 OK rows), so "5 left" under
    // "All others OK" reads right.
    expect(
      find.textContaining('reorder at', findRichText: true),
      findsNWidgets(7),
    );
  });

  testWidgets('the counts on top', (tester) async {
    await pump(tester, () async => SampleLedgerReads.stock);
    expect(find.text('Low stock'), findsOneWidget);
    expect(find.text('1 to recount'), findsOneWidget);
    expect(find.text('2 low'), findsOneWidget);
    expect(find.textContaining(' out'), findsNothing);
  });

  testWidgets('out at zero says so, and counts as out', (tester) async {
    await pump(
      tester,
      () async => const [
        StockItem(
          name: 'Anda',
          left: '0',
          reorderLevel: '12',
          status: StockStatus.out,
        ),
        ...allOk,
      ],
    );
    expect(find.text('Out of stock'), findsOneWidget);
    expect(find.text('1 out'), findsOneWidget);
    expect(find.textContaining('recount'), findsNothing);
  });

  testWidgets('nothing low: all stock OK, no counts', (tester) async {
    await pump(tester, () async => allOk);
    expect(find.text('All stock OK'), findsOneWidget);
    expect(find.text('Low stock'), findsNothing);
    expect(find.text('Stock'), findsOneWidget);
    expect(find.byType(StockAlertCard), findsNothing);
    expect(find.textContaining(' low'), findsNothing);
  });

  testWidgets('no products yet', (tester) async {
    await pump(tester, () async => const []);
    expect(find.text('No products yet.'), findsOneWidget);
  });

  testWidgets('a failure says why; pulling down tries again', (tester) async {
    Object? error = const LedgerReadException('unreachable');
    await pump(tester, () async {
      if (error case final e?) throw e;
      return SampleLedgerReads.stock;
    }, size: const Size(390, 844));
    expect(find.textContaining('Can’t reach the server'), findsOneWidget);

    error = null;
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining('Can’t reach the server'), findsNothing);
    expect(find.byType(StockAlertCard), findsWidgets);
  });

  testWidgets('the new-stock mic; none without the token route', (
    tester,
  ) async {
    var spoke = 0;
    await pump(tester, () async => allOk, onSpeak: () => spoke++);
    expect(find.textContaining('New stock?'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Speak, add new stock'));
    expect(spoke, 1);

    await pump(tester, () async => allOk);
    expect(find.textContaining('New stock?'), findsNothing);
  });

  testWidgets('the new-stock example names a seed product (contract 5)', (
    tester,
  ) async {
    await pump(tester, () async => allOk, onSpeak: () {});
    final seed =
        jsonDecode(File('../contracts/seed/demo_shop.json').readAsStringSync())
            as Map<String, dynamic>;
    final aliases = [
      for (final p in seed['products'] as List)
        ...((p['aliases'] as Map)['latin'] as List).cast<String>(),
    ];
    final hint = tester
        .widget<SayHint>(find.byType(SayHint))
        .example
        .toLowerCase();
    final words = RegExp(
      r'[a-z][a-z -]*[a-z]',
    ).allMatches(hint).map((m) => m[0]!.replaceAll(RegExp(r'\s*aaye$'), ''));
    expect(words.any(aliases.contains), isTrue, reason: hint);
  });

  testWidgets('fits a small phone', (tester) async {
    await pump(
      tester,
      () async => SampleLedgerReads.stock,
      onSpeak: () {},
      size: const Size(360, 640),
    );
    expect(tester.takeException(), isNull);
  });

  test('oversold is a count below zero', () {
    const s = StockItem(
      name: 'x',
      left: '-1',
      reorderLevel: '6',
      status: StockStatus.out,
    );
    expect(s.oversold, isTrue);
    expect(allOk.first.oversold, isFalse);
  });
}
