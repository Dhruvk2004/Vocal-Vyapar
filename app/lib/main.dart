// Counter app entry point (owner: Dhruv). Screens are built only for states that contract-1 events
// or the Ledger API drive. The account comes first: sign in, join a shop (D24), pick the agent's
// starting language once (S31), then the app.
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'account/account_controller.dart';
import 'account/fake_account.dart';
import 'language/call_language.dart';
import 'screens/account/account_gate.dart';
import 'screens/language/language_picker_screen.dart';
import 'screens/replay/replay_screens.dart';
import 'theme/font_licenses.dart';
import 'theme/saaf_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  final languages = LanguageController(
    FileLanguageStore(getApplicationSupportDirectory),
  )..load();
  // Demo accounts until Firebase Authentication and the Ledger API are wired in (P2).
  const latency = Duration(milliseconds: 600);
  final auth = FakeAuthService.demo(latency: latency);
  final api = FakeAccountApi.demo(idToken: auth.idToken, latency: latency);
  final account = AccountController(auth: auth, api: api)..start();
  runApp(
    VocalVyaparApp(
      account: account,
      languages: languages,
      demoHint: DemoAccounts.hint,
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
