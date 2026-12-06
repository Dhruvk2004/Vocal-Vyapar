// The account half of contract 3 (AGENTS.md), owner: Dhruv. `GET /me` says who the signed-in
// account is in which shop; `POST /shops/join {code}` makes it a helper there; `POST /shops {name}`
// creates a shop with it as the owner. The role always
// comes from these answers, never from the phone (D24). P1 runs on [FakeAccountApi]; the HTTP
// client that sends the Firebase ID token arrives with the call in P2.
abstract interface class AccountApi {
  /// `GET /me`. Throws [AccountApiException] `not_member` (404) when the account has no shop yet.
  Future<Me> me();

  /// `POST /shops/join {code}`. Throws `wrong_code` (404), `already_member` (409) or
  /// `too_many_tries` (429).
  Future<JoinResult> joinShop(String code);

  /// `PUT /me {name}`: the person's own name, asked once after sign-in when [Me.name] is null.
  /// Returns the same answer as [me]. Throws 422 for a name the server won't take (see
  /// [PersonName]) and `not_member` (404), so call it only once [me] has answered.
  Future<Me> setName(String name);

  /// `POST /shops {name}`: a new shop with this account as its owner. It starts as a copy of the
  /// demo shop's products and customers, so a sale works by voice at once. Throws
  /// `already_member` (409) when the account is in any shop, 422 for a name the server won't take
  /// (see [ShopName]). [me] then answers with the owner role and the code.
  Future<CreateShopResult> createShop(String name);
}

enum ShopRole {
  owner,
  helper;

  static ShopRole parse(Object? value) => switch (value) {
    'owner' => ShopRole.owner,
    'helper' => ShopRole.helper,
    _ => throw FormatException('Unknown role: $value'),
  };

  String get label => switch (this) {
    ShopRole.owner => 'Owner',
    ShopRole.helper => 'Helper',
  };
}

/// `GET /me`: `{user_id, name, role, shop_id, shop_name, shop_code?}`.
class Me {
  const Me({
    required this.userId,
    required this.role,
    required this.shopId,
    required this.shopName,
    this.name,
    this.shopCode,
  });

  factory Me.fromJson(Map<String, Object?> json) => Me(
    userId: _string(json, 'user_id'),
    name: switch (json['name']) {
      final String n when n.trim().isNotEmpty => n,
      _ => null,
    },
    role: ShopRole.parse(json['role']),
    shopId: _string(json, 'shop_id'),
    shopName: _string(json, 'shop_name'),
    shopCode: json['shop_code'] as String?,
  );

  final String userId;

  /// What the shop calls this person ("entered by", the owner's push). Null until they give it:
  /// the app then asks once ("Your name"). A Google sign-in gets the Google name from the server.
  final String? name;

  final ShopRole role;
  final String shopId;
  final String shopName;

  /// The code helpers enter to join. Sent to owners only.
  final String? shopCode;
}

/// `POST /shops/join`: `{shop_id, shop_name, role: "helper"}`.
class JoinResult {
  const JoinResult({
    required this.shopId,
    required this.shopName,
    required this.role,
  });

  factory JoinResult.fromJson(Map<String, Object?> json) => JoinResult(
    shopId: _string(json, 'shop_id'),
    shopName: _string(json, 'shop_name'),
    role: ShopRole.parse(json['role']),
  );

  final String shopId;
  final String shopName;
  final ShopRole role;
}

/// `POST /shops`: `{shop_id, shop_name, code, role: "owner"}`.
class CreateShopResult {
  const CreateShopResult({
    required this.shopId,
    required this.shopName,
    required this.code,
  });

  factory CreateShopResult.fromJson(Map<String, Object?> json) =>
      CreateShopResult(
        shopId: _string(json, 'shop_id'),
        shopName: _string(json, 'shop_name'),
        code: _string(json, 'code'),
      );

  final String shopId;
  final String shopName;
  final String code;
}

String _string(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String && value.isNotEmpty) return value;
  throw FormatException('Missing $key');
}

/// An error answer from the Ledger API: HTTP status and the contract's error code.
class AccountApiException implements Exception {
  const AccountApiException(this.status, this.code);

  /// No answer at all (offline, timeout).
  const AccountApiException.unreachable() : status = 0, code = 'unreachable';

  final int status;

  /// `not_member`, `wrong_code`, `already_member`, `too_many_tries`, `unauthenticated`, …
  final String code;

  @override
  String toString() => 'AccountApiException($status, $code)';
}

/// A person's name for `PUT /me`: trimmed, 1–40 characters, the same rule the server checks.
/// Characters are counted as the server (Python) counts them, so a Devanagari or Tamil name
/// isn't cut short by Dart's UTF-16 length.
abstract final class PersonName {
  static const maxLength = 40;

  static String normalize(String typed) => typed.trim();

  static bool isValid(String name) {
    final length = name.runes.length;
    return length >= 1 && length <= maxLength;
  }
}

/// A shop's name for `POST /shops`: trimmed, 1–40 characters, the server's rule, counted as
/// [PersonName] counts.
abstract final class ShopName {
  static const maxLength = 40;

  static String normalize(String typed) => typed.trim();

  static bool isValid(String name) {
    final length = name.runes.length;
    return length >= 1 && length <= maxLength;
  }
}

/// Shop codes are 6 capital letters and digits (R4). Spaces and case don't matter when typed.
abstract final class ShopCode {
  static const length = 6;
  static final _valid = RegExp(r'^[A-Z0-9]{6}$');

  static String normalize(String typed) =>
      typed.replaceAll(RegExp(r'\s'), '').toUpperCase();

  static bool isValid(String code) => _valid.hasMatch(code);
}
