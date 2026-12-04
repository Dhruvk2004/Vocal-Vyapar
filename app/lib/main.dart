// Counter app entry point (owner: Dhruv). Screens are built only for states that contract-1 events
// or the Ledger API drive. The account comes first: sign in, join a shop (D24), pick the agent's
// starting language once (S31), then the app.
import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'account/account_api.dart';
import 'account/account_controller.dart';
import 'account/auth_service.dart';
import 'account/fake_account.dart';
import 'account/firebase_auth_service.dart';
import 'account/http_account_api.dart';
import 'api/ledger_http.dart';
import 'call/call_room.dart';
import 'call/call_token.dart';
import 'call/live_sitting.dart';
import 'call/livekit_room_link.dart';
import 'call/mic_permission.dart';
import 'events/livekit_room_feed.dart';
import 'language/browser_language_store.dart';
import 'language/call_language.dart';
import 'ledger/approvals.dart';
import 'ledger/http_approvals.dart';
import 'ledger/http_ledger_reads.dart';
import 'ledger/ledger_reads.dart';
import 'ledger/sample_ledger.dart';
import 'notify/approval_pushes.dart';
import 'screens/account/account_gate.dart';
import 'screens/home/home_screen.dart';
import 'screens/phone_width.dart';
import 'screens/language/language_picker_screen.dart';
import 'state/call_controller.dart';
import 'theme/font_licenses.dart';
import 'theme/saaf_theme.dart';
import 'web_firebase.dart';

/// `--dart-define=FIREBASE_AUTH=true` signs in with Firebase (P2). Without it the app runs on the
/// demo accounts, so replays and phone checks need no network.
const useFirebaseAuth = bool.fromEnvironment('FIREBASE_AUTH');

/// The demo shop's owner until the Ledger API and its seed exist (R21): the owner account's
/// Firebase uid, passed at build time, never committed.
const demoOwnerUid = String.fromEnvironment('DEMO_OWNER_UID');

/// The Ledger API (contract 3), e.g. `--dart-define=LEDGER_API_URL=https://…`. HTTPS, or plain
/// HTTP to this computer for the dev token maker (`app/tool/dev_token.py --serve`). Without it
/// there is no live counter, only replays.
const ledgerApiUrl = String.fromEnvironment('LEDGER_API_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  // A phone keeps the starting language in a file; a browser in localStorage (S31).
  final languages = LanguageController(
    kIsWeb
        ? browserLanguageStore()
        : FileLanguageStore(getApplicationSupportDirectory),
  )..load();
  final AuthService auth;
  final AccountApi api;
  // Firebase ID token on every call; the demo token in demo mode (accepted by the dev token maker).
  LedgerHttp? ledger;
  ApprovalPushes? pushes;
  if (useFirebaseAuth) {
    // Reads android/app/google-services.json (gitignored) through the google-services plugin.
    // google-services.json on Android; the web app's options in a browser (web_firebase.dart).
    await Firebase.initializeApp(options: webFirebaseOptions());
    final firebase = await FirebaseAuthService.restore();
    auth = firebase;
    if (ledgerApiUrl.isNotEmpty) {
      ledger = LedgerHttp(
        baseUrl: Uri.parse(ledgerApiUrl),
        idToken: firebase.idToken,
      );
      api = HttpAccountApi(ledger);
    } else {
      // No Ledger API yet: a local stand-in answers GET /me (R21).
      api = FakeAccountApi.standIn(
        idToken: firebase.idToken,
        callerUid: () => firebase.currentUser?.uid,
        ownerUid: demoOwnerUid,
      );
    }
  } else {
    const latency = Duration(milliseconds: 600);
    final fake = FakeAuthService.demo(latency: latency);
    auth = fake;
    api = FakeAccountApi.demo(idToken: fake.idToken, latency: latency);
    if (ledgerApiUrl.isNotEmpty) {
      ledger = LedgerHttp(
        baseUrl: Uri.parse(ledgerApiUrl),
        idToken: fake.idToken,
      );
    }
  }
  // No push in the browser: a held sale still opens from the owner's Today list (approval_id).
  if (useFirebaseAuth && !kIsWeb) {
    final http = ledger;
    pushes = FcmApprovalPushes.firebase(
      // No Ledger API yet: nothing to register with, but taps still open the approval.
      register: http == null ? (_) async {} : registerDevice(http),
    );
  }
  // With a Ledger API the homes, bills and approvals all read the real shop. Without one, one sample
  // store, so an answer given on the sample approval shows on the sample homes too.
  final samples = SampleApprovals();
  final Approvals approvals = ledger == null ? samples : HttpApprovals(ledger);
  final LedgerReads? liveReads = ledger == null
      ? null
      : HttpLedgerReads(ledger);
  final tokens = ledger == null ? null : HttpCallTokenApi(ledger);
  final account = AccountController(auth: auth, api: api)..start();
  // Any Ledger API call the server refuses as signed out sends the app back to sign-in.
  ledger?.onSignedOut = () => unawaited(account.signedOutByServer());
  runApp(
    VocalVyaparApp(
      account: account,
      languages: languages,
      demoHint: useFirebaseAuth ? null : DemoAccounts.hint,
      newSitting: tokens == null
          ? null
          : () => liveSitting(tokens, () => languages.language),
      approvals: approvals,
      readsFor: (me) =>
          liveReads ?? SampleLedgerReads(role: me.role, approvals: samples),
      pushes: pushes,
    ),
  );
}

/// One live sitting on a real LiveKit room, in the language picked on this phone (S31).
LiveSitting liveSitting(
  CallTokenApi tokens,
  CallLanguage? Function() language,
) => LiveSitting(
  tokens: tokens,
  language: () => language() ?? CallLanguage.hi,
  room: CallRoom(
    newLink: LiveKitRoomLink.new,
    mic: const SystemMicPermission(),
  ),
  feedFor: (link) => LiveKitRoomFeed((link as LiveKitRoomLink).room),
  calls: CallController(),
);

/// No Ledger API reads yet (contract 2): the homes show sample entries, and say so.
LedgerReads sampleReads(Me me) => SampleLedgerReads(role: me.role);

class VocalVyaparApp extends StatelessWidget {
  const VocalVyaparApp({
    super.key,
    required this.account,
    required this.languages,
    this.demoHint,
    this.newSitting,
    this.readsFor = sampleReads,
    this.approvals,
    this.pushes,
  });

  final AccountController account;

  /// The agent's starting language, kept on this phone (S31).
  final LanguageController languages;
  final String? demoHint;

  /// Set when the Ledger API's token route is configured: the live counter.
  final LiveSitting Function()? newSitting;

  /// The homes' data. Sample data until contract 2's read endpoints exist.
  final LedgerReads Function(Me me) readsFor;

  /// The owner's approvals (S20). A sample until the Ledger API's routes exist.
  final Approvals? approvals;

  /// Approval pushes, in the Firebase build.
  final ApprovalPushes? pushes;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vocal Vyapar',
      debugShowCheckedModeBanner: false,
      theme: buildSaafTheme(),
      builder: kIsWeb
          ? (context, child) => PhoneWidth(child: child ?? const SizedBox())
          : null,
      home: AccountGate(
        account: account,
        demoHint: demoHint,
        // Signed in and in a shop: pick the language once, then the home for the role (R22).
        home: (context, me) => LanguageGate(
          languages: languages,
          home: HomeScreen(
            me: me,
            reads: readsFor(me),
            languages: languages,
            onSignOut: account.signOut,
            newSitting: newSitting,
            approvals: approvals,
            pushes: pushes,
          ),
        ),
      ),
    );
  }
}
