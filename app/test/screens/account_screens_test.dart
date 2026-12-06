// The account screens through the whole app (D24, contract 3): signed out, sign-in and sign-up
// checks, wrong password, forgot password, Google, own or work in a shop, creating a shop and its
// code, the shop code (wrong, then right), a refused
// account, the server not answering, and the role and shop shown from the server's answer.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/account/account_controller.dart';
import 'package:vocal_vyapar/account/fake_account.dart';
import 'package:vocal_vyapar/api/ledger_http.dart';
import 'package:vocal_vyapar/language/call_language.dart';
import 'package:vocal_vyapar/main.dart';
import 'package:vocal_vyapar/screens/account/shop_setup_screens.dart';

class TestApp {
  /// Every demo account already named unless [names] says otherwise ("Your name" tests).
  TestApp({Map<String, String>? names}) : auth = FakeAuthService.demo() {
    api = FakeAccountApi.demo(
      idToken: auth.idToken,
      names: names ?? DemoAccounts.names,
    );
    account = AccountController(auth: auth, api: api);
  }

  final FakeAuthService auth;

  /// Already picked, so these tests land on home (the picker has its own tests).
  final languages = LanguageController(MemoryLanguageStore(CallLanguage.hi));
  late final FakeAccountApi api;
  late final AccountController account;
}

Future<TestApp> pumpApp(
  WidgetTester tester, {
  TestApp? app,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final a = app ?? TestApp();
  await a.account.start();
  await a.languages.load();
  await tester.pumpWidget(
    VocalVyaparApp(account: a.account, languages: a.languages),
  );
  await tester.pumpAndSettle();
  return a;
}

/// From the role question to the code field.
Future<void> pickHelper(WidgetTester tester) async {
  await tester.tap(find.text(ShopRoleScreen.helperLabel));
  await tester.pumpAndSettle();
}

/// From the role question to the shop-name field.
Future<void> pickOwner(WidgetTester tester) async {
  await tester.tap(find.text(ShopRoleScreen.ownerLabel));
  await tester.pumpAndSettle();
}

Finder field(String label) => find.widgetWithText(TextFormField, label);

Future<void> signIn(WidgetTester tester, String email, String password) async {
  await tester.enterText(field('Email'), email);
  await tester.enterText(field('Password'), password);
  await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
  await tester.pumpAndSettle();
}

void main() {
  group('signed out', () {
    testWidgets('opens on sign-in with email, Google and sign-up', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.text('Sign in to your shop'), findsOneWidget);
      expect(field('Email'), findsOneWidget);
      expect(field('Password'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Create an account'), findsOneWidget);
      expect(find.text('Owner'), findsNothing, reason: 'no role picker (D24)');
      expect(find.text('Helper'), findsNothing);
    });

    testWidgets('empty fields are caught on the phone', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Enter your email.'), findsOneWidget);
      expect(find.text('Enter your password.'), findsOneWidget);
    });

    testWidgets('a malformed email is caught on the phone', (tester) async {
      await pumpApp(tester);
      await signIn(tester, 'owner-at-demo', 'x');
      expect(find.text('That email doesn’t look right.'), findsOneWidget);
    });

    testWidgets('wrong password says so and stays on sign-in', (tester) async {
      await pumpApp(tester);
      await signIn(tester, DemoAccounts.ownerEmail, 'wrong');
      expect(find.text('Wrong email or password.'), findsOneWidget);
      expect(find.text('Sign in to your shop'), findsOneWidget);
    });

    testWidgets('the password can be shown', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(find.byTooltip('Hide password'), findsOneWidget);
    });

    testWidgets('forgot password needs the email first, then confirms', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter your email above'), findsOneWidget);

      await tester.enterText(field('Email'), 'meena@demo.test');
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'If meena@demo.test has an account, a reset link is on its way.',
        ),
        findsOneWidget,
      );
    });
  });

  group('sign-up and the shop code', () {
    testWidgets('sign-up asks for 6 characters', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(find.text('Create your account'), findsOneWidget);

      await tester.enterText(field('Email'), 'ravi@demo.test');
      await tester.enterText(field('Password'), '123');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Use at least 6 characters.'), findsOneWidget);
    });

    testWidgets('an email already in use says sign in instead', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Email'), DemoAccounts.helperEmail);
      await tester.enterText(field('Password'), 'secret1');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('An account with this email already exists'),
        findsOneWidget,
      );
    });

    testWidgets('new account: wrong code, then the right one makes a helper', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Email'), 'ravi@demo.test');
      await tester.enterText(field('Password'), 'secret1');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();

      expect(find.text(ShopRoleScreen.title), findsOneWidget);
      expect(find.text('Signed in as ravi@demo.test'), findsOneWidget);
      await pickHelper(tester);
      expect(find.text('Join your shop'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzzzzz');
      expect(find.text('ZZZZZZ'), findsOneWidget, reason: 'typed in capitals');
      await tester.tap(find.text('Join shop'));
      await tester.pumpAndSettle();
      expect(
        find.text('That code doesn’t match a shop. Check it with the owner.'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), 'k7m2qx');
      await tester.tap(find.text('Join shop'));
      await tester.pumpAndSettle();
      expect(find.text('Your name'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Ravi');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text(DemoAccounts.shopName), findsOneWidget);
      expect(find.text('Helper'), findsOneWidget);
      expect(find.text('Shop code for helpers'), findsNothing);
    });

    testWidgets('the code field takes only letters and digits, 6 at most', (
      tester,
    ) async {
      final app = TestApp();
      await app.auth.signInWithGoogle();
      await pumpApp(tester, app: app);
      await pickHelper(tester);
      await tester.enterText(find.byType(TextField), 'k7-m2 qx9!');
      await tester.pump();
      expect(find.text('K7M2QX'), findsOneWidget);
    });

    testWidgets('Google with no shop asks own or work; back; sign out', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();
      expect(find.text(ShopRoleScreen.title), findsOneWidget);
      expect(
        find.text('Signed in as ${DemoAccounts.googleEmail}'),
        findsOneWidget,
      );
      await pickHelper(tester);
      expect(find.text('Join your shop'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await pickOwner(tester);
      expect(find.text(CreateShopScreen.title), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text(ShopRoleScreen.title), findsOneWidget);

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to your shop'), findsOneWidget);
    });

    testWidgets('an account already in a shop is refused', (tester) async {
      final app = await pumpApp(tester);
      await app.auth.signInWithEmail(
        DemoAccounts.ownerEmail,
        DemoAccounts.password,
      );
      await app.account.joinShop('ZZZZZZ');
      await tester.pumpAndSettle();

      expect(find.text('Can’t use this account here'), findsOneWidget);
      expect(
        find.textContaining('One account works in one shop only'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to your shop'), findsOneWidget);
    });
  });

  group('in the shop: role from the server', () {
    testWidgets('owner sees the shop, Owner and the code to share', (
      tester,
    ) async {
      final app = await pumpApp(tester);
      await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);

      expect(find.text(DemoAccounts.shopName), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      expect(find.text('Shop code for helpers'), findsOneWidget);
      expect(find.text(DemoAccounts.shopCode), findsOneWidget);
      expect(app.account.me!.shopCode, DemoAccounts.shopCode);

      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await tester.tap(find.byTooltip('Copy shop code'));
      await tester.pumpAndSettle();
      expect(copied, DemoAccounts.shopCode);
      expect(find.text('Shop code copied'), findsOneWidget);
    });

    testWidgets('helper sees Helper and no code', (tester) async {
      await pumpApp(tester);
      await signIn(tester, DemoAccounts.helperEmail, DemoAccounts.password);
      expect(find.text('Helper'), findsOneWidget);
      expect(find.text('Owner'), findsNothing);
      expect(find.text('Shop code for helpers'), findsNothing);
    });

    testWidgets('sign out from the app', (tester) async {
      await pumpApp(tester);
      await signIn(tester, DemoAccounts.helperEmail, DemoAccounts.password);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to your shop'), findsOneWidget);
    });

    testWidgets('server not answering: Retry opens the shop', (tester) async {
      final app = await pumpApp(tester);
      app.api.failNext = true;
      await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);
      expect(find.text('Can’t open your shop'), findsOneWidget);
      expect(find.text(AccountController.unreachableMessage), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Owner'), findsOneWidget);
    });

    testWidgets('a token the server rejects signs out with a note', (
      tester,
    ) async {
      final auth = FakeAuthService.demo();
      final account = AccountController(
        auth: auth,
        api: FakeAccountApi.demo(idToken: () async => 'expired'),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await account.start();
      final languages = LanguageController(
        MemoryLanguageStore(CallLanguage.hi),
      );
      await languages.load();
      await tester.pumpWidget(
        VocalVyaparApp(account: account, languages: languages),
      );
      await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);
      expect(find.text('Please sign in again.'), findsOneWidget);
      expect(account.status, AccountStatus.signedOut);
    });
  });

  group('signed out by the server (P4)', () {
    testWidgets(
      'a refused Ledger API call closes every page and asks to sign in',
      (tester) async {
        final app = await pumpApp(tester);
        await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);
        expect(find.text('Sign in to your shop'), findsNothing);

        // Wired the way main.dart wires it.
        final ledger = LedgerHttp(
          baseUrl: Uri.parse('https://ledger.example.run.app'),
          idToken: app.auth.idToken,
          client: MockClient((_) async => http.Response('', 401)),
        )..onSignedOut = () => app.account.signedOutByServer();

        // A page that won't let go on its own, like the counter with a sale open.
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(
              MaterialPageRoute<void>(
                builder: (_) => const PopScope(
                  canPop: false,
                  child: Scaffold(body: Text('counter with a sale open')),
                ),
              ),
            );
        await tester.pumpAndSettle();
        expect(find.text('counter with a sale open'), findsOneWidget);

        await expectLater(
          ledger.post('/livekit/token', {'language': 'hi'}),
          throwsA(isA<AccountApiException>()),
        );
        await tester.pumpAndSettle();
        expect(find.text('counter with a sale open'), findsNothing);
        expect(find.text('Sign in to your shop'), findsOneWidget);
        expect(find.text(AccountController.signedOutNotice), findsOneWidget);
        expect(app.auth.currentUser, isNull);

        // Signing in again lands on the home, not on the old page.
        await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);
        expect(find.text('counter with a sale open'), findsNothing);
        expect(app.account.status, AccountStatus.ready);
      },
    );

    testWidgets('signing out from the menu leaves no note', (tester) async {
      final app = await pumpApp(tester);
      await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);
      await app.account.signOut();
      await tester.pumpAndSettle();
      expect(find.text('Sign in to your shop'), findsOneWidget);
      expect(find.text(AccountController.signedOutNotice), findsNothing);
    });
  });

  group('Your name (contract 3, PUT /me)', () {
    TestApp unnamed() => TestApp(names: const {});

    testWidgets('owner first sign-in: asked once, then home', (tester) async {
      final app = await pumpApp(tester, app: unnamed());
      await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);

      expect(find.text('Your name'), findsOneWidget);
      expect(find.textContaining(DemoAccounts.shopName), findsOneWidget);
      expect(
        find.text('Signed in as ${DemoAccounts.ownerEmail}'),
        findsOneWidget,
      );

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text(AccountController.nameRuleMessage), findsOneWidget);
      expect(find.text('Your name'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  Mohan Sharma ');
      await tester.pump();
      expect(
        find.text(AccountController.nameRuleMessage),
        findsNothing,
        reason: 'typing clears the message',
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Your name'), findsNothing);
      expect(find.text('Owner'), findsOneWidget);
      expect(app.account.me!.name, 'Mohan Sharma');

      // Saved on the server: signing in again goes straight home.
      await app.account.signOut();
      await tester.pumpAndSettle();
      await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);
      expect(find.text('Your name'), findsNothing);
      expect(find.text('Owner'), findsOneWidget);
    });

    testWidgets('the keyboard Done key saves too', (tester) async {
      await pumpApp(tester, app: unnamed());
      await signIn(tester, DemoAccounts.helperEmail, DemoAccounts.password);
      await tester.enterText(find.byType(TextField), 'Ramu');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Helper'), findsOneWidget);
    });

    testWidgets('server not answering keeps the name and shows why', (
      tester,
    ) async {
      final app = await pumpApp(tester, app: unnamed());
      await signIn(tester, DemoAccounts.helperEmail, DemoAccounts.password);
      await tester.enterText(find.byType(TextField), 'Ramu');
      app.api.failNext = true;
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text(AccountController.unreachableMessage), findsOneWidget);
      expect(find.text('Ramu'), findsOneWidget, reason: 'nothing to retype');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Helper'), findsOneWidget);
    });

    testWidgets('Google sign-in skips it: the server has the Google name', (
      tester,
    ) async {
      // Only the Google account has a name, as the server fills it from Google.
      final demo = TestApp(
        names: {
          FakeAuthService.uidFor(DemoAccounts.googleEmail):
              DemoAccounts.googleName,
        },
      );
      await demo.auth.signInWithGoogle();
      await pumpApp(tester, app: demo);
      await pickHelper(tester);
      await tester.enterText(find.byType(TextField), DemoAccounts.shopCode);
      await tester.tap(find.text('Join shop'));
      await tester.pumpAndSettle();
      expect(find.text('Your name'), findsNothing);
      expect(find.text('Helper'), findsOneWidget);
    });

    testWidgets('sign out from the name screen', (tester) async {
      await pumpApp(tester, app: unnamed());
      await signIn(tester, DemoAccounts.helperEmail, DemoAccounts.password);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(field('Email'), findsOneWidget);
    });

    testWidgets('fits a small phone, message included', (tester) async {
      await pumpApp(tester, app: unnamed(), size: const Size(360, 640));
      await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text(AccountController.nameRuleMessage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('create your shop (POST /shops)', () {
    Future<void> signUp(WidgetTester tester, String email) async {
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Email'), email);
      await tester.enterText(field('Password'), 'secret1');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
    }

    testWidgets('owner names the shop, sees the code, then home as Owner', (
      tester,
    ) async {
      final app = await pumpApp(tester);
      await signUp(tester, 'gupta@demo.test');
      await pickOwner(tester);

      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text(CreateShopScreen.buttonLabel));
      await tester.pumpAndSettle();
      expect(find.text(AccountController.shopNameRuleMessage), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  Gupta General Store ');
      await tester.tap(find.text(CreateShopScreen.buttonLabel));
      await tester.pumpAndSettle();
      expect(find.text(ShopReadyScreen.title), findsOneWidget);
      expect(find.text('Gupta General Store'), findsOneWidget);
      final code = app.account.me!.shopCode!;
      expect(code, matches(RegExp(r'^[A-HJ-NP-Z2-9]{6}$')));
      expect(find.text(code), findsOneWidget);
      expect(find.text('Shop code for helpers'), findsOneWidget);

      await tester.tap(find.text(ShopReadyScreen.buttonLabel));
      await tester.pumpAndSettle();
      expect(find.text('Your name'), findsOneWidget, reason: 'email: no name');
      await tester.enterText(find.byType(TextField), 'Mohan');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Gupta General Store'), findsOneWidget);
      expect(find.text('Owner'), findsOneWidget);
      expect(find.text(code), findsOneWidget, reason: 'the code on home');
    });

    testWidgets('a helper joins the new shop with its code', (tester) async {
      final app = await pumpApp(tester);
      await signUp(tester, 'gupta@demo.test');
      await pickOwner(tester);
      await tester.enterText(find.byType(TextField), 'Gupta General Store');
      await tester.tap(find.text(CreateShopScreen.buttonLabel));
      await tester.pumpAndSettle();
      final code = app.account.me!.shopCode!;
      await app.account.signOut();
      await tester.pumpAndSettle();

      await signUp(tester, 'raju@demo.test');
      await pickHelper(tester);
      await tester.enterText(find.byType(TextField), code.toLowerCase());
      await tester.tap(find.text('Join shop'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Raju');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Gupta General Store'), findsOneWidget);
      expect(find.text('Helper'), findsOneWidget);
      expect(find.text('Shop code for helpers'), findsNothing);
    });

    testWidgets('server not answering keeps the name and says why', (
      tester,
    ) async {
      final app = await pumpApp(tester);
      await signUp(tester, 'gupta@demo.test');
      await pickOwner(tester);
      await tester.enterText(find.byType(TextField), 'Gupta General Store');
      app.api.failNext = true;
      await tester.tap(find.text(CreateShopScreen.buttonLabel));
      await tester.pumpAndSettle();
      expect(find.text(AccountController.unreachableMessage), findsOneWidget);
      expect(find.text('Gupta General Store'), findsOneWidget);
      expect(find.text(CreateShopScreen.title), findsOneWidget);
    });
  });

  testWidgets('every account screen fits a small phone', (tester) async {
    final app = await pumpApp(tester, size: const Size(360, 640));
    await signIn(tester, DemoAccounts.ownerEmail, 'wrong');
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    await app.account.signUp('ravi@demo.test', 'secret1');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'role question');
    await pickHelper(tester);
    await tester.enterText(find.byType(TextField), 'ZZZZZZ');
    await tester.tap(find.text('Join shop'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await pickOwner(tester);
    await tester.tap(find.text(CreateShopScreen.buttonLabel));
    await tester.pumpAndSettle();
    expect(find.text(AccountController.shopNameRuleMessage), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Gupta General Store');
    await tester.ensureVisible(find.text(CreateShopScreen.buttonLabel));
    await tester.tap(find.text(CreateShopScreen.buttonLabel));
    await tester.pumpAndSettle();
    expect(find.text(ShopReadyScreen.title), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'create and ready');
    await app.account.signOut();
    await tester.pumpAndSettle();
    await signIn(tester, DemoAccounts.ownerEmail, DemoAccounts.password);
    expect(find.text('Owner'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
