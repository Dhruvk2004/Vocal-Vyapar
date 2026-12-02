// Goldens of the account screens with the real fonts: the splash, sign-in, a wrong shop code,
// and the owner's home with the shop code to share. Made on macOS; on another OS run
// `flutter test --update-goldens` before comparing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_controller.dart';
import 'package:vocal_vyapar/account/fake_account.dart';
import 'package:vocal_vyapar/language/call_language.dart';
import 'package:vocal_vyapar/main.dart';
import 'package:vocal_vyapar/screens/account/account_gate.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

import '../support/saaf_fonts.dart';

void main() {
  setUpAll(loadSaafFonts);

  Future<AccountController> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = FakeAuthService.demo();
    final account = AccountController(
      auth: auth,
      api: FakeAccountApi.demo(idToken: auth.idToken),
    );
    await account.start();
    final languages = LanguageController(MemoryLanguageStore(CallLanguage.hi));
    await languages.load();
    await tester.pumpWidget(
      VocalVyaparApp(
        account: account,
        languages: languages,
        demoHint: DemoAccounts.hint,
      ),
    );
    await tester.pumpAndSettle();
    return account;
  }

  Future<void> golden(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );

  testWidgets('splash', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildSaafTheme(),
        home: const SplashScreen(message: 'Opening your shop…'),
      ),
    );
    // The bar keeps moving, so take one frame rather than waiting for it to settle.
    await tester.pump(const Duration(milliseconds: 400));
    await golden('account_splash');
  });

  testWidgets('sign-in', (tester) async {
    await pump(tester);
    await golden('account_sign_in');
  });

  testWidgets('shop code: wrong code', (tester) async {
    final account = await pump(tester);
    await account.signUp('ravi@demo.test', 'secret1');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ZZZZZZ');
    await tester.tap(find.text('Join shop'));
    await tester.pumpAndSettle();
    // Hide the blinking cursor so the image is stable.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await golden('account_shop_code_wrong');
  });

  testWidgets('owner home with the shop code', (tester) async {
    final account = await pump(tester);
    await account.signIn(DemoAccounts.ownerEmail, DemoAccounts.password);
    await tester.pumpAndSettle();
    await golden('account_owner_home');
  });
}
