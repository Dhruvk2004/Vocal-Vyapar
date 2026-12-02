// After a reconnect: the strip while the phone's link is down, the worker's resend (session,
// draft, approval; contract 1, section 4) replacing what is shown, and a restarted worker's new
// session_id retiring the old one so its late events can't change the screen.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/screens/counter/call_notices.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/state/call_state.dart';

import '../screens/counter_test_support.dart';

List<AgentEvent> recording(String name) => File('assets/replays/$name.jsonl')
    .readAsLinesSync()
    .where((l) => l.trim().isNotEmpty)
    .map((l) => AgentEvent.fromJson(jsonDecode(l) as Map<String, dynamic>))
    .toList();

AgentEvent again(
  AgentEvent e, {
  required int seq,
  String? sessionId,
  Map<String, dynamic>? data,
  bool noData = false,
}) => AgentEvent(
  v: 1,
  type: e.type,
  seq: seq,
  ts: e.ts.add(const Duration(seconds: 30)),
  sessionId: sessionId ?? e.sessionId,
  turnId: e.turnId,
  data: noData ? null : data ?? e.data,
);

void main() {
  late List<AgentEvent> sale;

  setUpAll(() => sale = recording('sample_sale'));

  AgentEvent last(AgentEventType type, int upTo) =>
      sale.lastWhere((e) => e.type == type && e.seq <= upTo);

  group('link down', () {
    test(
      'shows Reconnecting and turns the mic off, only during a ready session',
      () {
        final c = playedUpTo(sale, 20);
        expect(c.state.liveStatus, SessionStatus.ready);
        var notified = 0;
        c.addListener(() => notified++);

        c.setLinkDown(true);
        c.setLinkDown(true);
        expect(notified, 1);
        expect(c.state.liveStatus, SessionStatus.reconnecting);
        expect(c.state.status, SessionStatus.ready);
        expect(c.state.micEnabled, isFalse);

        c.setLinkDown(false);
        expect(c.state.liveStatus, SessionStatus.ready);
        expect(c.state.micEnabled, isTrue);
      },
    );

    test(
      'before the worker has said anything, the screen stays at not joined',
      () {
        final c = CallController()..setLinkDown(true);
        expect(c.state.liveStatus, SessionStatus.notJoined);
      },
    );

    test('leaving clears it', () {
      final c = playedUpTo(sale, 20)..setLinkDown(true);
      c.left();
      expect(c.state.linkDown, isFalse);
    });

    testWidgets('the strip shows on the counter screen and goes when back', (
      tester,
    ) async {
      final c = playedUpTo(sale, 20);
      await pumpCounter(tester, c);
      expect(find.byType(ReconnectingStrip), findsNothing);

      c.setLinkDown(true);
      await tester.pump();
      expect(find.byType(ReconnectingStrip), findsOneWidget);
      expect(find.text('Reconnecting…'), findsWidgets);

      c.setLinkDown(false);
      await tester.pump();
      expect(find.byType(ReconnectingStrip), findsNothing);
    });
  });

  group('resync', () {
    test('the resent session, draft and approval replace what was shown', () {
      final c = playedUpTo(sale, 20);
      final drafted = sale.lastWhere(
        (e) => e.type == AgentEventType.draft && e.data != null,
      );
      final approval = sale.firstWhere(
        (e) => e.type == AgentEventType.approval,
      );
      c.setLinkDown(true);
      c.setLinkDown(false);

      final session = last(AgentEventType.session, 20);
      expect(c.apply(again(session, seq: 100)), isTrue);
      expect(c.apply(again(drafted, seq: 101)), isTrue);
      expect(c.apply(again(approval, seq: 102)), isTrue);

      expect(c.state.liveStatus, SessionStatus.ready);
      expect(
        c.state.draft?.status,
        DraftSnapshot.fromJson(drafted.data!).status,
      );
      expect(c.state.approvalPending, isTrue);
    });

    test(
      'events older than what was applied are ignored after a reconnect',
      () {
        final c = playedUpTo(sale, 30);
        final before = c.state;
        for (final e in sale.where((e) => e.seq <= 30)) {
          expect(c.apply(e), isFalse);
        }
        expect(c.state.draft?.total, before.draft?.total);
      },
    );

    test('a restarted worker (new session_id) retires the old session', () {
      final c = playedUpTo(sale, 30);
      final session = last(AgentEventType.session, 30);
      final drafted = last(AgentEventType.draft, 30);

      expect(c.apply(again(session, seq: 1, sessionId: 's-new')), isTrue);
      expect(
        c.apply(again(drafted, seq: 2, sessionId: 's-new', noData: true)),
        isTrue,
      );
      expect(c.state.draft, isNull);

      // A late event from the old session, with a higher seq than it ever had.
      expect(c.apply(again(drafted, seq: 999)), isFalse);
      expect(c.state.draft, isNull);
    });
  });

  test('the sequencer still applies one session straight through', () {
    final seq = EventSequencer();
    expect(sale.every(seq.accept), isTrue);
    expect(seq.accept(sale.last), isFalse);
  });
}
