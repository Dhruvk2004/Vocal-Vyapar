// Where the account stands, and the screen that goes with it (owner: Dhruv):
// signed out → sign-in; signed in with no shop → "own a shop or work in one?", then create the shop
// (owner) or enter its code (helper); a new shop → its code to share; member with no name yet →
// "Your name", once; member → the app, with the shop name and role from `GET /me` (D24, contract 3). Every
// message the account screens show is here.
import 'package:flutter/foundation.dart';

import 'account_api.dart';
import 'auth_service.dart';

enum AccountStatus {
  /// Checking for a saved sign-in (splash, S01).
  starting,
  signedOut,

  /// Signed in; asking the Ledger API which shop this account belongs to.
  loadingShop,

  /// Signed in but in no shop yet: the person says whether they own a shop (and create it) or
  /// work in one (and enter the owner's code, S02).
  needsShopCode,

  /// The account just created its shop: the code to share with helpers shows once, then the
  /// app ([AccountController.openShop]). [AccountController.me] is set.
  shopCreated,

  /// In a shop, but the server has no name for this person yet: asked once, then saved with
  /// `PUT /me`. Email accounts carry no name; a Google sign-in normally skips this.
  needsName,

  /// In a shop; [AccountController.me] says which and in what role.
  ready,

  /// The Ledger API didn't answer. Retry or sign out.
  failed,

  /// The server won't let this account in here (it already belongs to a shop).
  refused,
}

class AccountController extends ChangeNotifier {
  AccountController({required this.auth, required this.api});

  final AuthService auth;
  final AccountApi api;

  AccountStatus _status = AccountStatus.starting;
  AccountStatus get status => _status;

  Me? _me;

  /// Who this account is in which shop, from the server. Set when [status] is ready or
  /// needsName.
  Me? get me => _me;

  /// Why the account is [AccountStatus.failed] or [AccountStatus.refused], or why it was signed
  /// out (shown once on the sign-in screen).
  String? _notice;
  String? get notice => _notice;

  String? get email => auth.currentUser?.email;

  static const unreachableMessage =
      'Couldn’t reach the shop server. Check the internet and try again.';

  static const nameRuleMessage =
      'Enter your name, up to ${PersonName.maxLength} characters.';

  void _set(AccountStatus status, {Me? me, String? notice}) {
    _status = status;
    _me = me;
    _notice = notice;
    notifyListeners();
  }

  /// Picks up a saved sign-in, if any.
  Future<void> start() async {
    if (auth.currentUser == null) {
      _set(AccountStatus.signedOut);
    } else {
      await _loadShop();
    }
  }

  /// Email sign-in. Returns the message to show, or null once signed in.
  Future<String?> signIn(String email, String password) =>
      _authenticate(() => auth.signInWithEmail(email, password));

  Future<String?> signUp(String email, String password) =>
      _authenticate(() => auth.signUpWithEmail(email, password));

  Future<String?> signInWithGoogle() =>
      _authenticate(() => auth.signInWithGoogle());

  Future<String?> _authenticate(Future<AuthUser?> Function() call) async {
    try {
      final user = await call();
      if (user == null) return null; // closed the Google sheet
    } on AuthException catch (e) {
      return e.message;
    }
    await _loadShop();
    return null;
  }

  /// Returns the message to show either way.
  Future<String> sendPasswordReset(String email) async {
    try {
      await auth.sendPasswordReset(email.trim());
      return 'If ${email.trim()} has an account, a reset link is on its way.';
    } on AuthException catch (e) {
      return e.message;
    }
  }

  /// Joins a shop as a helper. Returns the message for the code field, or null once joined.
  Future<String?> joinShop(String typed) async {
    final code = ShopCode.normalize(typed);
    if (!ShopCode.isValid(code)) {
      return 'Enter the ${ShopCode.length}-character code: capital letters and digits.';
    }
    try {
      await api.joinShop(code);
    } on AccountApiException catch (e) {
      switch (e.code) {
        case 'wrong_code':
          return 'That code doesn’t match a shop. Check it with the owner.';
        case 'too_many_tries':
          return 'Too many wrong codes. Wait a few minutes, then try again.';
        case 'already_member':
          _set(
            AccountStatus.refused,
            notice:
                'This account already belongs to a shop. One account works in one shop only.',
          );
          return null;
        case 'unauthenticated':
          await signedOutByServer();
          return null;
        default:
          return unreachableMessage;
      }
    }
    // The role comes from the server's answer, not from having typed a code.
    await _loadShop();
    return null;
  }

  static const shopNameRuleMessage =
      'Enter the shop’s name, up to ${ShopName.maxLength} characters.';

  /// Creates a shop with this account as the owner (`POST /shops`). Returns the message for the
  /// name field, or null once created (or once another screen took over).
  Future<String?> createShop(String typed) async {
    final name = ShopName.normalize(typed);
    if (!ShopName.isValid(name)) return shopNameRuleMessage;
    try {
      await api.createShop(name);
    } on AccountApiException catch (e) {
      switch (e.code) {
        case 'already_member':
          _set(
            AccountStatus.refused,
            notice:
                'This account already belongs to a shop. One account works in one shop only.',
          );
          return null;
        case 'unauthenticated':
          await signedOutByServer();
          return null;
      }
      return e.status == 422 ? shopNameRuleMessage : unreachableMessage;
    }
    // The role and the code come from the server's own answer.
    final Me me;
    try {
      me = await api.me();
    } on AccountApiException {
      // The shop exists; loading it again shows the app, or Retry.
      await _loadShop();
      return null;
    }
    _set(AccountStatus.shopCreated, me: me);
    return null;
  }

  /// From the new shop's code into the app (by way of "Your name" if the server has none).
  void openShop() {
    final me = _me;
    if (_status == AccountStatus.shopCreated && me != null) _enter(me);
  }

  /// Saves this person's name (`PUT /me`). Returns the message for the name field, or null once
  /// saved and in the shop.
  Future<String?> saveName(String typed) async {
    final name = PersonName.normalize(typed);
    if (!PersonName.isValid(name)) return nameRuleMessage;
    final Me me;
    try {
      me = await api.setName(name);
    } on AccountApiException catch (e) {
      switch (e.code) {
        case 'not_member':
          _set(AccountStatus.needsShopCode);
          return null;
        case 'unauthenticated':
          await signedOutByServer();
          return null;
      }
      return e.status == 422 ? nameRuleMessage : unreachableMessage;
    }
    _enter(me);
    return null;
  }

  Future<void> retry() => _loadShop();

  Future<void> signOut() async {
    await auth.signOut();
    _set(AccountStatus.signedOut);
  }

  Future<void> _loadShop() async {
    _set(AccountStatus.loadingShop);
    try {
      _enter(await api.me());
    } on AccountApiException catch (e) {
      switch (e.code) {
        case 'not_member':
          _set(AccountStatus.needsShopCode);
        case 'unauthenticated':
          await signedOutByServer();
        default:
          _set(AccountStatus.failed, notice: unreachableMessage);
      }
    }
  }

  /// Into the shop, by way of "Your name" while the server has none for this person.
  void _enter(Me me) => _set(
    me.name == null ? AccountStatus.needsName : AccountStatus.ready,
    me: me,
  );

  /// The server says this sign-in is no good (401 from any Ledger API call): back to sign-in with a
  /// note. Safe to call more than once: one refused call can report it twice.
  Future<void> signedOutByServer() async {
    if (_status == AccountStatus.signedOut) return;
    _set(AccountStatus.signedOut, notice: signedOutNotice);
    await auth.signOut();
  }

  static const signedOutNotice = 'Please sign in again.';
}
