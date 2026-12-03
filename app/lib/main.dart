// Counter app entry point (owner: Dhruv). Screens are built only for states that contract-1 events
// or the Ledger API drive. The account comes first: sign in, join a shop (D24), pick the agent's
// starting language once (S31), then the app.
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'account/account_api.dart';
import 'account/account_controller.dart';
import 'account/auth_service.dart';
import 'account/fake_account.dart';
import 'account/firebase_auth_service.dart';
import 'language/call_language.dart';
import 'screens/account/account_gate.dart';
import 'screens/language/language_picker_screen.dart';
import 'screens/replay/replay_screens.dart';
import 'theme/font_licenses.dart';
import 'theme/saaf_theme.dart';

/// `--dart-define=FIREBASE_AUTH=true` signs in with Firebase (P2). Without it the app runs on the
/// demo accounts, so replays and phone checks need no network.
const useFirebaseAuth = bool.fromEnvironment('FIREBASE_AUTH');

/// The demo shop's owner until the Ledger API and its seed exist (R21): the owner account's
/// Firebase uid, passed at build time, never committed.
const demoOwnerUid = String.fromEnvironment('DEMO_OWNER_UID');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  final languages = LanguageController(
    FileLanguageStore(getApplicationSupportDirectory),
  )..load();
  final AuthService auth;
  final AccountApi api;
  if (useFirebaseAuth) {
    // Reads android/app/google-services.json (gitignored) through the google-services plugin.
    await Firebase.initializeApp();
    final firebase = await FirebaseAuthService.restore();
    auth = firebase;
    // Contract 3 client arrives in the next PR; until then a local stand-in answers GET /me.
    api = FakeAccountApi.standIn(
      idToken: firebase.idToken,
      callerUid: () => firebase.currentUser?.uid,
      ownerUid: demoOwnerUid,
    );
  } else {
    const latency = Duration(milliseconds: 600);
    final fake = FakeAuthService.demo(latency: latency);
    auth = fake;
    api = FakeAccountApi.demo(idToken: fake.idToken, latency: latency);
  }
  final account = AccountController(auth: auth, api: api)..start();
  runApp(
    VocalVyaparApp(
      account: account,
      languages: languages,
      demoHint: useFirebaseAuth ? null : DemoAccounts.hint,
    ),
  );
}

class VocalVyaparApp extends StatelessWidget {
  const VocalVyaparApp({
    super.key,
    required this.account,
    required this.languages,
    this.demoHint,
  });

  final AccountController account;

  /// The agent's starting language, kept on this phone (S31).
  final LanguageController languages;
  final String? demoHint;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vocal Vyapar',
      debugShowCheckedModeBanner: false,
      theme: buildSaafTheme(),
      home: AccountGate(
        account: account,
        demoHint: demoHint,
        // Signed in and in a shop: pick the language once, then the app. Replay mode until the
        // LiveKit call (P2) exists.
        home: (context, me) => LanguageGate(
          languages: languages,
          home: ReplayPickerScreen(
            me: me,
            onSignOut: account.signOut,
            languages: languages,
          ),
        ),
      ),
    );
  }
}
