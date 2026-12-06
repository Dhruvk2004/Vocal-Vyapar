// Contract 3 client on a mock HTTP server: each route sends the right method, path, body and
// `Authorization: Bearer <ID token>` (R4); answers parse; every error code in the contract comes
// back as the same AccountApiException code; no network, timeouts and bad answers never crash;
// plain HTTP and plain WebSocket are refused.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/account/account_controller.dart';
import 'package:vocal_vyapar/account/fake_account.dart';
import 'package:vocal_vyapar/account/http_account_api.dart';
import 'package:vocal_vyapar/api/ledger_http.dart';
import 'package:vocal_vyapar/call/call_token.dart';
import 'package:vocal_vyapar/language/call_language.dart';

final _base = Uri.parse('https://ledger.example.run.app');

Matcher _apiError(int status, String code) => throwsA(
  isA<AccountApiException>()
      .having((e) => e.status, 'status', status)
      .having((e) => e.code, 'code', code),
);

void main() {
  late List<http.Request> sent;
  String? token;

  LedgerHttp client(
    Future<http.Response> Function(http.Request) handler, {
    Duration timeout = const Duration(seconds: 15),
  }) => LedgerHttp(
    baseUrl: _base,
    idToken: () async => token,
    timeout: timeout,
    client: MockClient((request) {
      sent.add(request);
      return handler(request);
    }),
  );

  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  setUp(() {
    sent = [];
    token = 'firebase-jwt';
  });

  group('GET /me', () {
    test('sends the ID token and reads the owner answer', () async {
      final api = HttpAccountApi(
        client(
          (_) async => json({
            'user_id': 'u1',
            'role': 'owner',
            'shop_id': 's1',
            'shop_name': 'Sharma Kirana Store',
            'shop_code': 'K7M2QX',
          }),
        ),
      );
      final me = await api.me();
      expect(me.role, ShopRole.owner);
      expect(me.shopCode, 'K7M2QX');
      final request = sent.single;
      expect(request.method, 'GET');
      expect(request.url.toString(), 'https://ledger.example.run.app/me');
      expect(request.headers['Authorization'], 'Bearer firebase-jwt');
    });

    test('a helper gets no shop code', () async {
      final api = HttpAccountApi(
        client(
          (_) async => json({
            'user_id': 'u2',
            'role': 'helper',
            'shop_id': 's1',
            'shop_name': 'Sharma Kirana Store',
          }),
        ),
      );
      final me = await api.me();
      expect(me.role, ShopRole.helper);
      expect(me.shopCode, isNull);
    });

    test('404 not_member, in either error body shape', () async {
      for (final body in [
        {'detail': 'not_member'},
        {'error': 'not_member'},
        {
          'detail': {'code': 'not_member', 'message': 'No shop yet'},
        },
      ]) {
        final api = HttpAccountApi(client((_) async => json(body, 404)));
        await expectLater(api.me(), _apiError(404, 'not_member'));
      }
    });

    test('a 404 without a code is not read as not_member', () async {
      final api = HttpAccountApi(
        client((_) async => json({'detail': 'Not Found'}, 404)),
      );
      await expectLater(api.me(), _apiError(404, 'http_404'));
    });

    test('a role the app does not know is a bad answer, not a crash', () async {
      final api = HttpAccountApi(
        client(
          (_) async => json({
            'user_id': 'u1',
            'role': 'admin',
            'shop_id': 's1',
            'shop_name': 'X',
          }),
        ),
      );
      await expectLater(api.me(), _apiError(200, 'bad_response'));
    });

    test('a non-JSON answer is a bad answer', () async {
      final api = HttpAccountApi(
        client((_) async => http.Response('<html>oops</html>', 200)),
      );
      await expectLater(api.me(), _apiError(200, 'bad_response'));
    });
  });

  group('POST /shops/join', () {
    test('sends the code as JSON and reads the helper answer', () async {
      final api = HttpAccountApi(
        client(
          (_) async => json({
            'shop_id': 's1',
            'shop_name': 'Sharma Kirana Store',
            'role': 'helper',
          }),
        ),
      );
      final joined = await api.joinShop('K7M2QX');
      expect(joined.role, ShopRole.helper);
      final request = sent.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/shops/join');
      expect(request.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(request.body), {'code': 'K7M2QX'});
    });

    test('wrong_code 404, already_member 409, too_many_tries 429', () async {
      for (final (status, code) in [
        (404, 'wrong_code'),
        (409, 'already_member'),
        (429, 'too_many_tries'),
      ]) {
        final api = HttpAccountApi(
          client((_) async => json({'detail': code}, status)),
        );
        await expectLater(api.joinShop('ZZZZZZ'), _apiError(status, code));
      }
    });

    test('a 429 with no body is still too_many_tries', () async {
      final api = HttpAccountApi(client((_) async => http.Response('', 429)));
      await expectLater(
        api.joinShop('ZZZZZZ'),
        _apiError(429, 'too_many_tries'),
      );
    });
  });

  group('POST /shops', () {
    test('sends the name as JSON and reads the new shop and code', () async {
      final api = HttpAccountApi(
        client(
          (_) async => json({
            'shop_id': 'shop-1a2b3c4d',
            'shop_name': 'Gupta General Store',
            'code': 'H4KP9W',
            'role': 'owner',
          }, 201),
        ),
      );
      final made = await api.createShop('Gupta General Store');
      expect(made.shopId, 'shop-1a2b3c4d');
      expect(made.shopName, 'Gupta General Store');
      expect(made.code, 'H4KP9W');
      final request = sent.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/shops');
      expect(jsonDecode(request.body), {'name': 'Gupta General Store'});
    });

    test('already_member 409 and a 422 come back as errors', () async {
      for (final (status, code) in [
        (409, 'already_member'),
        (401, 'unauthenticated'),
      ]) {
        final api = HttpAccountApi(
          client((_) async => json({'detail': code}, status)),
        );
        await expectLater(api.createShop('X'), _apiError(status, code));
      }
      final api = HttpAccountApi(
        client(
          (_) async => json({
            'detail': [
              {'msg': 'too long'},
            ],
          }, 422),
        ),
      );
      await expectLater(
        api.createShop('X'),
        throwsA(
          isA<AccountApiException>().having((e) => e.status, 'status', 422),
        ),
      );
    });
  });

  group('POST /livekit/token', () {
    test('sends only the language and reads url, token and room', () async {
      final api = HttpCallTokenApi(
        client(
          (_) async => json({
            'url': 'wss://vocal-vyapar.livekit.cloud',
            'token': 'lk-jwt',
            'room': 'vv-s1-u1-ab12cd',
          }),
        ),
      );
      final call = await api.token(CallLanguage.ta);
      expect(call.url, 'wss://vocal-vyapar.livekit.cloud');
      expect(call.room, 'vv-s1-u1-ab12cd');
      expect(call.token, 'lk-jwt');
      final request = sent.single;
      expect(request.url.path, '/livekit/token');
      expect(jsonDecode(request.body), {'language': 'ta'});
      expect(request.headers['Authorization'], 'Bearer firebase-jwt');
    });

    test('the access token never shows in logs', () {
      const call = CallToken(url: 'wss://x', token: 'secret-jwt', room: 'r1');
      expect(call.toString(), isNot(contains('secret-jwt')));
    });

    test('403 not_member and 429 come back as their codes', () async {
      for (final (status, code) in [
        (403, 'not_member'),
        (429, 'too_many_tries'),
      ]) {
        final api = HttpCallTokenApi(
          client((_) async => json({'detail': code}, status)),
        );
        await expectLater(api.token(CallLanguage.hi), _apiError(status, code));
      }
    });

    test('a plain ws:// room address is refused', () async {
      final api = HttpCallTokenApi(
        client(
          (_) async =>
              json({'url': 'ws://insecure', 'token': 't', 'room': 'r'}),
        ),
      );
      await expectLater(
        api.token(CallLanguage.hi),
        _apiError(200, 'bad_response'),
      );
    });

    test('a missing field is a bad answer', () async {
      final api = HttpCallTokenApi(
        client((_) async => json({'url': 'wss://x', 'room': 'r'})),
      );
      await expectLater(
        api.token(CallLanguage.hi),
        _apiError(200, 'bad_response'),
      );
    });
  });

  group('every call', () {
    test('signed out: nothing is sent, unauthenticated', () async {
      token = null;
      final api = HttpAccountApi(client((_) async => json({})));
      await expectLater(api.me(), _apiError(401, 'unauthenticated'));
      expect(sent, isEmpty);
    });

    test('401 from the server is unauthenticated', () async {
      final api = HttpAccountApi(client((_) async => http.Response('', 401)));
      await expectLater(api.me(), _apiError(401, 'unauthenticated'));
    });

    test('signed out, either way: the app is told once per call', () async {
      var told = 0;
      final refused = client((_) async => http.Response('', 401))
        ..onSignedOut = () => told++;
      await expectLater(refused.get('/me'), _apiError(401, 'unauthenticated'));
      expect(told, 1);

      token = null;
      final noSignIn = client((_) async => json({}))
        ..onSignedOut = () => told++;
      await expectLater(noSignIn.get('/me'), _apiError(401, 'unauthenticated'));
      expect(told, 2);
    });

    test('other refusals and failures are not a sign-out', () async {
      var told = 0;
      for (final status in [403, 404, 409, 429, 500]) {
        final ledger = client(
          (_) async => json({'detail': 'not_member'}, status),
        )..onSignedOut = () => told++;
        await expectLater(
          ledger.get('/me'),
          throwsA(isA<AccountApiException>()),
        );
      }
      expect(told, 0);
    });

    test('a server error is server_error', () async {
      final api = HttpAccountApi(
        client((_) async => http.Response('Internal Server Error', 503)),
      );
      await expectLater(api.me(), _apiError(503, 'server_error'));
    });

    test('no network is unreachable', () async {
      final api = HttpAccountApi(
        client((_) async => throw http.ClientException('Failed host lookup')),
      );
      await expectLater(api.me(), _apiError(0, 'unreachable'));
    });

    test('no answer within the time limit is unreachable', () async {
      final api = HttpAccountApi(
        client(
          (_) => Completer<http.Response>().future,
          timeout: const Duration(milliseconds: 50),
        ),
      );
      await expectLater(api.me(), _apiError(0, 'unreachable'));
    });
  });

  group('base address', () {
    test(
      'HTTPS anywhere; plain HTTP only to this computer or the emulator',
      () {
        for (final ok in [
          'https://ledger.example.run.app',
          'http://localhost:8000',
          'http://127.0.0.1:8000',
          'http://10.0.2.2:8000',
        ]) {
          expect(LedgerHttp.checkedBaseUrl(Uri.parse(ok)).toString(), '$ok/');
        }
        for (final bad in [
          'http://ledger.example.run.app',
          'ftp://x',
          'ledger',
        ]) {
          expect(
            () => LedgerHttp.checkedBaseUrl(Uri.parse(bad)),
            throwsArgumentError,
          );
        }
      },
    );

    test('a path on the base address is kept', () async {
      final http = LedgerHttp(
        baseUrl: Uri.parse('https://ledger.example.run.app/api/'),
        idToken: () async => 'jwt',
        client: MockClient((request) async {
          sent.add(request);
          return json({
            'user_id': 'u',
            'role': 'owner',
            'shop_id': 's',
            'shop_name': 'n',
          });
        }),
      );
      await HttpAccountApi(http).me();
      expect(
        sent.single.url.toString(),
        'https://ledger.example.run.app/api/me',
      );
    });
  });

  group('with the account controller', () {
    Future<AccountController> signedIn(
      Future<http.Response> Function(http.Request) handler,
    ) async {
      final auth = FakeAuthService.demo();
      await auth.signInWithEmail(
        DemoAccounts.ownerEmail,
        DemoAccounts.password,
      );
      final account = AccountController(
        auth: auth,
        api: HttpAccountApi(
          LedgerHttp(
            baseUrl: _base,
            idToken: auth.idToken,
            client: MockClient(handler),
          ),
        ),
      );
      await account.start();
      return account;
    }

    test('not_member sends a new account to the shop code', () async {
      final account = await signedIn(
        (_) async => json({'detail': 'not_member'}, 404),
      );
      expect(account.status, AccountStatus.needsShopCode);
    });

    test('the server refusing the token signs the account out', () async {
      final account = await signedIn((_) async => http.Response('', 401));
      expect(account.status, AccountStatus.signedOut);
      expect(account.notice, 'Please sign in again.');
    });

    test('a bad answer or no network shows the retry screen', () async {
      for (final handler in <Future<http.Response> Function(http.Request)>[
        (_) async => http.Response('<html>', 200),
        (_) async => throw http.ClientException('offline'),
      ]) {
        final account = await signedIn(handler);
        expect(account.status, AccountStatus.failed);
        expect(account.notice, AccountController.unreachableMessage);
      }
    });
  });

  group('PUT /me (your name)', () {
    test(
      'sends the name as JSON with the ID token and reads the answer',
      () async {
        final api = HttpAccountApi(
          client(
            (_) async => json({
              'user_id': 'u1',
              'name': 'Ramu',
              'role': 'helper',
              'shop_id': 'shop-demo',
              'shop_name': 'Sharma Kirana Store',
            }),
          ),
        );
        final me = await api.setName('Ramu');
        expect(me.name, 'Ramu');
        expect(me.role, ShopRole.helper);
        final request = sent.single;
        expect(request.method, 'PUT');
        expect(request.url, _base.resolve('me'));
        expect(request.headers['Authorization'], 'Bearer firebase-jwt');
        expect(request.headers['Content-Type'], startsWith('application/json'));
        expect(jsonDecode(request.body), {'name': 'Ramu'});
      },
    );

    test('GET /me with name null parses as no name yet', () async {
      final api = HttpAccountApi(
        client(
          (_) async => json({
            'user_id': 'u1',
            'name': null,
            'role': 'owner',
            'shop_id': 'shop-demo',
            'shop_name': 'Sharma Kirana Store',
            'shop_code': 'K7M2QX',
          }),
        ),
      );
      expect((await api.me()).name, isNull);
    });

    test("FastAPI's 422 (detail is a list) comes back as status 422", () async {
      final api = HttpAccountApi(
        client(
          (_) async => json({
            'detail': [
              {
                'type': 'string_too_long',
                'loc': ['body', 'name'],
                'msg': 'String should have at most 40 characters',
              },
            ],
          }, 422),
        ),
      );
      await expectLater(api.setName('x'), _apiError(422, 'http_422'));
    });

    test(
      'not_member (404) and unauthenticated (401) keep their codes',
      () async {
        var answer = json({'detail': 'not_member'}, 404);
        final api = HttpAccountApi(client((_) async => answer));
        await expectLater(api.setName('Ramu'), _apiError(404, 'not_member'));
        answer = json({'detail': 'unauthenticated'}, 401);
        await expectLater(
          api.setName('Ramu'),
          _apiError(401, 'unauthenticated'),
        );
      },
    );
  });
}
