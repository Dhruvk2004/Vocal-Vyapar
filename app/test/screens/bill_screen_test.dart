// A bill (S23) on the sample and on scripted reads: a credit sale with the customer's dues, a
// walk-in cash sale with none, a cash sale to a customer who still owes; Show customer and Back;
// only saved sales have one; loading, a failure and pulling down to try again; a small phone.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/ledger/ledger_reads.dart';
import 'package:vocal_vyapar/ledger/sample_ledger.dart';
import 'package:vocal_vyapar/screens/bill/bill_screen.dart';
import 'package:vocal_vyapar/share/share_pdf.dart';
import 'package:vocal_vyapar/screens/home/home_parts.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

final today = DateTime(2026, 12, 3, 15);

/// The sample's bills, answered when the test says.
class ScriptedBills extends SampleLedgerReads {
  ScriptedBills() : super(role: ShopRole.owner, now: () => today);

  final answers = <Completer<Bill>>[];

  @override
  bool get isSample => false;

  @override
  Future<Bill> bill(String entryId) {
    final c = Completer<Bill>();
    answers.add(c);
    return c.future;
  }
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    String entryId, {
    LedgerReads? reads,
    ShopRole role = ShopRole.owner,
    Size size = const Size(390, 844),
    bool settle = true,
    PdfSharer? share,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final r = reads ?? SampleLedgerReads(role: role, now: () => today);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSaafTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BillScreen(
                  entryId: entryId,
                  reads: r,
                  share: share ?? (_, _) async {},
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      // A spinner never settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  bool enabled(WidgetTester tester, String label) =>
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: find.text(label),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed !=
      null;

  testWidgets('a credit sale: lines, total and the customer’s dues', (
    tester,
  ) async {
    await pump(tester, 'txn-0042');

    expect(find.text(SampleDataNote.text), findsOneWidget);
    expect(find.text('Sharma Kirana Store'), findsOneWidget);
    expect(find.text('Bill · Meena didi'), findsOneWidget);
    expect(find.text('3 Dec 2026, 10:05 am · by Ramu'), findsOneWidget);
    expect(find.textContaining('Water bottle'), findsOneWidget);
    expect(find.textContaining('× 2 @ ₹20'), findsOneWidget);
    expect(find.text('₹40'), findsOneWidget);
    expect(find.textContaining('× 5 @ ₹10'), findsOneWidget);
    expect(find.text('₹50'), findsOneWidget);
    expect(find.text('Bill total'), findsOneWidget);
    expect(find.text('Credit'), findsOneWidget);
    expect(find.text('₹90'), findsNWidgets(2), reason: 'total and credit');
    expect(find.text('Previous due'), findsOneWidget);
    expect(find.text('₹150'), findsOneWidget);
    expect(find.text('+ Credit on this bill'), findsOneWidget);
    expect(find.text('Total due'), findsOneWidget);
    expect(find.text('₹240'), findsOneWidget);
    expect(find.text('Thank you! · Made with Vocal Vyapar'), findsOneWidget);
  });

  testWidgets('a walk-in cash sale has no dues', (tester) async {
    await pump(tester, 'txn-0061');
    expect(find.text('Bill · Cash sale'), findsOneWidget);
    expect(find.text('3 Dec 2026, 10:22 am · by Sharma ji'), findsOneWidget);
    expect(find.text('Cash'), findsOneWidget);
    expect(find.text('₹114'), findsOneWidget);
    expect(find.text('Total due'), findsNothing);
    expect(find.text('Previous due'), findsNothing);
  });

  testWidgets('a cash sale to someone who still owes: their due, no credit', (
    tester,
  ) async {
    await pump(tester, 'txn-0031');
    expect(find.text('Bill · Lakshmi garu'), findsOneWidget);
    expect(find.text('Cash'), findsOneWidget);
    expect(find.text('Previous due'), findsOneWidget);
    expect(find.text('+ Credit on this bill'), findsNothing);
    expect(find.text('₹340'), findsNWidgets(2));
  });

  testWidgets('Show customer: the bill alone; Done comes back', (tester) async {
    await pump(tester, 'txn-0042');
    await tester.tap(find.text('Show customer'));
    await tester.pumpAndSettle();

    expect(find.byType(CustomerBillView), findsOneWidget);
    expect(find.text('₹240'), findsOneWidget);
    expect(find.text(SampleDataNote.text), findsNothing);
    expect(find.text('Back'), findsNothing);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerBillView), findsNothing);
    expect(find.byType(BillScreen), findsOneWidget);
  });

  testWidgets(
    'Share PDF hands a real PDF named for the customer to the share sheet',
    (tester) async {
      final shared = <(Uint8List, String)>[];
      await pump(
        tester,
        'txn-0042',
        share: (bytes, name) async => shared.add((bytes, name)),
      );
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Share PDF'));
        // The PDF is built off the frame clock; give it real time.
        for (var i = 0; i < 50 && shared.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await tester.pump();
      expect(shared, hasLength(1));
      expect(String.fromCharCodes(shared.single.$1.take(5)), '%PDF-');
      expect(shared.single.$2, startsWith('bill-'));
      expect(shared.single.$2, endsWith('.pdf'));
    },
  );

  for (final (id, why) in [
    ('txn-0080', 'rejected'),
    ('txn-0078', 'waiting for the owner'),
    ('txn-0075', 'undone'),
    ('txn-9999', 'unknown'),
  ]) {
    testWidgets('no bill for a sale that is $why', (tester) async {
      await pump(tester, id);
      expect(
        find.text('Couldn’t load this bill. Pull down to try again.'),
        findsOneWidget,
      );
      expect(enabled(tester, 'Show customer'), isFalse);
    });
  }

  testWidgets('a helper gets only their own sales’ bills', (tester) async {
    await pump(tester, 'txn-0042', role: ShopRole.helper);
    expect(find.text('Bill · Meena didi'), findsOneWidget);
  });

  testWidgets('a helper can’t open the owner’s sale', (tester) async {
    await pump(tester, 'txn-0031', role: ShopRole.helper);
    expect(find.text('Bill · Lakshmi garu'), findsNothing);
  });

  testWidgets('loading, a failure, and pulling down to try again', (
    tester,
  ) async {
    final reads = ScriptedBills();
    await pump(tester, 'txn-0042', reads: reads, settle: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(enabled(tester, 'Show customer'), isFalse);
    expect(find.text(SampleDataNote.text), findsNothing);

    reads.answers.last.completeError(const LedgerReadException('unreachable'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Can’t reach the server. Check the internet and pull down to try again.',
      ),
      findsOneWidget,
    );

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(reads.answers, hasLength(2));
    reads.answers.last.complete(SampleLedgerReads.bills(today)['txn-0042']!);
    await tester.pumpAndSettle();
    expect(find.textContaining('Can’t reach'), findsNothing);
    expect(find.text('₹240'), findsOneWidget);
    expect(enabled(tester, 'Show customer'), isTrue);
  });

  testWidgets('fits a small phone', (tester) async {
    await pump(tester, 'txn-0042', size: const Size(320, 568));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Show customer'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
