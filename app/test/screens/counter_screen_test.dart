// The counter screen, driven by the bundled recordings at chosen points: bill card, conversation,
// action log, reply time, barge-in and the local mute. Every event of every recording is also
// drawn on a small phone to catch overflow.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/events/replay_event_source.dart';
import 'package:vocal_vyapar/state/call_controller.dart';

import 'counter_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<Replay, List<AgentEvent>> rec;
  setUpAll(() async {
    rec = {for (final r in Replay.values) r: await r.load()};
  });

  List<AgentEvent> sample() => rec[Replay.sampleSale]!;

  group('before the agent joins', () {
    testWidgets('empty bill card and a disabled mic', (tester) async {
      final muted = await pumpCounter(tester, CallController());

      expect(find.text('Getting the agent ready…'), findsOneWidget);
      // A small card until there is something to show (phone test, 6 Dec).
      expect(find.text('Current bill'), findsOneWidget);
      expect(
        find.text('Say the items, the customer, and cash or credit.'),
        findsOneWidget,
      );
      expect(find.text('Customer: ?'), findsNothing);
      expect(find.text('Connecting…'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.mic_none));
      await tester.pump();
      expect(muted.value, isFalse, reason: 'mic cannot be muted before ready');
    });
  });

  group('bill card', () {
    testWidgets('a filling draft: due, limit, a missing qty and no total', (
      tester,
    ) async {
      await pumpCounter(tester, playedUpTo(sample(), 10));

      expect(find.text('Meena didi'), findsOneWidget);
      expect(find.text('MD'), findsOneWidget);
      expect(find.text('₹550 due'), findsOneWidget);
      expect(find.text('Limit ₹600'), findsOneWidget);
      expect(find.text('₹40'), findsOneWidget);
      expect(find.text('Credit'), findsOneWidget);
      expect(
        find.text('—'),
        findsNWidgets(2),
        reason: 'Parle-G line and total',
      );
      expect(find.text('?'), findsOneWidget, reason: 'Parle-G qty');
    });

    testWidgets('the total appears only when the worker sends it', (
      tester,
    ) async {
      await pumpCounter(tester, playedUpTo(sample(), 19));
      expect(find.text('₹50'), findsOneWidget);
      expect(find.text('₹90'), findsOneWidget);
      expect(find.text('?'), findsNothing);
    });

    testWidgets('a new customer is tagged', (tester) async {
      final events = rec[Replay.newCustomer]!;
      final seq = events
          .firstWhere(
            (e) =>
                e.type == AgentEventType.draft &&
                (e.data?['customer']?['is_new'] ?? false) == true,
          )
          .seq;
      await pumpCounter(tester, playedUpTo(events, seq));
      expect(find.text('Ravi anna'), findsOneWidget);
      expect(find.text('New customer'), findsOneWidget);
      expect(find.text('₹0 due'), findsOneWidget);
    });

    testWidgets('a payment shows the amount and no item rows', (tester) async {
      final events = rec[Replay.payment]!;
      final seq = events.firstWhere((e) => e.type == AgentEventType.draft).seq;
      await pumpCounter(tester, playedUpTo(events, seq));
      expect(find.text('Payment'), findsOneWidget);
      expect(find.text('Amount'), findsOneWidget);
      expect(find.text('₹200'), findsOneWidget);
      expect(find.text('Items: ?'), findsNothing);
      expect(find.text('Cash'), findsOneWidget);
    });

    testWidgets('a restock has no customer row', (tester) async {
      final events = rec[Replay.restock]!;
      final seq = events.firstWhere((e) => e.type == AgentEventType.draft).seq;
      await pumpCounter(tester, playedUpTo(events, seq));
      expect(find.text('Restock'), findsOneWidget);
      expect(find.text('Customer: ?'), findsNothing);
      expect(find.text('₹336'), findsOneWidget);
    });
  });

  group('activity and reply time', () {
    testWidgets('a running tool names what the agent is doing', (tester) async {
      await pumpCounter(tester, playedUpTo(sample(), 8));
      expect(find.text('Checking items…'), findsWidgets);
    });

    testWidgets('the reply time comes from turn.latency_ms', (tester) async {
      await pumpCounter(tester, playedUpTo(sample(), 11));
      expect(find.text('Reply 1.2 s'), findsOneWidget);
      expect(find.text('Speaking…'), findsWidgets);
      expect(find.bySemanticsLabel('Reply time 1.2 s'), findsOneWidget);
    });
  });

  group('conversation', () {
    testWidgets('barge-in marks the agent line cut off', (tester) async {
      await pumpCounter(tester, playedUpTo(sample(), 23));
      expect(find.text('Meena didi, ₹90 udhaar, theek—'), findsOneWidget);
      expect(find.text('Cut off'), findsOneWidget);
      expect(find.text('Listening…'), findsWidgets);
    });

    testWidgets('a line still being heard is replaced by the final one', (
      tester,
    ) async {
      await pumpCounter(tester, playedUpTo(sample(), 3));
      expect(find.text('Meena didi, 2 water bottle aur'), findsOneWidget);
      await pumpCounter(tester, playedUpTo(sample(), 4));
      expect(find.text('Meena didi, 2 water bottle aur'), findsNothing);
      expect(
        find.text('Meena didi, 2 water bottle aur Parle-G, udhaar mein'),
        findsOneWidget,
      );
    });
  });

  group('action log', () {
    testWidgets('collapsed shows the latest step; tap shows every step', (
      tester,
    ) async {
      await pumpCounter(tester, playedUpTo(sample(), 9));
      expect(find.text('2 steps'), findsOneWidget);
      expect(find.text('2 products found'), findsOneWidget);
      expect(find.text('1 match: Meena didi'), findsNothing);

      await tester.tap(find.text('What the agent did'));
      await tester.pump();
      expect(find.text('1 match: Meena didi'), findsOneWidget);
      expect(find.text('0.2 s'), findsNWidgets(2));
    });

    testWidgets('failed and cancelled steps say so', (tester) async {
      // Just before the error that ends the call (seq 21) hides the log.
      await pumpCounter(tester, playedUpTo(rec[Replay.errors]!, 20));
      await tester.tap(find.text('What the agent did'));
      await tester.pump();
      expect(
        find.text('Checking items failed: Ledger API timed out'),
        findsOneWidget,
      );
      expect(find.text('Adding up the bill stopped'), findsOneWidget);
    });
  });

  group('local mute (R7)', () {
    testWidgets('tapping the orb mutes and unmutes the mic', (tester) async {
      final muted = await pumpCounter(tester, playedUpTo(sample(), 1));
      expect(find.text('Mic on · tap to mute'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Mic on'));
      await tester.pump();
      expect(muted.value, isTrue);
      expect(find.text('Mic off · tap to turn on'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Mic off'));
      await tester.pump();
      expect(muted.value, isFalse);
    });

    testWidgets('there is no Stop or Discard button', (tester) async {
      await pumpCounter(tester, playedUpTo(sample(), 19));
      expect(find.text('Stop'), findsNothing);
      expect(find.text('Discard'), findsNothing);
    });
  });

  testWidgets('every event of every recording fits a small phone', (
    tester,
  ) async {
    for (final r in Replay.values) {
      final controller = CallController();
      await pumpCounter(tester, controller, size: const Size(360, 640));
      for (final e in rec[r]!) {
        controller.apply(e);
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '${r.name} seq ${e.seq}',
        );
      }
    }
  });
}
