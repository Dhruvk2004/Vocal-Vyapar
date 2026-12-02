// The counter screen once a sale turns: the spoken yes/no, waiting for the owner, saved,
// not saved, undone, the reconnecting strip, warnings, the error screen with Retry, the
// toasts and the "Discard the current sale?" question (R6). Driven by the bundled recordings.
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

  CallController at(Replay r, int seq) => playedUpTo(rec[r]!, seq);

  /// Applies the events after [from] up to and including [to].
  void playOn(CallController c, Replay r, int from, int to) {
    for (final e in rec[r]!.where((e) => e.seq > from && e.seq <= to)) {
      c.apply(e);
    }
  }

  group('spoken yes or no (R7, R18)', () {
    testWidgets('the readback asks for haan or nahi, with no buttons', (
      tester,
    ) async {
      await pumpCounter(tester, at(Replay.sampleSale, 20));

      expect(find.text('Say “haan” to save, “nahi” to change'), findsOneWidget);
      expect(find.text('₹90'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
    });
  });

  group('waiting for the owner (R10)', () {
    testWidgets('on hold with the reason, due and limit from the draft', (
      tester,
    ) async {
      await pumpCounter(tester, at(Replay.sampleSale, 30));

      expect(find.text('Waiting for owner'), findsOneWidget);
      expect(find.text('On hold'), findsOneWidget);
      expect(find.text('Over the credit limit'), findsOneWidget);
      expect(find.text('₹550 already due · limit ₹600'), findsOneWidget);
      expect(find.text('Waiting for owner…'), findsOneWidget);
    });
  });

  group('after the sale', () {
    testWidgets('owner approved and saved: balance and a stock warning', (
      tester,
    ) async {
      await pumpCounter(tester, at(Replay.sampleSale, 38));

      expect(find.text('Owner approved · Saved'), findsOneWidget);
      expect(find.text('Meena didi'), findsOneWidget);
      expect(find.text('Total due now'), findsOneWidget);
      expect(find.text('₹640'), findsOneWidget);
      expect(find.text('₹90'), findsOneWidget);
      expect(find.text('Water bottle × 2 · Parle-G × 5'), findsOneWidget);
      expect(find.text('Parle-G low stock: 4 left'), findsOneWidget);
    });

    testWidgets('saved without an approval just says Saved', (tester) async {
      await pumpCounter(tester, at(Replay.undo, 24));

      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('Owner approved · Saved'), findsNothing);
      expect(find.text('₹120'), findsOneWidget, reason: 'balance');
    });

    testWidgets('owner said no: not saved', (tester) async {
      await pumpCounter(tester, at(Replay.approvalRejected, 27));

      expect(find.text('Owner said no · Not saved'), findsOneWidget);
      expect(find.text('Not saved'), findsOneWidget);
      expect(find.text('₹50'), findsOneWidget);
      expect(find.text('Total due now'), findsNothing);
    });

    testWidgets('no answer in time: not saved', (tester) async {
      await pumpCounter(tester, at(Replay.approvalExpired, 27));

      expect(find.text('No answer from owner · Not saved'), findsOneWidget);
      expect(find.text('Owner said no · Not saved'), findsNothing);
    });

    testWidgets('undo: the entry is shown removed', (tester) async {
      await pumpCounter(tester, at(Replay.undo, 33));

      expect(find.text('Removed · entry undone'), findsOneWidget);
      expect(find.text('Removed'), findsOneWidget);
      expect(find.text('₹30'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
    });
  });

  group('toasts', () {
    testWidgets('a save shows the amount and how it was paid', (tester) async {
      final c = at(Replay.sampleSale, 36);
      await pumpCounter(tester, c);
      expect(find.byType(SnackBar), findsNothing);

      playOn(c, Replay.sampleSale, 36, 38);
      await tester.pump();
      expect(find.text('Saved ₹90 · credit'), findsOneWidget);
    });

    testWidgets('an undo says which entry went', (tester) async {
      final c = at(Replay.undo, 32);
      await pumpCounter(tester, c);

      playOn(c, Replay.undo, 32, 33);
      await tester.pump();
      expect(find.text('Undone · ₹30 entry removed'), findsOneWidget);
    });

    testWidgets('a save already on screen is not toasted again', (
      tester,
    ) async {
      await pumpCounter(tester, at(Replay.sampleSale, 38));
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('connection and errors', () {
    testWidgets('reconnecting shows the strip; it goes once back', (
      tester,
    ) async {
      final c = at(Replay.reconnecting, 26);
      await pumpCounter(tester, c);
      expect(
        find.text('Reconnecting… the mic is off until it’s back'),
        findsOneWidget,
      );

      playOn(c, Replay.reconnecting, 26, 27);
      await tester.pump();
      expect(
        find.text('Reconnecting… the mic is off until it’s back'),
        findsNothing,
      );
    });

    testWidgets('a recoverable error is a warning above the bill', (
      tester,
    ) async {
      final c = at(Replay.errors, 9);
      await pumpCounter(tester, c);
      expect(
        find.text("Couldn't reach the shop ledger. Trying again."),
        findsOneWidget,
      );
      expect(find.text('Can’t continue right now'), findsNothing);

      playOn(c, Replay.errors, 9, 16);
      await tester.pump();
      expect(
        find.textContaining('reach the shop ledger'),
        findsNothing,
        reason: 'clears when the shopkeeper speaks again',
      );
    });

    testWidgets('an error that ends the call: Retry starts afresh', (
      tester,
    ) async {
      var retried = 0;
      await pumpCounter(
        tester,
        at(Replay.errors, 22),
        onRetry: () => retried++,
      );

      expect(find.text('Can’t continue right now'), findsOneWidget);
      expect(
        find.text('The voice agent stopped. Tap Retry to start again.'),
        findsOneWidget,
      );
      expect(find.text('Connecting…'), findsNothing, reason: 'no mic orb');

      await tester.tap(find.text('Retry'));
      expect(retried, 1);
    });
  });

  group('leaving with a sale open (R6)', () {
    testWidgets('asks first; Stay keeps the sale on screen', (tester) async {
      await pumpCounter(tester, at(Replay.sampleSale, 19), pushed: true);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard the current sale?'), findsOneWidget);

      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(find.text('Discard the current sale?'), findsNothing);
      expect(find.text('Meena didi'), findsOneWidget);
    });

    testWidgets('Discard and leave goes back', (tester) async {
      await pumpCounter(tester, at(Replay.sampleSale, 19), pushed: true);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard and leave'));
      await tester.pumpAndSettle();
      expect(find.text('First page'), findsOneWidget);
    });

    testWidgets('no sale open: leaves without asking', (tester) async {
      await pumpCounter(tester, at(Replay.sampleSale, 38), pushed: true);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard the current sale?'), findsNothing);
      expect(find.text('First page'), findsOneWidget);
    });
  });
}
