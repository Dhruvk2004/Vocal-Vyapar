// The owner's approval (S20) on sample data and scripted answers: who is asking and why, the hold
// time counting up, the customer's limit and dues, the items; Approve and Reject and what each
// says after; an approval already answered or expired; a failed answer kept for another try; a
// failed load with Try again.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/ledger/approvals.dart';
import 'package:vocal_vyapar/screens/approval/approval_screen.dart';
import 'package:vocal_vyapar/screens/home/home_parts.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

final held = DateTime(2026, 12, 3, 15);

/// The sample's detail, answered the way the test says.
class ScriptedApprovals implements Approvals {
  ScriptedApprovals({this.status = ApprovalStatus.pending});

  ApprovalStatus status;
  Object? fetchError;
  final decisions = <Decision>[];
  final answers = <Completer<ApprovalStatus>>[];
  int fetches = 0;

  @override
  bool get isSample => false;

  @override
  Future<ApprovalDetail> fetch(String id) async {
    fetches++;
    if (fetchError != null) throw fetchError!;
    final d = await SampleApprovals(now: () => held).fetch(id);
    return ApprovalDetail(
      id: d.id,
      helper: d.helper,
      reason: d.reason,
      heldSince: d.heldSince,
      customer: d.customer,
      items: d.items,
      status: status,
      limit: d.limit,
      previousDue: d.previousDue,
      thisCredit: d.thisCredit,
      newDue: d.newDue,
      overBy: d.overBy,
    );
  }

  @override
  Future<ApprovalStatus> decide(String id, Decision decision) {
    decisions.add(decision);
    final c = Completer<ApprovalStatus>();
    answers.add(c);
    return c.future;
  }
}

void main() {
  late DateTime clock;

  setUp(() => clock = held);

  Future<void> pump(
    WidgetTester tester,
    Approvals approvals, {
    String id = SampleApprovals.khanBhai,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSaafTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ApprovalScreen(
                      id: id,
                      approvals: approvals,
                      now: () => clock,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('who, why, how long, the dues and the items', (tester) async {
    final sample = SampleApprovals(now: () => held);
    await pump(tester, sample);

    expect(find.text('Approval'), findsOneWidget);
    expect(find.text(SampleDataNote.text), findsOneWidget);
    expect(find.text('Ramu is asking'), findsOneWidget);
    expect(find.text('Over credit limit'), findsOneWidget);
    expect(find.text('On hold\nfor 38 s'), findsOneWidget);
    expect(find.text('Khan bhai'), findsOneWidget);
    expect(find.text('Limit ₹250'), findsOneWidget);
    expect(find.text('Previous due'), findsOneWidget);
    expect(find.text('₹210'), findsOneWidget);
    expect(find.text('+₹100'), findsOneWidget);
    expect(find.text('₹310'), findsOneWidget);
    expect(find.text('₹60 over'), findsOneWidget);
    expect(find.text('In this entry'), findsOneWidget);
    expect(find.textContaining('Sugar 1 kg'), findsOneWidget);
    expect(find.textContaining('× 2 @ ₹50'), findsOneWidget);
    expect(find.text('Approve'), findsOneWidget);
    expect(find.text('Reject'), findsOneWidget);

    clock = held.add(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('On hold\nfor 43 s'), findsOneWidget);
  });

  testWidgets('Approve: a spinner, then it says the sale is saved', (
    tester,
  ) async {
    final approvals = ScriptedApprovals();
    await pump(tester, approvals);

    await tester.tap(find.text('Approve'));
    await tester.pump();
    expect(approvals.decisions, [Decision.approve]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
      reason: 'one answer at a time',
    );

    approvals.answers.last.complete(ApprovalStatus.approved);
    await tester.pumpAndSettle();
    expect(find.text('Approved. Ramu’s sale is saved.'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
    expect(find.textContaining('On hold'), findsNothing);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(ApprovalScreen), findsNothing);
  });

  testWidgets('Reject: it says Ramu will hear it wasn’t saved', (tester) async {
    final sample = SampleApprovals(now: () => held);
    await pump(tester, sample);

    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();
    expect(
      find.text('Rejected. Ramu will hear it wasn’t saved.'),
      findsOneWidget,
    );
    expect(sample.statusOf(SampleApprovals.khanBhai), ApprovalStatus.rejected);
  });

  testWidgets('too late: the 2 minutes ran out first', (tester) async {
    final approvals = ScriptedApprovals();
    await pump(tester, approvals);

    await tester.tap(find.text('Approve'));
    await tester.pump();
    approvals.answers.last.complete(ApprovalStatus.expired);
    await tester.pumpAndSettle();
    expect(
      find.text('No answer in 2 minutes, so it wasn’t saved. Ramu was told.'),
      findsOneWidget,
    );
  });

  for (final (status, text) in [
    (ApprovalStatus.approved, 'Approved. Ramu’s sale is saved.'),
    (ApprovalStatus.rejected, 'Rejected. Ramu will hear it wasn’t saved.'),
    (
      ApprovalStatus.expired,
      'No answer in 2 minutes, so it wasn’t saved. Ramu was told.',
    ),
  ]) {
    testWidgets('already ${status.name}: no buttons, it says so', (
      tester,
    ) async {
      await pump(tester, ScriptedApprovals(status: status));
      expect(find.text(text), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(find.textContaining('On hold'), findsNothing);
    });
  }

  testWidgets('a failed answer says so and can be sent again', (tester) async {
    final approvals = ScriptedApprovals();
    await pump(tester, approvals);

    await tester.tap(find.text('Reject'));
    await tester.pump();
    approvals.answers.last.completeError(
      const ApprovalException('unreachable'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Can’t reach the server. Your answer wasn’t sent; try again.'),
      findsOneWidget,
    );
    expect(find.text('Approve'), findsOneWidget);

    await tester.tap(find.text('Approve'));
    await tester.pump();
    approvals.answers.last.completeError(Exception('500'));
    await tester.pumpAndSettle();
    expect(find.text('Your answer wasn’t sent. Try again.'), findsOneWidget);

    await tester.tap(find.text('Approve'));
    await tester.pump();
    expect(find.textContaining('wasn’t sent'), findsNothing);
    approvals.answers.last.complete(ApprovalStatus.approved);
    await tester.pumpAndSettle();
    expect(approvals.decisions, [
      Decision.reject,
      Decision.approve,
      Decision.approve,
    ]);
    expect(find.text('Approved. Ramu’s sale is saved.'), findsOneWidget);
  });

  for (final (error, text) in [
    (
      const ApprovalException('not_found') as Object,
      'This request isn’t there any more.',
    ),
    (
      const ApprovalException('unreachable'),
      'Can’t reach the server. Check the internet and try again.',
    ),
    (Exception('500'), 'Couldn’t load this request. Try again.'),
  ]) {
    testWidgets('a failed load: $text', (tester) async {
      final approvals = ScriptedApprovals()..fetchError = error;
      await pump(tester, approvals);
      expect(find.text(text), findsOneWidget);
      expect(find.text('Approve'), findsNothing);

      approvals.fetchError = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(approvals.fetches, 2);
      expect(find.text('Ramu is asking'), findsOneWidget);
    });
  }

  testWidgets('an unknown id in the sample is not found', (tester) async {
    await pump(tester, SampleApprovals(now: () => held), id: 'apr-x');
    expect(find.text('This request isn’t there any more.'), findsOneWidget);
  });

  testWidgets('fits a small phone', (tester) async {
    await pump(
      tester,
      SampleApprovals(now: () => held),
      size: const Size(320, 568),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Approve'), findsOneWidget);
  });

  test('hold time', () {
    expect(formatHeld(const Duration(seconds: 38)), '38 s');
    expect(formatHeld(const Duration(seconds: 60)), '1 min');
    expect(formatHeld(const Duration(seconds: 125)), '2 min 5 s');
    expect(formatHeld(const Duration(seconds: -3)), '0 s');
  });
}
