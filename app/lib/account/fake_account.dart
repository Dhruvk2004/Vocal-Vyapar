// In-memory stand-ins for Firebase Authentication and the account routes of the Ledger API
// (contract 3), owner: Dhruv. Used by tests and by the app until P2. They behave like the real
// ones where the screens can tell: Firebase's error codes, and a server that reads the account
// from the ID token and the role from the membership, never from the request.
import 'account_api.dart';
import 'auth_service.dart';

/// Demo accounts for trying the app on a phone before Firebase is wired in. Not real accounts.
abstract final class DemoAccounts {
  static const shopName = 'Sharma Kirana Store';
  static const shopCode = 'K7M2QX';
  static const ownerEmail = 'owner@demo.test';
  static const helperEmail = 'helper@demo.test';
  static const password = 'demo1234';
  static const googleEmail = 'shopkeeper@gmail.test';

  /// The name the server takes from the demo Google account. Email accounts carry no name, so the
  /// demo owner and helper are asked for theirs once ("Your name").
  static const googleName = 'Suresh Kumar';

  /// Every demo account with a name already given, for tests that aren't about "Your name".
  static Map<String, String> get names => {
    FakeAuthService.uidFor(ownerEmail): 'Mohan Sharma',
    FakeAuthService.uidFor(helperEmail): 'Ramu',
    FakeAuthService.uidFor(googleEmail): googleName,
  };

  static String get hint =>
      'Demo sign-in: $ownerEmail or $helperEmail, password $password. '
      'A new account joins with shop code $shopCode.';
}

class FakeAuthService implements AuthService {
  FakeAuthService({
    Map<String, String> accounts = const {},
    this.googleEmail,
    this.latency = Duration.zero,
  }) : _passwords = {...accounts};

  /// The owner and a helper of the demo shop, plus a Google account with no shop yet.
  factory FakeAuthService.demo({Duration latency = Duration.zero}) =>
      FakeAuthService(
        accounts: {
          DemoAccounts.ownerEmail: DemoAccounts.password,
          DemoAccounts.helperEmail: DemoAccounts.password,
        },
        googleEmail: DemoAccounts.googleEmail,
        latency: latency,
      );

  final Map<String, String> _passwords;

  /// The account "Continue with Google" picks; null acts as the user closing the sheet.
  final String? googleEmail;
  final Duration latency;

  /// Set to make the next call fail, e.g. `network-request-failed`.
  String? failNextWith;

  AuthUser? _current;

  @override
  AuthUser? get currentUser => _current;

  /// The uid an email gets: stable, so the fake server can find its membership.
  static String uidFor(String email) => 'u-${email.split('@').first}';

  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  Future<void> _call() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final code = failNextWith;
    if (code != null) {
      failNextWith = null;
      throw AuthException(code);
    }
  }

  AuthUser _signIn(String email) =>
      _current = AuthUser(uid: uidFor(email), email: email);

  @override
  Future<AuthUser> signInWithEmail(String email, String password) async {
    await _call();
    final key = email.trim().toLowerCase();
    if (!_email.hasMatch(key)) throw const AuthException('invalid-email');
    if (_passwords[key] != password) {
      throw const AuthException('invalid-credential');
    }
    return _signIn(key);
  }

  @override
  Future<AuthUser> signUpWithEmail(String email, String password) async {
    await _call();
    final key = email.trim().toLowerCase();
    if (!_email.hasMatch(key)) throw const AuthException('invalid-email');
    if (_passwords.containsKey(key)) {
      throw const AuthException('email-already-in-use');
    }
    if (password.length < 6) throw const AuthException('weak-password');
    _passwords[key] = password;
    return _signIn(key);
  }

  @override
  Future<AuthUser?> signInWithGoogle() async {
    await _call();
    final email = googleEmail;
    return email == null ? null : _signIn(email);
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    await _call();
    // Like Firebase with email enumeration protection: no hint whether the account exists.
    if (!_email.hasMatch(email.trim())) {
      throw const AuthException('invalid-email');
    }
  }

  @override
  Future<void> signOut() async => _current = null;

  @override
  Future<String?> idToken() async {
    final user = _current;
    return user == null ? null : 'fake-id-token:${user.uid}';
  }
}

class FakeAccountApi implements AccountApi {
  FakeAccountApi({
    required this.idToken,
    required Map<String, ({String name, String code})> shops,
    Map<String, ({String shopId, ShopRole role})> members = const {},
    Map<String, String> names = const {},
    this.maxWrongCodes = 5,
    this.latency = Duration.zero,
    this.callerUid,
  }) : shops = {...shops},
       _members = {...members},
       _names = {...names};

  /// The demo shop with its owner and one helper. [names] defaults to only the Google account's
  /// (filled from Google, as the server does), so the owner and helper are asked once.
  factory FakeAccountApi.demo({
    required Future<String?> Function() idToken,
    Map<String, String>? names,
    Duration latency = Duration.zero,
  }) => FakeAccountApi(
    idToken: idToken,
    shops: {
      'shop-demo': (name: DemoAccounts.shopName, code: DemoAccounts.shopCode),
    },
    members: {
      FakeAuthService.uidFor(DemoAccounts.ownerEmail): (
        shopId: 'shop-demo',
        role: ShopRole.owner,
      ),
      FakeAuthService.uidFor(DemoAccounts.helperEmail): (
        shopId: 'shop-demo',
        role: ShopRole.helper,
      ),
    },
    // Like the server filling a Google account's name on its first `GET /me`.
    names:
        names ??
        {
          FakeAuthService.uidFor(DemoAccounts.googleEmail):
              DemoAccounts.googleName,
        },
    latency: latency,
  );

  /// Stand-in for the Ledger API while real Firebase sign-in runs ahead of it (P2, until contract 3
  /// is deployed): the demo shop, owned by [ownerUid] if given (R21: the owner is linked by uid);
  /// every other account joins as a helper with the shop code.
  factory FakeAccountApi.standIn({
    required Future<String?> Function() idToken,
    required String? Function() callerUid,
    String? ownerUid,
  }) => FakeAccountApi(
    idToken: idToken,
    callerUid: callerUid,
    shops: {
      'shop-demo': (name: DemoAccounts.shopName, code: DemoAccounts.shopCode),
    },
    members: {
      if (ownerUid != null && ownerUid.isNotEmpty)
        ownerUid: (shopId: 'shop-demo', role: ShopRole.owner),
    },
  );

  /// Where the bearer token comes from, as the real client reads it before each call.
  final Future<String?> Function() idToken;
  final Map<String, ({String name, String code})> shops;

  /// One membership per account (D24).
  final Map<String, ({String shopId, ShopRole role})> _members;

  /// Each account's own name (`PUT /me`); absent until given.
  final Map<String, String> _names;
  final int maxWrongCodes;
  final Duration latency;
  final _wrongCodes = <String, int>{};

  /// With a real ID token the fake can't read the uid out of it (only the server can check it), so
  /// [standIn] passes the signed-in uid here. Null: the uid is read from the fake token.
  final String? Function()? callerUid;

  /// Set to make the next call get no answer (offline).
  bool failNext = false;

  /// The caller's uid, read from the token the way the server checks it.
  Future<String> _caller() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (failNext) {
      failNext = false;
      throw const AccountApiException.unreachable();
    }
    final token = await idToken();
    final uidOf = callerUid;
    if (uidOf != null) {
      final uid = uidOf();
      if (token == null || uid == null) {
        throw const AccountApiException(401, 'unauthenticated');
      }
      return uid;
    }
    const prefix = 'fake-id-token:';
    if (token == null || !token.startsWith(prefix)) {
      throw const AccountApiException(401, 'unauthenticated');
    }
    return token.substring(prefix.length);
  }

  @override
  Future<Me> me() async {
    final uid = await _caller();
    final member = _members[uid];
    if (member == null) throw const AccountApiException(404, 'not_member');
    final shop = shops[member.shopId]!;
    return Me.fromJson({
      'user_id': uid,
      'name': _names[uid],
      'role': member.role.name,
      'shop_id': member.shopId,
      'shop_name': shop.name,
      if (member.role == ShopRole.owner) 'shop_code': shop.code,
    });
  }

  @override
  Future<Me> setName(String name) async {
    final uid = await _caller();
    if (!_members.containsKey(uid)) {
      throw const AccountApiException(404, 'not_member');
    }
    final trimmed = PersonName.normalize(name);
    // FastAPI's own 422 carries no single code; the app goes by the status.
    if (!PersonName.isValid(trimmed)) {
      throw const AccountApiException(422, 'http_422');
    }
    _names[uid] = trimmed;
    return me();
  }

  @override
  Future<CreateShopResult> createShop(String name) async {
    final uid = await _caller();
    if (_members.containsKey(uid)) {
      throw const AccountApiException(409, 'already_member');
    }
    final trimmed = ShopName.normalize(name);
    if (!ShopName.isValid(trimmed)) {
      throw const AccountApiException(422, 'http_422');
    }
    final shopId = 'shop-${shops.length + 1}';
    // Never 0, O, 1 or I, as the server makes them; unique among this fake's shops.
    var n = shops.length;
    String code;
    do {
      code = List.generate(
        ShopCode.length,
        (i) => _codeLetters[(n * 7 + i * 5 + 3) % _codeLetters.length],
      ).join();
      n++;
    } while (shops.values.any((s) => s.code == code));
    shops[shopId] = (name: trimmed, code: code);
    _members[uid] = (shopId: shopId, role: ShopRole.owner);
    return CreateShopResult(shopId: shopId, shopName: trimmed, code: code);
  }

  static const _codeLetters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  @override
  Future<JoinResult> joinShop(String code) async {
    final uid = await _caller();
    if ((_wrongCodes[uid] ?? 0) >= maxWrongCodes) {
      throw const AccountApiException(429, 'too_many_tries');
    }
    if (_members.containsKey(uid)) {
      throw const AccountApiException(409, 'already_member');
    }
    final match = shops.entries.where((s) => s.value.code == code);
    if (match.isEmpty) {
      _wrongCodes[uid] = (_wrongCodes[uid] ?? 0) + 1;
      throw const AccountApiException(404, 'wrong_code');
    }
    final shop = match.first;
    _members[uid] = (shopId: shop.key, role: ShopRole.helper);
    return JoinResult.fromJson({
      'shop_id': shop.key,
      'shop_name': shop.value.name,
      'role': 'helper',
    });
  }
}
