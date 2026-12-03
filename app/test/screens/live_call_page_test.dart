// The live counter page on fakes: "Start counter" on the home list, the mic orb starting a
// sitting, the mic panels, the error panel with Retry, and leaving the page leaving the room.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/call/call_room.dart';
import 'package:vocal_vyapar/call/live_sitting.dart';
import 'package:vocal_vyapar/call/mic_permission.dart';
import 'package:vocal_vyapar/language/call_language.dart';
import 'package:vocal_vyapar/screens/counter/call_notices.dart';
import 'package:vocal_vyapar/screens/counter/counter_screen.dart';
import 'package:vocal_vyapar/screens/counter/mic_access_panel.dart';
import 'package:vocal_vyapar/screens/live/live_call_page.dart';
import 'package:vocal_vyapar/screens/replay/replay_screens.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

import '../call/room_fakes.dart';

void main() {
  late FakeTokens tokens;
  late FakeMic mic;
  late List<FakeLink> links;
  late List<FakeFeed> feeds;

  LiveSitting newSitting() => LiveSitting(
    tokens: tokens,
    language: () => CallLanguage.hi,
    room: CallRoom(
      newLink: () {
        final l = FakeLink();
        links.add(l);
        return l;
      },
      mic: mic,
    ),
    feedFor: (_) {
      final f = FakeFeed([]);
      feeds.add(f);
      return f;
    },
    calls: CallController(),
  );

  setUp(() {
    tokens = FakeTokens();
    mic = FakeMic(MicAccess.granted);
    links = [];
    feeds = [];
  });

  /// Lets the room close: its teardown awaits futures that only real microtasks complete.
  Future<void> settleRoom(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: buildSaafTheme(), home: home));
    await tester.pumpAndSettle();
  }

  group('home', () {
    testWidgets('no Start counter without the token route', (tester) async {
      await pump(tester, const ReplayPickerScreen());
      expect(find.text('Start counter'), findsNothing);
      expect(find.text('Replay a recorded call'), findsOneWidget);
    });

    testWidgets('Start counter opens the counter and joins', (tester) async {
      await pump(tester, ReplayPickerScreen(newSitting: newSitting));
      await tester.tap(find.text('Start counter'));
      await tester.pumpAndSettle();

      expect(find.byType(CounterScreen), findsOneWidget);
      expect(tokens.asked, [CallLanguage.hi]);
      expect(links.single.calls, contains('mic true'));
    });
  });

  testWidgets('when idle, the mic orb starts a sitting', (tester) async {
    await pump(tester, LiveCallPage(newSitting: newSitting, startNow: false));
    expect(find.text('Tap the mic to start'), findsWidgets);
    expect(links, isEmpty);

    await tester.tap(find.bySemanticsLabel('Start the counter'));
    await tester.pumpAndSettle();

    expect(links, hasLength(1));
    expect(find.text('Tap the mic to start'), findsNothing);
  });

  testWidgets('mic said no: the panel asks again', (tester) async {
    mic.answer = MicAccess.denied;
    await pump(tester, LiveCallPage(newSitting: newSitting));
    expect(find.text(MicAccessPanel.deniedBody), findsOneWidget);
    expect(tokens.asked, isEmpty, reason: 'a no to the mic costs no token');

    mic.answer = MicAccess.granted;
    await tester.tap(find.text('Allow the mic'));
    await tester.pumpAndSettle();
    expect(find.byType(CounterScreen), findsOneWidget);
    expect(mic.asked, 2);
  });

  testWidgets('mic blocked: Settings, then check again', (tester) async {
    mic.answer = MicAccess.blocked;
    await pump(tester, LiveCallPage(newSitting: newSitting));
    await tester.tap(find.text('Open settings'));
    await tester.pump();
    expect(mic.settingsOpened, 1);

    mic.answer = MicAccess.granted;
    await tester.tap(find.text('I’ve turned it on'));
    await tester.pumpAndSettle();
    expect(find.byType(CounterScreen), findsOneWidget);
  });

  testWidgets('the token route failing shows why, and Retry starts again', (
    tester,
  ) async {
    tokens.error = const AccountApiException(429, 'too_many_tries');
    await pump(tester, LiveCallPage(newSitting: newSitting));
    expect(find.byType(ErrorPanel), findsOneWidget);
    expect(find.textContaining('Too many calls'), findsOneWidget);

    tokens.error = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(CounterScreen), findsOneWidget);
    expect(links, hasLength(1));
  });

  testWidgets('a room drop is told in a snack bar', (tester) async {
    await pump(tester, LiveCallPage(newSitting: newSitting));
    links.single.emit(const LinkDisconnected(RoomDrop.network));
    await settleRoom(tester);

    expect(find.textContaining('connection was lost'), findsOneWidget);
    expect(find.text('Tap the mic to start'), findsWidgets);
  });

  testWidgets('leaving the page leaves the room (R6)', (tester) async {
    await pump(tester, LiveCallPage(newSitting: newSitting));
    await tester.pumpWidget(const SizedBox());
    await settleRoom(tester);

    expect(links.single.calls.last, 'disconnect');
    expect(links.single.disposed, isTrue);
  });
}
