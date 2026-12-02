// The account half of contract 3 (AGENTS.md), owner: Dhruv. `GET /me` says who the signed-in
// account is in which shop; `POST /shops/join {code}` makes it a helper there. The role always
// comes from these answers, never from the phone (D24). P1 runs on [FakeAccountApi]; the HTTP
// client that sends the Firebase ID token arrives with the call in P2.
abstract interface class AccountApi {
  /// `GET /me`. Throws [AccountApiException] `not_member` (404) when the account has no shop yet.
  Future<Me> me();

  /// `POST /shops/join {code}`. Throws `wrong_code` (404), `already_member` (409) or
  /// `too_many_tries` (429).
  Future<JoinResult> joinShop(String code);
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

/// `GET /me`: `{user_id, role, shop_id, shop_name, shop_code?}`.
class Me {
  const Me({
    required this.userId,
    required this.role,
    required this.shopId,
    required this.shopName,
    this.shopCode,
  });

  factory Me.fromJson(Map<String, Object?> json) => Me(
    userId: _string(json, 'user_id'),
    role: ShopRole.parse(json['role']),
    shopId: _string(json, 'shop_id'),
    shopName: _string(json, 'shop_name'),
    shopCode: json['shop_code'] as String?,
  );

  final String userId;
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

/// Shop codes are 6 capital letters and digits (R4). Spaces and case don't matter when typed.
abstract final class ShopCode {
  static const length = 6;
  static final _valid = RegExp(r'^[A-Z0-9]{6}$');

  static String normalize(String typed) =>
      typed.replaceAll(RegExp(r'\s'), '').toUpperCase();

  static bool isValid(String code) => _valid.hasMatch(code);
}
