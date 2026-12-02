// Replay mode end to end: the picker lists every recording, a recording plays into the counter
// screen with its real timing, and "play again" starts it over on a clean screen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/events/replay_event_source.dart';
import 'package:vocal_vyapar/screens/replay/replay_screens.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

Future<void> pumpApp(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: buildSaafTheme(), home: home));
}

/// Lets the asset load and the replay run (real timing goes through the test clock).
Future<void> playThrough(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  testWidgets('the picker lists every recording', (tester) async {
    await pumpApp(tester, const ReplayPickerScreen());
    for (final r in Replay.values.take(5)) {
      expect(find.text(r.label), findsOneWidget);
    }
    await tester.scrollUntilVisible(find.text(Replay.errors.label), 200);
    expect(find.text(Replay.errors.label), findsOneWidget);
  });

  testWidgets('a recording plays to its end on the counter screen', (
    tester,
  ) async {
    await pumpApp(tester, const ReplayPickerScreen());
    await tester.tap(find.text(Replay.sampleSale.label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await playThrough(tester);

    expect(
      find.text('Malik ne haan bol diya. ₹90 udhaar likh diya.'),
      findsOneWidget,
    );
    expect(
      find.text('Owner approved · Saved'),
      findsOneWidget,
      reason: 'the finished sale stays on the card',
    );
    expect(find.text('Helper'), findsOneWidget);
  });

  testWidgets('play again starts over from a clean screen', (tester) async {
    await pumpApp(
      tester,
      ReplayCallPage(replay: Replay.undo, wait: (_) async {}),
    );
    await playThrough(tester);
    expect(find.text('Theek hai, ₹30 wali entry hata di.'), findsOneWidget);

    await tester.tap(find.byTooltip('Play again'));
    await playThrough(tester);
    // A screen that was not cleared would show this line twice.
    expect(find.text('Theek hai, ₹30 wali entry hata di.'), findsOneWidget);
    expect(find.text('Session ended'), findsWidgets);
  });

  testWidgets('the shop name from GET /me heads the counter screen', (
    tester,
  ) async {
    await pumpApp(
      tester,
      ReplayCallPage(
        replay: Replay.undo,
        wait: (_) async {},
        shopName: 'Sharma Kirana Store',
      ),
    );
    await playThrough(tester);
    expect(find.text('Sharma Kirana Store'), findsOneWidget);
    expect(find.text('Vocal Vyapar'), findsNothing);
  });
}
