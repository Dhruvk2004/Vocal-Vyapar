// Shared by the counter screen tests: load recordings and play them into a controller.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/screens/counter/bill_card.dart';
import 'package:vocal_vyapar/screens/counter/counter_screen.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

/// A controller that has applied every event of [events] up to and including [seq].
CallController playedUpTo(List<AgentEvent> events, int seq) {
  final c = CallController();
  for (final e in events.where((e) => e.seq <= seq)) {
    c.apply(e);
  }
  return c;
}

/// Pumps the counter screen at phone size (390 × 844 unless given).
Future<ValueNotifier<bool>> pumpCounter(
  WidgetTester tester,
  CallController controller, {
  Size size = const Size(390, 844),
  bool muted = false,
  VoidCallback? onRetry,

  /// Which tab's mic opened the counter.
  CounterFocus focus = CounterFocus.sale,

  /// Push the counter over a plain first page, so leaving it can be tested.
  bool pushed = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final micMuted = ValueNotifier(muted);
  addTearDown(micMuted.dispose);
  Widget counter() => CounterScreen(
    controller: controller,
    micMuted: micMuted,
    onRetry: onRetry,
    focus: focus,
  );
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildSaafTheme(),
      home: pushed
          ? Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(
                      context,
                    ).push(MaterialPageRoute<void>(builder: (_) => counter())),
                    child: const Text('First page'),
                  ),
                ),
              ),
            )
          : counter(),
    ),
  );
  if (pushed) {
    await tester.tap(find.text('First page'));
    await tester.pumpAndSettle();
  }
  return micMuted;
}
