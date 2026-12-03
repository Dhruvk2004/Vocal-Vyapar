// S31 in the app: asked once after joining a shop, kept on the phone, changeable from the home's
// ⋮ menu (R22), and never shown during the call (R7).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_controller.dart';
import 'package:vocal_vyapar/account/fake_account.dart';
import 'package:vocal_vyapar/events/replay_event_source.dart';
import 'package:vocal_vyapar/language/call_language.dart';
import 'package:vocal_vyapar/main.dart';
import 'package:vocal_vyapar/screens/replay/replay_screens.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

Future<LanguageController> pumpSignedIn(
  WidgetTester tester, {
  LanguageStore? store,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final auth = FakeAuthService.demo();
  await auth.signInWithEmail(DemoAccounts.helperEmail, DemoAccounts.password);
  final account = AccountController(
    auth: auth,
    api: FakeAccountApi.demo(idToken: auth.idToken, names: DemoAccounts.names),
  );
  await account.start();
  final languages = LanguageController(store ?? MemoryLanguageStore());
  await languages.load();
  await tester.pumpWidget(
    VocalVyaparApp(account: account, languages: languages),
  );
  await tester.pumpAndSettle();
  return languages;
}

/// Opens the home's ⋮ menu.
Future<void> openMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('More'));
  await tester.pumpAndSettle();
}

/// The language shown next to Language in the home's menu, then the menu closed again.
Future<void> expectMenuLanguage(WidgetTester tester, String nativeName) async {
  await openMenu(tester);
  expect(find.text('Language'), findsOneWidget);
  expect(find.text(nativeName), findsOneWidget);
  await tester.tapAt(const Offset(10, 400));
  await tester.pumpAndSettle();
}

/// Home's menu → Language: the picker.
Future<void> openLanguage(WidgetTester tester) async {
  await openMenu(tester);
  await tester.tap(find.text('Language'));
  await tester.pumpAndSettle();
}

FilledButton button(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));

void main() {
  testWidgets('first time in a shop: asks, with all four in their scripts', (
    tester,
  ) async {
    await pumpSignedIn(tester);
    expect(find.text('Which language should I speak?'), findsOneWidget);
    expect(find.text('मैं किस भाषा में बात करूँ?'), findsOneWidget);
    for (final l in CallLanguage.values) {
      expect(find.text(l.nativeName), findsOneWidget);
    }
    expect(find.text('Tamil · Tamil and Tanglish'), findsOneWidget);
    expect(find.text('Telugu'), findsOneWidget);
    expect(button(tester, 'Continue').onPressed, isNull, reason: 'pick first');
  });

  testWidgets('pick Tamil, Continue: home, and the menu says Tamil', (
    tester,
  ) async {
    final store = MemoryLanguageStore();
    final languages = await pumpSignedIn(tester, store: store);
    await tester.tap(find.text('தமிழ்'));
    await tester.pump();
    expect(button(tester, 'Continue').onPressed, isNotNull);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('My entries today'), findsOneWidget);
    expect(find.text('Helper'), findsOneWidget);
    await expectMenuLanguage(tester, 'தமிழ்');
    expect(languages.language, CallLanguage.ta);
    expect(await store.read(), CallLanguage.ta);
  });

  testWidgets('a kept pick goes straight to home', (tester) async {
    await pumpSignedIn(tester, store: MemoryLanguageStore(CallLanguage.en));
    expect(find.text('Which language should I speak?'), findsNothing);
    expect(find.text('My entries today'), findsOneWidget);
  });

  testWidgets('Language from the menu, pick Telugu, Save goes back', (
    tester,
  ) async {
    final languages = await pumpSignedIn(
      tester,
      store: MemoryLanguageStore(CallLanguage.hi),
    );
    await expectMenuLanguage(tester, 'हिन्दी');

    await openLanguage(tester);
    expect(find.text('Which language should I speak?'), findsOneWidget);
    expect(
      tester
          .widget<RadioGroup<CallLanguage>>(
            find.byType(RadioGroup<CallLanguage>),
          )
          .groupValue,
      CallLanguage.hi,
      reason: 'the current pick is shown',
    );

    await tester.tap(find.text('తెలుగు'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('My entries today'), findsOneWidget);
    expect(languages.language, CallLanguage.te);
    await expectMenuLanguage(tester, 'తెలుగు');
  });

  testWidgets('back from the picker keeps the old pick', (tester) async {
    final languages = await pumpSignedIn(
      tester,
      store: MemoryLanguageStore(CallLanguage.hi),
    );
    await openLanguage(tester);
    await tester.tap(find.text('English'));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(languages.language, CallLanguage.hi);
    await expectMenuLanguage(tester, 'हिन्दी');
  });

  testWidgets('fits a small phone', (tester) async {
    await pumpSignedIn(tester, size: const Size(360, 640));
    await tester.tap(find.text('English'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('no language shown during the call (R7)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSaafTheme(),
        home: ReplayCallPage(replay: Replay.newCustomer, wait: (_) async {}),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(seconds: 1));
    }
    for (final l in CallLanguage.values.where((l) => l != CallLanguage.en)) {
      expect(find.text(l.nativeName), findsNothing);
      expect(find.text(l.englishName), findsNothing);
    }
    expect(find.text('Agent starts in'), findsNothing);
    expect(find.text('Change'), findsNothing);
  });
}
