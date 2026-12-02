// Goldens of the counter screen as a sale turns, with the real fonts: the spoken yes/no,
// waiting for the owner, saved with the new balance, the owner saying no, reconnecting and the
// error screen. Made on macOS; on another OS run `flutter test --update-goldens` before comparing.
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/events/replay_event_source.dart';
import 'package:vocal_vyapar/screens/counter/counter_screen.dart';

import '../support/saaf_fonts.dart';
import 'counter_test_support.dart';

void main() {
  late Map<Replay, List<AgentEvent>> rec;

  setUpAll(() async {
    await loadSaafFonts();
    rec = {for (final r in Replay.values) r: await r.load()};
  });

  Future<void> golden(
    WidgetTester tester,
    Replay r,
    int seq,
    String name,
  ) async {
    await pumpCounter(tester, playedUpTo(rec[r]!, seq), onRetry: () {});
    await expectLater(
      find.byType(CounterScreen),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets('readback: say haan or nahi', (tester) async {
    await golden(tester, Replay.sampleSale, 20, 'outcome_readback');
  });

  testWidgets('waiting for the owner', (tester) async {
    await golden(tester, Replay.sampleSale, 30, 'outcome_waiting');
  });

  testWidgets('owner approved and saved', (tester) async {
    await golden(tester, Replay.sampleSale, 38, 'outcome_saved');
  });

  testWidgets('owner said no', (tester) async {
    await golden(tester, Replay.approvalRejected, 27, 'outcome_rejected');
  });

  testWidgets('reconnecting while on hold', (tester) async {
    await golden(tester, Replay.reconnecting, 26, 'outcome_reconnecting');
  });

  testWidgets('error screen with Retry', (tester) async {
    await golden(tester, Replay.errors, 22, 'outcome_error');
  });
}
