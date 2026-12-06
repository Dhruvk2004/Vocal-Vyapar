// Contract 3 against the real Ledger API (owner: Dhruv): `GET /me`, `PUT /me` and
// `POST /shops/join` and `POST /shops`. The server reads role and shop from the account's membership (D24); the app
// only shows the answer.
import '../api/ledger_http.dart';
import 'account_api.dart';

class HttpAccountApi implements AccountApi {
  HttpAccountApi(this._http);

  final LedgerHttp _http;

  @override
  Future<Me> me() async => parsed(await _http.get('/me'), Me.fromJson);

  @override
  Future<JoinResult> joinShop(String code) async => parsed(
    await _http.post('/shops/join', {'code': code}),
    JoinResult.fromJson,
  );

  @override
  Future<CreateShopResult> createShop(String name) async => parsed(
    await _http.post('/shops', {'name': name}),
    CreateShopResult.fromJson,
  );

  @override
  Future<Me> setName(String name) async =>
      parsed(await _http.put('/me', {'name': name}), Me.fromJson);
}
