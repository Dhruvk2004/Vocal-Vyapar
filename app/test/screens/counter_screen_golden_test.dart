// Goldens of the counter screen with the real fonts, at three moments of the recordings:
// the bill filling while the agent works, a barge-in, and a new customer in Tamil.
// Made on macOS; on another OS run `flutter test --update-goldens` before comparing.
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/events/replay_event_source.dart';
import 'package:vocal_vyapar/screens/counter/counter_screen.dart';

import '../support/saaf_fonts.dart';
import 'counter_test_support.dart';

void main() {
  late List<AgentEvent> sample;
  late List<AgentEvent> newCustomer;

  setUpAll(() async {
    await loadSaafFonts();
    sample = await Replay.sampleSale.load();
    newCustomer = await Replay.newCustomer.load();
  });

  Future<void> golden(WidgetTester tester, String name) => expectLater(
    find.byType(CounterScreen),
    matchesGoldenFile('goldens/$name.png'),
  );

  testWidgets('filling: Parle-G qty missing, agent checking', (tester) async {
    await pumpCounter(tester, playedUpTo(sample, 10));
    await golden(tester, 'counter_filling');
  });

  testWidgets('barge-in: agent line cut off, log open', (tester) async {
    await pumpCounter(tester, playedUpTo(sample, 23));
    await tester.tap(find.text('What the agent did'));
    await tester.pump();
    await golden(tester, 'counter_barge_in');
  });

  testWidgets('new customer in Tamil', (tester) async {
    final seq = newCustomer
        .firstWhere((e) => e.type == AgentEventType.readback)
        .seq;
    await pumpCounter(tester, playedUpTo(newCustomer, seq + 3));
    await golden(tester, 'counter_new_customer_ta');
  });
}
