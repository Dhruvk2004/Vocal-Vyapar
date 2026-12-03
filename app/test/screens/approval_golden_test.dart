// Goldens of the owner's approval (S20) with the real fonts, on the sample: waiting for an answer,
// and approved. Made on macOS; on another OS run `flutter test --update-goldens` before comparing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/ledger/approvals.dart';
import 'package:vocal_vyapar/screens/approval/approval_screen.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

import '../support/saaf_fonts.dart';

void main() {
  setUpAll(loadSaafFonts);

  final now = DateTime(2026, 12, 3, 15);

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildSaafTheme(),
        // Opened from the home, as in the app, so the bar has its back arrow.
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ApprovalScreen(
                  id: SampleApprovals.khanBhai,
                  approvals: SampleApprovals(now: () => now),
                  now: () => now,
                ),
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

  testWidgets('waiting for the owner', (tester) async {
    await pump(tester);
    await golden('approval_pending');
  });

  testWidgets('approved', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    await golden('approval_approved');
  });
}
