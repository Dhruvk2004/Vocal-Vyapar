// Approval pushes (contract 4) with FCM's parts faked: the tap that opened a closed app, a tap from
// the background, a push while the app is open, other pushes ignored, the phone registered (and
// again on a new token), failures that don't stop it, and `POST /devices` on the Ledger API.
import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/api/ledger_http.dart';
import 'package:vocal_vyapar/notify/approval_pushes.dart';

RemoteMessage approval(String id, {String? title, String? body}) =>
    RemoteMessage(
      data: {'type': 'approval', 'approval_id': id},
      notification: title == null && body == null
          ? null
          : RemoteNotification(title: title, body: body),
    );

class FakeFcm {
  final registered = <String>[];
  Object? registerError;
  Object? permissionError;
  int permissionAsks = 0;
  String? currentToken = 'tok-1';
  RemoteMessage? initial;
  final refresh = StreamController<String>.broadcast();
  final openedApp = StreamController<RemoteMessage>.broadcast();
  final foreground = StreamController<RemoteMessage>.broadcast();

  FcmApprovalPushes pushes() => FcmApprovalPushes(
    register: (t) async {
      if (registerError != null) throw registerError!;
      registered.add(t);
    },
    askPermission: () async {
      permissionAsks++;
      if (permissionError != null) throw permissionError!;
    },
    token: () async => currentToken,
    tokenRefresh: refresh.stream,
    initialMessage: () async => initial,
    openedApp: openedApp.stream,
    foreground: foreground.stream,
  );
}

void main() {
  late FakeFcm fcm;

  setUp(() => fcm = FakeFcm());

  test('only approval pushes with an id count', () {
    expect(approvalIdOf(approval('apr-1')), 'apr-1');
    expect(
      approvalIdOf(const RemoteMessage(data: {'approval_id': 'apr-1'})),
      isNull,
    );
    expect(
      approvalIdOf(
        const RemoteMessage(data: {'type': 'approval', 'approval_id': ''}),
      ),
      isNull,
    );
    expect(approvalIdOf(const RemoteMessage(data: {'type': 'promo'})), isNull);
  });

  test('start: asks permission and registers this phone', () async {
    await fcm.pushes().start();
    expect(fcm.permissionAsks, 1);
    expect(fcm.registered, ['tok-1']);
  });

  test('no token yet: nothing to register', () async {
    fcm.currentToken = null;
    await fcm.pushes().start();
    expect(fcm.registered, isEmpty);
  });

  test('the tap that opened a closed app opens its approval', () async {
    fcm.initial = approval('apr-cold');
    final pushes = fcm.pushes();
    final opened = <String>[];
    pushes.opened.listen(opened.add);
    await pushes.start();
    await pumpEventQueue();
    expect(opened, ['apr-cold']);
  });

  test('taps from the background open theirs; others are ignored', () async {
    final pushes = fcm.pushes();
    final opened = <String>[];
    pushes.opened.listen(opened.add);
    await pushes.start();

    fcm.openedApp
      ..add(approval('apr-1'))
      ..add(const RemoteMessage(data: {'type': 'promo'}))
      ..add(approval('apr-2'));
    await pumpEventQueue();
    expect(opened, ['apr-1', 'apr-2']);
  });

  test('a push while the app is open arrives with its text', () async {
    final pushes = fcm.pushes();
    final arrived = <ApprovalPush>[];
    pushes.arrived.listen(arrived.add);
    await pushes.start();

    fcm.foreground
      ..add(approval('apr-1', title: 'Approval needed', body: 'Ramu: ₹100'))
      ..add(const RemoteMessage(data: {'type': 'promo'}))
      ..add(approval('apr-2'));
    await pumpEventQueue();
    expect(arrived.map((p) => p.id), ['apr-1', 'apr-2']);
    expect(arrived.first.title, 'Approval needed');
    expect(arrived.first.body, 'Ramu: ₹100');
    expect(arrived.last.body, isNull);
  });

  test('a new token is registered too', () async {
    await fcm.pushes().start();
    fcm.refresh.add('tok-2');
    await pumpEventQueue();
    expect(fcm.registered, ['tok-1', 'tok-2']);
  });

  test('every sign-in registers again but listens once', () async {
    fcm.initial = approval('apr-cold');
    final pushes = fcm.pushes();
    final opened = <String>[];
    pushes.opened.listen(opened.add);
    await pushes.start();
    await pushes.start();

    fcm.openedApp.add(approval('apr-1'));
    await pumpEventQueue();
    expect(opened, ['apr-cold', 'apr-1']);
    expect(fcm.registered, ['tok-1', 'tok-1']);
  });

  test('a refused permission or failed register doesn’t throw', () async {
    fcm
      ..permissionError = Exception('denied')
      ..registerError = Exception('offline');
    await expectLater(fcm.pushes().start(), completes);
    expect(fcm.registered, isEmpty);

    fcm.permissionError = null;
    fcm.registerError = null;
    await fcm.pushes().start();
    expect(fcm.registered, ['tok-1'], reason: 'tries again next time');
  });

  group('POST /devices', () {
    LedgerHttp ledger(List<http.Request> sent, http.Response reply) =>
        LedgerHttp(
          baseUrl: Uri.parse('https://ledger.example.run.app/'),
          idToken: () async => 'jwt',
          client: MockClient((r) async {
            sent.add(r);
            return reply;
          }),
        );

    test('sends the token', () async {
      final sent = <http.Request>[];
      await registerDevice(ledger(sent, http.Response('{}', 200)))('tok-1');
      expect(sent.single.method, 'POST');
      expect(sent.single.url.path, '/devices');
      expect(jsonDecode(sent.single.body), {'fcm_token': 'tok-1'});
    });

    test('an empty 2xx reply counts as registered', () async {
      await expectLater(
        registerDevice(ledger([], http.Response('', 204)))('tok-1'),
        completes,
      );
    });

    test('an error reply is an error', () async {
      await expectLater(
        registerDevice(ledger([], http.Response('', 500)))('tok-1'),
        throwsA(
          isA<AccountApiException>().having(
            (e) => e.code,
            'code',
            'server_error',
          ),
        ),
      );
    });
  });
}
