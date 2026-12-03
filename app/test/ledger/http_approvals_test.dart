// The owner's approvals on a mock Ledger API (contract 4, contract 2's ApprovalDetail): the routes,
// method, body and ID token; the detail's JSON read field by field, a walk-in sale with no
// customer, whole-number quantities; every answer to a decision; the other owner phone answering
// first (409); error codes kept; a 401 sending the app to sign-in; and the real screen on top.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vocal_vyapar/api/ledger_http.dart';
import 'package:vocal_vyapar/ledger/approvals.dart';
import 'package:vocal_vyapar/ledger/http_approvals.dart';
import 'package:vocal_vyapar/screens/approval/approval_screen.dart';
import 'package:vocal_vyapar/screens/home/home_parts.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

final _base = Uri.parse('https://ledger.example.run.app');

/// Contract 2's ApprovalDetail as the server sends it (backend/app/schemas/reads.py).
Map<String, Object?> detailJson({
  String status = 'pending',
  String? customer = 'Khan bhai',
  String reason = 'credit_over_limit',
}) => {
  'id': 'apr-7',
  'draft_id': 'd-42',
  'helper': 'Ramu',
  'reason': reason,
  'reasons': [reason],
  'held_since': '2026-12-04T15:00:00+05:30',
  'expires_at': '2026-12-04T15:02:00+05:30',
  'customer': customer,
  'items': [
    {
      'name': 'Sugar 1 kg',
      'qty': 2,
      'unit_price': '50.00',
      'line_total': '100.00',
    },
  ],
  'total': '100.00',
  'payment': 'credit',
  'status': status,
  'limit': customer == null ? null : '250.00',
  'previous_due': customer == null ? null : '210.00',
  'this_credit': customer == null ? null : '100.00',
  'new_due': customer == null ? null : '310.00',
  'over_by': customer == null ? null : '60.00',
  'saved': null,
};

Matcher _failsWith(String code) =>
    throwsA(isA<ApprovalException>().having((e) => e.code, 'code', code));

void main() {
  late List<http.Request> sent;
  late Future<http.Response> Function(http.Request) server;
  var signedOut = 0;

  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  HttpApprovals approvals() {
    final ledger = LedgerHttp(
      baseUrl: _base,
      idToken: () async => 'firebase-jwt',
      client: MockClient((request) {
        sent.add(request);
        return server(request);
      }),
    )..onSignedOut = () => signedOut++;
    return HttpApprovals(ledger);
  }

  setUp(() {
    sent = [];
    signedOut = 0;
    server = (_) async => json(detailJson());
  });

  group('GET /approvals/{id}', () {
    test('sends the ID token and reads every field the screen shows', () async {
      final d = await approvals().fetch('apr-7');
      final request = sent.single;
      expect(request.method, 'GET');
      expect(request.url, _base.resolve('approvals/apr-7'));
      expect(request.headers['Authorization'], 'Bearer firebase-jwt');

      expect(d.id, 'apr-7');
      expect(d.helper, 'Ramu');
      expect(d.reason, HoldReason.creditOverLimit);
      expect(d.heldSince, DateTime.utc(2026, 12, 4, 9, 30));
      expect(d.customer, 'Khan bhai');
      expect(d.status, ApprovalStatus.pending);
      expect(d.items.single.name, 'Sugar 1 kg');
      expect(d.items.single.qty, '2', reason: 'a whole number in the JSON');
      expect(d.items.single.unitPrice, '50.00');
      expect(d.items.single.lineTotal, '100.00');
      expect(
        [d.limit, d.previousDue, d.thisCredit, d.newDue, d.overBy],
        ['250.00', '210.00', '100.00', '310.00', '60.00'],
        reason: 'money stays the strings the server sent (rule 3)',
      );
      expect(approvals().isSample, isFalse);
    });

    test('a walk-in sale held for an unusual rate has no customer', () async {
      server = (_) async =>
          json(detailJson(customer: null, reason: 'unusual_rate'));
      final d = await approvals().fetch('apr-7');
      expect(d.customer, isNull);
      expect(d.reason, HoldReason.unusualRate);
      expect(d.limit, isNull);
    });

    test('every status and reason the contract names reads', () async {
      for (final (s, want) in [
        ('pending', ApprovalStatus.pending),
        ('approved', ApprovalStatus.approved),
        ('rejected', ApprovalStatus.rejected),
        ('expired', ApprovalStatus.expired),
      ]) {
        server = (_) async => json(detailJson(status: s));
        expect((await approvals().fetch('apr-7')).status, want);
      }
      for (final (r, want) in [
        ('credit_over_limit', HoldReason.creditOverLimit),
        ('unusual_rate', HoldReason.unusualRate),
        ('unknown_customer', HoldReason.unknownCustomer),
      ]) {
        server = (_) async => json(detailJson(reason: r));
        expect((await approvals().fetch('apr-7')).reason, want);
      }
    });

    test('the id is sent as one path segment', () async {
      await approvals().fetch('apr/7 x');
      expect(sent.single.url.path, '/approvals/apr%2F7%20x');
    });

    test('an answer the app can’t read is bad_response, not a crash', () async {
      server = (_) async => json(detailJson(reason: 'moon_phase'));
      await expectLater(approvals().fetch('apr-7'), _failsWith('bad_response'));
      server = (_) async => json({...detailJson(), 'held_since': null});
      await expectLater(approvals().fetch('apr-7'), _failsWith('bad_response'));
      server = (_) async => json({
        ...detailJson(),
        'items': [
          {'name': 'Sugar', 'qty': '2'},
        ],
      });
      await expectLater(approvals().fetch('apr-7'), _failsWith('bad_response'));
    });

    for (final (status, code) in [
      (404, 'not_found'),
      (403, 'owner_only'),
      (403, 'not_member'),
      (501, 'not_built'),
    ]) {
      test('$status $code keeps its code', () async {
        server = (_) async => json({'detail': code}, status);
        await expectLater(approvals().fetch('apr-7'), _failsWith(code));
      });
    }

    test('no answer at all is unreachable', () async {
      server = (_) async => throw http.ClientException('offline');
      await expectLater(approvals().fetch('apr-7'), _failsWith('unreachable'));
    });

    test('401 sends the app back to sign-in', () async {
      server = (_) async => json({'detail': 'unauthenticated'}, 401);
      await expectLater(
        approvals().fetch('apr-7'),
        _failsWith('unauthenticated'),
      );
      expect(signedOut, 1);
    });
  });

  group('POST /approvals/{id}/decision', () {
    for (final (decision, answer, want) in [
      (Decision.approve, 'approved', ApprovalStatus.approved),
      (Decision.reject, 'rejected', ApprovalStatus.rejected),
      (Decision.approve, 'expired', ApprovalStatus.expired),
    ]) {
      test('${decision.name} → $answer', () async {
        server = (_) async => json({'status': answer});
        expect(await approvals().decide('apr-7', decision), want);
        final request = sent.single;
        expect(request.method, 'POST');
        expect(request.url, _base.resolve('approvals/apr-7/decision'));
        expect(request.headers['Authorization'], 'Bearer firebase-jwt');
        expect(jsonDecode(request.body), {'decision': decision.name});
      });
    }

    test('the other owner phone answered first: shows that answer', () async {
      server = (request) async => request.method == 'POST'
          ? json({'detail': 'already_decided'}, 409)
          : json(detailJson(status: 'rejected'));
      expect(
        await approvals().decide('apr-7', Decision.approve),
        ApprovalStatus.rejected,
      );
      expect(sent.map((r) => r.method), ['POST', 'GET']);
    });

    test('409 but still pending on a second look: the 409 stands', () async {
      server = (request) async => request.method == 'POST'
          ? json({'detail': 'already_decided'}, 409)
          : json(detailJson());
      await expectLater(
        approvals().decide('apr-7', Decision.approve),
        _failsWith('already_decided'),
      );
    });

    test('no answer keeps the decision unsent: unreachable', () async {
      server = (_) async => throw http.ClientException('offline');
      await expectLater(
        approvals().decide('apr-7', Decision.approve),
        _failsWith('unreachable'),
      );
    });

    test('a status the app can’t read is bad_response', () async {
      server = (_) async => json({'status': 'maybe'});
      await expectLater(
        approvals().decide('apr-7', Decision.approve),
        _failsWith('bad_response'),
      );
    });
  });

  group('the approval screen on the Ledger API', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSaafTheme(),
          home: ApprovalScreen(
            id: 'apr-7',
            approvals: approvals(),
            now: () => DateTime.utc(2026, 12, 4, 9, 30, 38),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a held sale: no sample note, Approve saves it', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byType(SampleDataNote), findsNothing);
      expect(find.text('Khan bhai'), findsOneWidget);
      expect(find.textContaining('Ramu'), findsWidgets);

      server = (_) async => json({'status': 'approved'});
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(find.text('Approved. Ramu’s sale is saved.'), findsOneWidget);
    });

    testWidgets('a walk-in sale reads as a cash sale', (tester) async {
      server = (_) async =>
          json(detailJson(customer: null, reason: 'unusual_rate'));
      await pump(tester);
      expect(find.text('Cash sale'), findsOneWidget);
      expect(find.text(HoldReason.unusualRate.label), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the other phone rejected it first: says so, no retry', (
      tester,
    ) async {
      await pump(tester);
      server = (request) async => request.method == 'POST'
          ? json({'detail': 'already_decided'}, 409)
          : json(detailJson(status: 'rejected'));
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(
        find.text('Rejected. Ramu will hear it wasn’t saved.'),
        findsOneWidget,
      );
      expect(find.text('Approve'), findsNothing);
    });

    testWidgets('the route not built yet: a load problem, not a crash', (
      tester,
    ) async {
      server = (_) async => json({'detail': 'not_built'}, 501);
      await pump(tester);
      expect(
        find.text('Couldn’t load this request. Try again.'),
        findsOneWidget,
      );
    });
  });
}
