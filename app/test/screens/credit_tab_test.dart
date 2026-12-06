// The owner's Credit tab (S26): the total with how many are over their limit, customers highest
// due first, the over-limit and paid-today notes, the limit bar, an empty shop, a failed load and
// pull to retry, and the payment mic.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/ledger/ledger_reads.dart';
import 'package:vocal_vyapar/ledger/read_loader.dart';
import 'package:vocal_vyapar/ledger/sample_ledger.dart';
import 'package:vocal_vyapar/screens/credit/credit_tab.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

/// The sample list, shuffled, so the tab has to order it.
const shuffled = CreditList(
  totalDue: '1520.00',
  customersWithDues: 5,
  overLimit: 1,
  customers: [
    CreditCustomer(name: 'Ravi anna', due: '80.00', limit: '300.00'),
    CreditCustomer(
      name: 'Khan bhai',
      due: '210.00',
      limit: '800.00',
      receivedToday: '100.00',
    ),
    CreditCustomer(
      name: 'Pappu',
      due: '650.00',
      limit: '500.00',
      overBy: '150.00',
    ),
    CreditCustomer(name: 'Meena didi', due: '240.00', limit: '1000.00'),
    CreditCustomer(name: 'Lakshmi garu', due: '340.00', limit: '600.00'),
  ],
);

void main() {
  Future<ReadLoader<CreditList>> pump(
    WidgetTester tester,
    Future<CreditList> Function() read, {
    VoidCallback? onSpeak,
    void Function(CreditCustomer)? onShareStatement,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final loader = ReadLoader<CreditList>(
      read,
      isSample: true,
      what: 'the credit list',
    );
    addTearDown(loader.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSaafTheme(),
        home: Scaffold(
          body: CreditTab(
            credit: loader,
            onSpeak: onSpeak,
            onShareStatement: onShareStatement,
          ),
        ),
      ),
    );
    await loader.load();
    await tester.pumpAndSettle();
    return loader;
  }

  testWidgets('each customer with an id has a statement button', (
    tester,
  ) async {
    final asked = <String>[];
    await pump(
      tester,
      () async => const CreditList(
        totalDue: '250.00',
        customersWithDues: 2,
        overLimit: 0,
        customers: [
          CreditCustomer(
            id: 'c-khan',
            name: 'Khan bhai',
            due: '210.00',
            limit: '250.00',
          ),
          CreditCustomer(name: 'No id', due: '40.00', limit: '100.00'),
        ],
      ),
      onShareStatement: (c) => asked.add(c.name),
    );
    final buttons = find.byTooltip('Share statement (PDF)');
    expect(buttons, findsOneWidget);
    await tester.tap(buttons);
    expect(asked, ['Khan bhai']);
  });

  testWidgets('no statement buttons without the handler', (tester) async {
    await pump(tester, () async => shuffled);
    expect(find.byTooltip('Share statement (PDF)'), findsNothing);
  });

  testWidgets('the total, how many owe, and how many are over the limit', (
    tester,
  ) async {
    await pump(tester, () async => shuffled);
    expect(find.text('Total credit due'), findsOneWidget);
    expect(find.text('₹1,520'), findsOneWidget);
    expect(find.text('5 customers'), findsOneWidget);
    expect(find.text('1 over limit'), findsOneWidget);
  });

  testWidgets('highest due first, with the limit and what’s over or paid', (
    tester,
  ) async {
    await pump(tester, () async => shuffled, size: const Size(390, 1400));
    final names = tester
        .widgetList<CreditRow>(find.byType(CreditRow))
        .map((r) => r.customer.name)
        .toList();
    expect(names, [
      'Pappu',
      'Lakshmi garu',
      'Meena didi',
      'Khan bhai',
      'Ravi anna',
    ]);
    expect(find.text('Highest due first'), findsOneWidget);
    expect(find.text('limit ₹500'), findsOneWidget);
    expect(find.text('₹150 over'), findsOneWidget);
    expect(find.text('₹100 received today'), findsOneWidget);
    expect(find.text('PA'), findsOneWidget);
    expect(find.text('LG'), findsOneWidget);
  });

  testWidgets('no one owes anything', (tester) async {
    await pump(
      tester,
      () async => const CreditList(
        totalDue: '0.00',
        customersWithDues: 0,
        overLimit: 0,
        customers: [],
      ),
    );
    expect(find.text('No one owes anything right now.'), findsOneWidget);
    expect(find.textContaining('over limit'), findsNothing);
  });

  testWidgets('a failure says why; pulling down tries again', (tester) async {
    Object? error = const LedgerReadException('unreachable');
    await pump(tester, () async {
      if (error case final e?) throw e;
      return shuffled;
    });
    expect(find.textContaining('Can’t reach the server'), findsOneWidget);

    error = null;
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining('Can’t reach the server'), findsNothing);
    expect(find.byType(CreditRow), findsWidgets);
  });

  testWidgets(
    'the payment mic opens the counter; none without the token route',
    (tester) async {
      var spoke = 0;
      await pump(tester, () async => shuffled, onSpeak: () => spoke++);
      expect(find.textContaining('Got a payment?'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Speak, record a payment'));
      expect(spoke, 1);

      await pump(tester, () async => shuffled);
      expect(find.textContaining('Got a payment?'), findsNothing);
    },
  );

  testWidgets('fits a small phone', (tester) async {
    await pump(tester, () async => shuffled, size: const Size(360, 640));
    expect(tester.takeException(), isNull);
  });

  group('limit bar', () {
    Future<void> bar(WidgetTester tester, String due, String limit) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                child: LimitBar(due: due, limit: limit),
              ),
            ),
          ),
        );

    double greenWidth(WidgetTester tester) => tester
        .widgetList<Container>(
          find.descendant(
            of: find.byType(LimitBar),
            matching: find.byType(Container),
          ),
        )
        .map((c) => tester.getSize(find.byWidget(c)).width)
        .reduce((a, b) => a < b ? a : b);

    testWidgets('under the limit: the due’s share of it', (tester) async {
      await bar(tester, '240.00', '1000.00');
      expect(greenWidth(tester), closeTo(48, 0.5));
    });

    testWidgets('over the limit: the limit’s share of the due, and a mark', (
      tester,
    ) async {
      await bar(tester, '650.00', '500.00');
      expect(find.byType(Positioned), findsOneWidget);
    });

    testWidgets('no limit: no bar', (tester) async {
      await bar(tester, '80.00', '0.00');
      expect(find.byType(Container), findsNothing);
    });
  });

  test('initials', () {
    expect(initials('Lakshmi garu'), 'LG');
    expect(initials('Pappu'), 'PA');
    expect(initials('  '), '?');
    expect(initials('A'), 'A');
  });

  test('the sample list is ordered and adds up as the summary says', () {
    final c = SampleLedgerReads.credit;
    expect(byHighestDue(c.customers).first.name, 'Pappu');
    expect(c.customers.where((x) => x.overBy != null), hasLength(c.overLimit));
    expect(c.customers, hasLength(c.customersWithDues));
  });
}
