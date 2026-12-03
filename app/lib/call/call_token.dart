// The call's join details (contract 3, owner: Dhruv): `POST /livekit/token {language}` returns
// `{url, token, room}`. The server picks a new room per sitting and sets role, shop and language
// for the agent (R1–R5); the phone sends only the language and holds no LiveKit secret.
import '../account/account_api.dart';
import '../api/ledger_http.dart';
import '../language/call_language.dart';

/// Where and how to join one sitting's LiveKit room.
class CallToken {
  const CallToken({required this.url, required this.token, required this.room});

  factory CallToken.fromJson(Map<String, Object?> json) {
    String text(String key) {
      final value = json[key];
      if (value is String && value.isNotEmpty) return value;
      throw FormatException('Missing $key');
    }

    final url = Uri.parse(text('url'));
    // LiveKit Cloud is wss://; plain ws:// would send the call unencrypted.
    if (url.scheme != 'wss') throw const FormatException('url must be wss');
    return CallToken(
      url: url.toString(),
      token: text('token'),
      room: text('room'),
    );
  }

  final String url;

  /// The participant's LiveKit access token (10-minute expiry). Never logged.
  final String token;
  final String room;

  @override
  String toString() => 'CallToken(room: $room)';
}

abstract interface class CallTokenApi {
  /// Throws [AccountApiException]: `not_member` (403), `too_many_tries` (429),
  /// `unauthenticated` (401), `unreachable` (0).
  Future<CallToken> token(CallLanguage language);
}

class HttpCallTokenApi implements CallTokenApi {
  HttpCallTokenApi(this._http);

  final LedgerHttp _http;

  @override
  Future<CallToken> token(CallLanguage language) async => parsed(
    await _http.post('/livekit/token', {'language': language.code}),
    CallToken.fromJson,
  );
}
