// Counter app entry point (owner: Dhruv). Screens are built only for states that contract-1 events
// or the Ledger API drive. The account comes first: sign in, join a shop, then the app (D24).
import 'package:flutter/material.dart';

import 'account/account_controller.dart';
import 'account/fake_account.dart';
import 'screens/account/account_gate.dart';
import 'screens/replay/replay_screens.dart';
import 'theme/font_licenses.dart';
import 'theme/saaf_theme.dart';

void main() {
  registerFontLicenses();
  // Demo accounts until Firebase Authentication and the Ledger API are wired in (P2).
  const latency = Duration(milliseconds: 600);
  final auth = FakeAuthService.demo(latency: latency);
  final api = FakeAccountApi.demo(idToken: auth.idToken, latency: latency);
  final account = AccountController(auth: auth, api: api)..start();
  runApp(VocalVyaparApp(account: account, demoHint: DemoAccounts.hint));
}

class VocalVyaparApp extends StatelessWidget {
  const VocalVyaparApp({super.key, required this.account, this.demoHint});

  final AccountController account;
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
        // Replay mode until the LiveKit call (P2) exists.
        home: (context, me) =>
            ReplayPickerScreen(me: me, onSignOut: account.signOut),
      ),
    );
  }
}
