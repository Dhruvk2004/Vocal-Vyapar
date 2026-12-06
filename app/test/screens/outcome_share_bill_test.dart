// The counter's "Saved" card offers the bill as a PDF right after the sale (6 Dec), not for a
// payment, and not without a handler.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/screens/counter/outcome_card.dart';
import 'package:vocal_vyapar/state/call_state.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

DraftSnapshot bill(String intent) => DraftSnapshot.fromJson({
  'draft_id': 'd-1',
  'intent': intent,
  'customer': {'id': 'c-meena', 'name': 'Meena didi'},
  'items': intent == 'sale'
      ? [
          {
            'product_id': 'p-1',
            'name': 'Parle-G',
            'qty': 5,
            'unit_price': '10.00',
            'line_total': '50.00',
          },
        ]
      : [],
  'total': '50.00',
  'payment': 'cash',
  'missing': <String>[],
  'status': 'saved',
});

SavedOutcome saved(String intent) => SavedOutcome(
  draftId: 'd-1',
  bill: bill(intent),
  saved: const SavedEntry(
    draftId: 'd-1',
    txnId: 't-42',
    total: '50.00',
    payment: 'cash',
    warnings: [],
    customerBalance: '550.00',
  ),
);

Future<void> pump(
  WidgetTester tester,
  CardOutcome outcome,
  Future<void> Function(String)? onShareBill,
) => tester.pumpWidget(
  MaterialApp(
    theme: buildSaafTheme(),
    home: Scaffold(
      body: SingleChildScrollView(
        child: OutcomeCard(outcome: outcome, onShareBill: onShareBill),
      ),
    ),
  ),
);

void main() {
  testWidgets('a saved sale: Share bill sends its entry id', (tester) async {
    final asked = <String>[];
    await pump(tester, saved('sale'), (id) async => asked.add(id));
    await tester.tap(find.text('Share bill (PDF)'));
    expect(asked, ['t-42']);
  });

  testWidgets('a saved payment has no bill to share', (tester) async {
    await pump(tester, saved('payment'), (_) async {});
    expect(find.text('Share bill (PDF)'), findsNothing);
    expect(find.text('Received'), findsOneWidget);
  });

  testWidgets('no button without a handler (replay)', (tester) async {
    await pump(tester, saved('sale'), null);
    expect(find.text('Share bill (PDF)'), findsNothing);
  });
}
