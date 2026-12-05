// The bill card follows where the mic was opened (Home, Credit, Stock) until the draft says what
// it is, and a long bill grows, keeping its total in sight (phone test, 6 Dec 2026).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/screens/counter/bill_card.dart';
import 'package:vocal_vyapar/screens/counter/bill_parts.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';
import 'package:vocal_vyapar/ui/display_format.dart';

import '../support/saaf_fonts.dart';
import 'counter_test_support.dart';

Map<String, dynamic> draftJson({
  String? intent,
  Map<String, dynamic>? customer,
  List<Map<String, dynamic>> items = const [],
  String? total,
  String? payment,
}) => {
  'draft_id': 'd-1',
  'intent': intent,
  'customer': customer,
  'items': items,
  'total': total,
  'payment': payment,
  'missing': <String>[],
  'status': 'filling',
};

const meena = {
  'id': 'c-meena',
  'name': 'Meena didi',
  'due': '550.00',
  'credit_limit': '600.00',
};

Map<String, dynamic> line(int n, {int? qty = 1}) => {
  'product_id': 'p-$n',
  'name': 'Product $n',
  'qty': qty,
  'unit_price': '10.00',
  'line_total': qty == null ? null : '10.00',
};

Future<void> pumpCard(
  WidgetTester tester,
  CounterFocus focus,
  Map<String, dynamic>? draft,
) => tester.pumpWidget(
  MaterialApp(
    theme: buildSaafTheme(),
    home: Scaffold(
      body: SingleChildScrollView(
        child: BillCard(
          draft: draft == null ? null : DraftSnapshot.fromJson(draft),
          focus: focus,
        ),
      ),
    ),
  ),
);

void main() {
  // Real fonts, so line heights and wrapping match the phone.
  setUpAll(loadSaafFonts);

  group('before the draft says what it is', () {
    testWidgets('from Home: a small sale card, no empty rows yet', (
      tester,
    ) async {
      await pumpCard(tester, CounterFocus.sale, null);
      expect(find.text('Current bill'), findsOneWidget);
      expect(find.text('Customer: ?'), findsNothing);
      expect(find.byType(TotalRow), findsNothing);
      expect(tester.getSize(find.byType(BillCard)).height, lessThan(120));
    });

    testWidgets('from Credit: no customer or items asked for', (tester) async {
      await pumpCard(tester, CounterFocus.credit, null);
      expect(find.text('Credit'), findsOneWidget);
      expect(find.text('Customer: ?'), findsNothing);
      expect(find.text('Items: ?'), findsNothing);
      expect(find.byType(TotalRow), findsNothing);
    });

    testWidgets('from Stock: no customer, items or payment asked for', (
      tester,
    ) async {
      await pumpCard(tester, CounterFocus.stock, null);
      expect(find.text('Stock'), findsOneWidget);
      expect(find.text('Customer: ?'), findsNothing);
      expect(find.text('Items: ?'), findsNothing);
      expect(find.byType(PaymentChip), findsNothing);
    });

    testWidgets('Credit: the customer shows once the agent found them', (
      tester,
    ) async {
      await pumpCard(tester, CounterFocus.credit, draftJson(customer: meena));
      expect(find.text('Credit'), findsOneWidget);
      expect(find.text('Meena didi'), findsOneWidget);
      expect(find.text('Items: ?'), findsNothing);
      expect(find.byType(TotalRow), findsNothing);
    });

    testWidgets('Stock: a product shows with no customer row or chip', (
      tester,
    ) async {
      await pumpCard(
        tester,
        CounterFocus.stock,
        draftJson(items: [line(1, qty: null)]),
      );
      expect(
        find.textContaining('Product 1', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Customer: ?'), findsNothing);
      expect(find.byType(PaymentChip), findsNothing);
    });
  });

  testWidgets('the draft wins: a sale from the Stock tab is a sale card', (
    tester,
  ) async {
    await pumpCard(
      tester,
      CounterFocus.stock,
      draftJson(intent: 'sale', items: [line(1)], total: '10.00'),
    );
    expect(find.text('Current bill'), findsOneWidget);
    expect(find.text('Customer: ?'), findsOneWidget);
    expect(find.byType(PaymentChip), findsOneWidget);
  });

  testWidgets('six items on this phone all show, none scrolled away', (
    tester,
  ) async {
    final controller = CallController();
    // The test phone (A015): 1080 × 2400 px at 420 dpi.
    await pumpCounter(tester, controller, size: const Size(411, 914));
    var seq = 0;
    Map<String, dynamic> tool(String id) => {
      'v': 1,
      'type': 'tool',
      'seq': ++seq,
      'ts': '2026-12-06T10:00:00.000Z',
      'session_id': 's-1',
      'turn_id': 't-1',
      'data': {'call_id': id, 'name': 'lookup_product', 'status': 'finished'},
    };
    controller.apply(AgentEvent.fromJson(tool('c-1')));
    controller.apply(
      AgentEvent.fromJson({
        'v': 1,
        'type': 'draft',
        'seq': ++seq,
        'ts': '2026-12-06T10:00:00.000Z',
        'session_id': 's-1',
        'turn_id': 't-1',
        'data': draftJson(
          intent: 'sale',
          customer: meena,
          items: [for (var n = 1; n <= 6; n++) line(n)],
          total: '60.00',
          payment: 'credit',
        ),
      }),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    for (var n = 1; n <= 6; n++) {
      expect(
        find.textContaining('Product $n', findRichText: true).hitTestable(),
        findsOneWidget,
        reason: 'Product $n in sight',
      );
    }
    expect(find.text(formatRupees('60.00')).hitTestable(), findsOneWidget);
  });

  testWidgets('a long bill grows and its total stays in sight', (tester) async {
    final controller = CallController();
    await pumpCounter(tester, controller);
    controller.apply(
      AgentEvent.fromJson({
        'v': 1,
        'type': 'draft',
        'seq': 1,
        'ts': '2026-12-06T10:00:00.000Z',
        'session_id': 's-1',
        'turn_id': 't-1',
        'data': draftJson(
          intent: 'sale',
          customer: meena,
          items: [for (var n = 1; n <= 15; n++) line(n)],
          total: '1234.00',
          payment: 'cash',
        ),
      }),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final card = tester.getSize(find.byType(BillCard));
    expect(card.height, greaterThan(844 * 0.4));
    expect(find.text(formatRupees('1234.00')).hitTestable(), findsOneWidget);
  });
}
