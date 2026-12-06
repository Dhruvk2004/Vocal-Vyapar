// The homes' reads on a mock Ledger API (contract 2, backend/app/schemas/reads.py): each route, the
// ID token, every field read as the server sends it (money as strings, whole-number counts,
// offset times shown in phone time), the entry kinds (sale, payment, restock) and statuses
// (expired included), which entries open a bill, error codes kept, a 401 sending the app to
// sign-in, unreadable answers as `bad_response`, and how the rows show a payment, a restock and
// an unanswered approval.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vocal_vyapar/api/ledger_http.dart';
import 'package:vocal_vyapar/ledger/http_ledger_reads.dart';
import 'package:vocal_vyapar/ledger/ledger_reads.dart';
import 'package:vocal_vyapar/screens/entries/today_entries_page.dart';
import 'package:vocal_vyapar/screens/home/home_parts.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

final _base = Uri.parse('https://ledger.example.run.app');

Map<String, Object?> sale({
  String id = 't-1',
  String status = 'saved',
  String? customer = 'Meena didi',
  String payment = 'credit',
  String? approvalId,
}) => {
  'id': id,
  'kind': 'sale',
  'time': '2026-12-04T15:05:00+05:30',
  'customer': customer,
  'items': [
    {'name': 'Parle-G', 'qty': 2},
    {'name': 'Maggi', 'qty': 1},
  ],
  'amount': '34.00',
  'payment': payment,
  'entered_by': 'Ramu',
  'status': status,
  'approval_id': approvalId,
};

final payment = {
  'id': 't-2',
  'kind': 'payment',
  'time': '2026-12-04T14:00:00+05:30',
  'customer': 'Meena didi',
  'items': <Object?>[],
  'amount': '200.00',
  'payment': 'cash',
  'entered_by': 'Owner',
  'status': 'saved',
  'approval_id': null,
};

final restock = {
  'id': 't-3',
  'kind': 'restock',
  'time': '2026-12-04T09:30:00+05:30',
  'customer': null,
  'items': [
    {'name': 'Parle-G', 'qty': 24},
  ],
  'amount': '0.00',
  'payment': null,
  'entered_by': 'Mohan Sharma',
  'status': 'saved',
  'approval_id': null,
};

Matcher _failsWith(String code) =>
    throwsA(isA<LedgerReadException>().having((e) => e.code, 'code', code));

void main() {
  late List<http.Request> sent;
  late Future<http.Response> Function(http.Request) server;
  var signedOut = 0;

  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
  );

  HttpLedgerReads reads() => HttpLedgerReads(
    LedgerHttp(
      baseUrl: _base,
      idToken: () async => 'firebase-jwt',
      client: MockClient((request) {
        sent.add(request);
        return server(request);
      }),
    )..onSignedOut = () => signedOut++,
  );

  setUp(() {
    sent = [];
    signedOut = 0;
  });

  group('GET /entries/today', () {
    test('every kind of entry, read as sent', () async {
      server = (_) async => json({
        'entries': [
          sale(),
          payment,
          restock,
          sale(id: 'apr-9', status: 'pending', approvalId: 'apr-9'),
          sale(id: 'apr-8', status: 'expired', customer: null, payment: 'cash'),
        ],
      });
      final entries = await reads().todayEntries();
      final request = sent.single;
      expect(request.method, 'GET');
      expect(request.url, _base.resolve('entries/today'));
      expect(request.headers['Authorization'], 'Bearer firebase-jwt');
      expect(reads().isSample, isFalse);

      final s = entries[0];
      expect(s.kind, EntryKind.sale);
      expect(s.customer, 'Meena didi');
      expect(s.items.map((i) => '${i.name} ${i.qty}'), [
        'Parle-G 2',
        'Maggi 1',
      ]);
      expect(s.amount, '34.00');
      expect(s.payment, PaymentKind.credit);
      expect(s.enteredBy, 'Ramu');
      expect(s.status, EntryStatus.saved);
      expect(s.approvalId, isNull);

      expect(entries[1].kind, EntryKind.payment);
      expect(entries[1].payment, PaymentKind.cash);
      expect(entries[1].items, isEmpty);

      expect(entries[2].kind, EntryKind.restock);
      expect(entries[2].payment, isNull);
      expect(entries[2].amount, '0.00');

      expect(entries[3].status, EntryStatus.pending);
      expect(entries[3].approvalId, 'apr-9');
      expect(entries[4].status, EntryStatus.expired);
      expect(entries[4].customer, isNull);
    });

    test('times keep their offset and show in phone time', () async {
      server = (_) async => json({
        'entries': [sale()],
      });
      final t = (await reads().todayEntries()).single.time;
      expect(t.toUtc(), DateTime.utc(2026, 12, 4, 9, 35));
      expect(t.isUtc, isFalse, reason: 'shown in the phone’s time zone');
    });

    test('only a saved sale opens a bill', () async {
      server = (_) async => json({
        'entries': [
          sale(),
          payment,
          restock,
          sale(status: 'pending', approvalId: 'apr-9'),
          sale(status: 'rejected'),
          sale(status: 'expired'),
          sale(status: 'undone'),
        ],
      });
      final entries = await reads().todayEntries();
      expect(entries.map((e) => e.hasBill), [
        true,
        false,
        false,
        false,
        false,
        false,
        false,
      ]);
    });

    for (final (what, entry) in [
      ('money without two places', {...sale(), 'amount': '34'}),
      (
        'a quantity of 0',
        {
          ...sale(),
          'items': [
            {'name': 'Parle-G', 'qty': 0},
          ],
        },
      ),
      (
        'a quantity as text',
        {
          ...sale(),
          'items': [
            {'name': 'Parle-G', 'qty': '2'},
          ],
        },
      ),
      ('an unknown kind', {...sale(), 'kind': 'gift'}),
      ('an unknown status', {...sale(), 'status': 'maybe'}),
      ('no time', {...sale(), 'time': null}),
      ('no one who entered it', {...sale(), 'entered_by': ''}),
    ]) {
      test('$what is bad_response, not a crash', () async {
        server = (_) async => json({
          'entries': [entry],
        });
        await expectLater(reads().todayEntries(), _failsWith('bad_response'));
      });
    }
  });

  test('GET /summary/today reads all six tiles', () async {
    server = (_) async => json({
      'sales_today': '1240.00',
      'total_due': '1250.00',
      'customers_with_dues': 4,
      'cash_in_drawer': '860.00',
      'credit_given': '380.00',
      'credit_repaid': '200.00',
    });
    final s = await reads().todaySummary();
    expect(sent.single.url, _base.resolve('summary/today'));
    expect(
      [s.salesToday, s.totalDue, s.cashInDrawer, s.creditGiven, s.creditRepaid],
      ['1240.00', '1250.00', '860.00', '380.00', '200.00'],
    );
    expect(s.customersWithDues, 4);
  });

  test('GET /credit reads the list and who is over', () async {
    server = (_) async => json({
      'total_due': '1250.00',
      'customers_with_dues': 2,
      'over_limit': 1,
      'customers': [
        {
          'id': 'c-meena',
          'name': 'Meena didi',
          'due': '640.00',
          'limit': '600.00',
          'over_by': '40.00',
          'received_today': null,
        },
        {
          'id': 'c-khan',
          'name': 'Khan bhai',
          'due': '210.00',
          'limit': '250.00',
          'over_by': null,
          'received_today': '50.00',
        },
      ],
    });
    final c = await reads().creditList();
    expect(sent.single.url, _base.resolve('credit'));
    expect(c.totalDue, '1250.00');
    expect(c.overLimit, 1);
    expect(c.customers.first.overBy, '40.00');
    expect(c.customers.first.receivedToday, isNull);
    expect(c.customers.last.overBy, isNull);
    expect(c.customers.last.receivedToday, '50.00');
  });

  test('GET /customers/{id}/ledger reads the statement as sent', () async {
    server = (_) async => json({
      'id': 'c-meena',
      'name': 'Meena didi',
      'due': '640.00',
      'limit': '600.00',
      'lines': [
        {
          'txn_id': 't-1',
          'time': '2026-12-01T09:00:00+05:30',
          'kind': 'opening',
          'amount': '550.00',
          'items': [],
          'entered_by': 'Pannalal',
          'approved_by': null,
          'running_due': '550.00',
        },
        {
          'txn_id': 't-2',
          'time': '2026-12-06T10:15:00+05:30',
          'kind': 'sale',
          'amount': '90.00',
          'items': [
            {'name': 'Parle-G', 'qty': 5},
          ],
          'entered_by': 'Ramu',
          'approved_by': 'Pannalal',
          'running_due': '640.00',
        },
      ],
    });
    final s = await reads().statement('c-meena');
    expect(sent.single.url, _base.resolve('customers/c-meena/ledger'));
    expect(s.name, 'Meena didi');
    expect(s.due, '640.00');
    expect(s.lines.map((l) => l.kind), ['opening', 'sale']);
    expect(s.lines.last.items.single.qty, '5');
    expect(s.lines.last.approvedBy, 'Pannalal');
    expect(s.lines.last.runningDue, '640.00');
  });

  test('GET /credit carries each customer id for the statement', () async {
    server = (_) async => json({
      'total_due': '210.00',
      'customers_with_dues': 1,
      'over_limit': 0,
      'customers': [
        {
          'id': 'c-khan',
          'name': 'Khan bhai',
          'due': '210.00',
          'limit': '250.00',
          'over_by': null,
          'received_today': null,
        },
      ],
    });
    expect((await reads().creditList()).customers.single.id, 'c-khan');
  });

  test('GET /stock reads counts, below zero included', () async {
    server = (_) async => json({
      'products': [
        {
          'id': 'p-parleg',
          'name': 'Parle-G',
          'left': 9,
          'reorder_level': 10,
          'status': 'low',
        },
        {
          'id': 'p-rice-1kg',
          'name': 'Rice 1 kg',
          'left': -1,
          'reorder_level': 5,
          'status': 'out',
        },
      ],
    });
    final stock = await reads().stockList();
    expect(sent.single.url, _base.resolve('stock'));
    expect(stock.first.left, '9');
    expect(stock.first.reorderLevel, '10');
    expect(stock.first.status, StockStatus.low);
    expect(stock.last.left, '-1');
    expect(stock.last.oversold, isTrue);
    expect(stock.last.status, StockStatus.out);
  });

  group('GET /entries/{id}/bill', () {
    Map<String, Object?> bill({String? customer = 'Meena didi'}) => {
      'entry_id': 't-1',
      'shop_name': 'Sharma Kirana Store',
      'customer': customer,
      'time': '2026-12-04T15:05:00+05:30',
      'entered_by': 'Ramu',
      'items': [
        {
          'name': 'Parle-G',
          'qty': 2,
          'unit_price': '10.00',
          'line_total': '20.00',
        },
      ],
      'total': '20.00',
      'payment': customer == null ? 'cash' : 'credit',
      'previous_due': customer == null ? null : '550.00',
      'this_credit': customer == null ? null : '20.00',
      'total_due': customer == null ? null : '570.00',
    };

    test('a credit sale with the dues after it', () async {
      server = (_) async => json(bill());
      final b = await reads().bill('t-1');
      expect(sent.single.url, _base.resolve('entries/t-1/bill'));
      expect(b.shopName, 'Sharma Kirana Store');
      expect(b.items.single.qty, '2');
      expect(b.items.single.unitPrice, '10.00');
      expect(b.payment, PaymentKind.credit);
      expect(
        [b.previousDue, b.thisCredit, b.totalDue],
        ['550.00', '20.00', '570.00'],
      );
      expect(b.time.toUtc(), DateTime.utc(2026, 12, 4, 9, 35));
    });

    test('a walk-in cash sale has no customer or dues', () async {
      server = (_) async => json(bill(customer: null));
      final b = await reads().bill('t-1');
      expect(b.customer, isNull);
      expect(b.totalDue, isNull);
    });

    test('the id is one path segment', () async {
      server = (_) async => json(bill());
      await reads().bill('t/1 x');
      expect(sent.single.url.path, '/entries/t%2F1%20x/bill');
    });

    test('a bill must say cash or credit', () async {
      server = (_) async => json({...bill(), 'payment': null});
      await expectLater(reads().bill('t-1'), _failsWith('bad_response'));
    });

    test('no bill for that entry: not_found', () async {
      server = (_) async => json({'detail': 'not_found'}, 404);
      await expectLater(reads().bill('t-1'), _failsWith('not_found'));
    });
  });

  group('errors', () {
    for (final (status, code) in [
      (403, 'owner_only'),
      (403, 'not_member'),
      (501, 'not_built'),
    ]) {
      test('$status $code keeps its code', () async {
        server = (_) async => json({'detail': code}, status);
        await expectLater(reads().creditList(), _failsWith(code));
      });
    }

    test('no answer is unreachable', () async {
      server = (_) async => throw http.ClientException('offline');
      await expectLater(reads().stockList(), _failsWith('unreachable'));
    });

    test('401 sends the app back to sign-in', () async {
      server = (_) async => json({'detail': 'unauthenticated'}, 401);
      await expectLater(reads().todayEntries(), _failsWith('unauthenticated'));
      expect(signedOut, 1);
    });

    test('a list that isn’t one is bad_response', () async {
      server = (_) async => json({'entries': 'none'});
      await expectLater(reads().todayEntries(), _failsWith('bad_response'));
      server = (_) async => json({'products': null});
      await expectLater(reads().stockList(), _failsWith('bad_response'));
    });
  });

  group('the rows', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSaafTheme(),
          home: Scaffold(body: ListView(children: [child])),
        ),
      );
    }

    LedgerEntry entry(Map<String, Object?> json) => LedgerEntry.fromJson(json);

    testWidgets('home: a payment, a restock and an unanswered sale', (
      tester,
    ) async {
      await pump(
        tester,
        Column(
          children: [
            EntryRow(entry: entry(payment), first: true),
            EntryRow(entry: entry(restock)),
            EntryRow(
              entry: entry(
                sale(status: 'expired', customer: null, payment: 'cash'),
              ),
            ),
          ],
        ),
      );
      expect(find.text('Meena didi · ₹200 paid'), findsOneWidget);
      expect(find.text('Stock in · Parle-G × 24'), findsOneWidget);
      expect(find.text('Cash sale · ₹34 cash'), findsOneWidget);
      expect(find.text('No answer'), findsOneWidget);
      expect(
        find.textContaining('₹0'),
        findsNothing,
        reason: 'no money on a restock',
      );
    });

    testWidgets('See all: the same three, and the counts', (tester) async {
      final entries = [
        entry(payment),
        entry(restock),
        entry(sale(status: 'expired')),
      ];
      await pump(
        tester,
        Column(children: [for (final e in entries) FullEntryRow(entry: e)]),
      );
      expect(find.text('Meena didi'), findsNWidgets(2));
      expect(find.text('₹200 paid'), findsOneWidget);
      expect(find.text('Stock in'), findsOneWidget);
      expect(find.text('Parle-G × 24'), findsOneWidget);
      expect(find.textContaining('₹0'), findsNothing);
      expect(find.text('No answer'), findsOneWidget);
      expect(entryCounts(entries), '2 saved · 1 no answer');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the owner’s banner for a held sale', (tester) async {
      await pump(
        tester,
        ApprovalBanner(
          entry: entry(sale(status: 'pending', approvalId: 'apr-9')),
          onView: () {},
        ),
      );
      expect(find.text('Meena didi · ₹34 credit'), findsOneWidget);
      expect(find.text('Ramu is asking'), findsOneWidget);
    });
  });
}
