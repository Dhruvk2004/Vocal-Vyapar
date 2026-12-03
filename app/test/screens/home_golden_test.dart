// Goldens of the two homes (R22) with the real fonts, on sample data: the owner's Today (a held
// sale's banner first), Credit and Stock tabs with the bar, See all, the helper's single home with
// the Speak mic, and the ⋮ menu. Made on macOS; on another OS run `flutter test --update-goldens`
// before comparing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/call/call_room.dart';
import 'package:vocal_vyapar/call/live_sitting.dart';
import 'package:vocal_vyapar/call/mic_permission.dart';
import 'package:vocal_vyapar/language/call_language.dart';
import 'package:vocal_vyapar/ledger/approvals.dart';
import 'package:vocal_vyapar/ledger/sample_ledger.dart';
import 'package:vocal_vyapar/screens/home/home_screen.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

import '../call/room_fakes.dart';
import '../support/saaf_fonts.dart';

const owner = Me(
  userId: 'u-owner',
  role: ShopRole.owner,
  shopId: 'shop-demo',
  shopName: 'Sharma Kirana Store',
  shopCode: 'K7M2QX',
);
const helper = Me(
  userId: 'u-helper',
  role: ShopRole.helper,
  shopId: 'shop-demo',
  shopName: 'Sharma Kirana Store',
);

void main() {
  setUpAll(loadSaafFonts);

  LiveSitting newSitting() => LiveSitting(
    tokens: FakeTokens(),
    language: () => CallLanguage.hi,
    room: CallRoom(newLink: FakeLink.new, mic: FakeMic(MicAccess.granted)),
    feedFor: (_) => FakeFeed([]),
    calls: CallController(),
  );

  Future<void> pump(WidgetTester tester, Me me) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final languages = LanguageController(MemoryLanguageStore(CallLanguage.hi));
    await languages.load();
    final now = DateTime(2026, 12, 3, 15);
    final approvals = SampleApprovals(now: () => now);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildSaafTheme(),
        home: HomeScreen(
          me: me,
          reads: SampleLedgerReads(
            role: me.role,
            now: () => now,
            approvals: approvals,
          ),
          approvals: approvals,
          languages: languages,
          onSignOut: () {},
          newSitting: newSitting,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> golden(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );

  testWidgets('owner home (S04)', (tester) async {
    await pump(tester, owner);
    await golden('home_owner');
  });

  testWidgets('helper home (S03)', (tester) async {
    await pump(tester, helper);
    await golden('home_helper');
  });

  testWidgets('owner Credit tab (S26)', (tester) async {
    await pump(tester, owner);
    await tester.tap(find.text('Credit'));
    await tester.pumpAndSettle();
    await golden('home_credit');
  });

  testWidgets('owner Stock tab (S27)', (tester) async {
    await pump(tester, owner);
    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    await golden('home_stock');
  });

  testWidgets('See all: every entry today (S29)', (tester) async {
    await pump(tester, owner);
    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    await golden('home_see_all');
  });

  testWidgets('the ⋮ menu', (tester) async {
    await pump(tester, owner);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await golden('home_menu');
  });
}
