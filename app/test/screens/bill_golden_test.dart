// Goldens of a bill (S23) with the real fonts, on the sample: a credit sale with the customer's
// dues, a walk-in cash sale, and the Show customer view. Made on macOS; on another OS run
// `flutter test --update-goldens` before comparing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/ledger/sample_ledger.dart';
import 'package:vocal_vyapar/screens/bill/bill_screen.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

import '../support/saaf_fonts.dart';

void main() {
  setUpAll(loadSaafFonts);

  Future<void> pump(WidgetTester tester, String entryId) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reads = SampleLedgerReads(
      role: ShopRole.owner,
      now: () => DateTime(2026, 12, 3, 15),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildSaafTheme(),
        // Opened from the home, as in the app, so the bar has its back arrow.
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BillScreen(entryId: entryId, reads: reads),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> golden(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );

  testWidgets('a credit sale with the dues', (tester) async {
    await pump(tester, 'txn-0042');
    await golden('bill_credit');
  });

  testWidgets('a walk-in cash sale', (tester) async {
    await pump(tester, 'txn-0061');
    await golden('bill_cash');
  });

  testWidgets('Show customer', (tester) async {
    await pump(tester, 'txn-0042');
    await tester.tap(find.text('Show customer'));
    await tester.pumpAndSettle();
    await golden('bill_customer_view');
  });
}
