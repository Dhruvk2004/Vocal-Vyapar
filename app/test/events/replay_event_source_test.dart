// Replay timing and control: gaps come from the recording's `ts`, speed and maxGap scale them,
// stop halts at once, and a second start never plays twice.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/events/agent_event_source.dart';
import 'package:vocal_vyapar/events/replay_event_source.dart';
import 'package:vocal_vyapar/state/call_controller.dart';

String line(int seq, String ts) => jsonEncode({
  'v': 1,
  'type': 'turn',
  'seq': seq,
  'ts': ts,
  'session_id': 's-1',
  'turn_id': 't-1',
  'data': {'phase': 'user_started'},
});

/// Four events: 0 ms, +300 ms, +1500 ms, +20 s.
final fourEvents = parseRecording(
  [
    line(1, '2026-12-02T10:00:00.000Z'),
    line(2, '2026-12-02T10:00:00.300Z'),
    line(3, '2026-12-02T10:00:01.800Z'),
    line(4, '2026-12-02T10:00:21.800Z'),
  ].join('\n'),
);

/// Records each wait instead of sleeping.
class FakeWait {
  final List<Duration> gaps = [];
  void Function(int call)? onCall;

  Future<void> call(Duration gap) async {
    gaps.add(gap);
    onCall?.call(gaps.length);
  }
}

void main() {
  group('parseRecording', () {
    test('skips blank lines and keeps file order', () {
      final events = parseRecording(
        '${line(1, '2026-12-02T10:00:00.000Z')}\n\n${line(2, '2026-12-02T10:00:00.300Z')}\n',
      );
      expect(events.map((e) => e.seq), [1, 2]);
    });

    test('a line outside contract 1 fails with its line number', () {
      final bad = '${line(1, '2026-12-02T10:00:00.000Z')}\n{"v": 2}';
      expect(
        () => parseRecording(bad),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('line 2'),
          ),
        ),
      );
    });
  });

  group('timing', () {
    test(
      'waits the gap between timestamps, cutting long gaps to maxGap',
      () async {
        final wait = FakeWait();
        final source = ReplayEventSource(fourEvents, wait: wait.call);
        final got = <int>[];
        source.events.listen((e) => got.add(e.seq));

        await source.start();
        await pumpEventQueue();

        expect(wait.gaps, [
          const Duration(milliseconds: 300),
          const Duration(milliseconds: 1500),
          const Duration(seconds: 8),
        ]);
        expect(got, [1, 2, 3, 4]);
        expect(source.isPlaying, isFalse);
      },
    );

    test('speed 2 halves every gap, after the maxGap cut', () async {
      final wait = FakeWait();
      final source = ReplayEventSource(
        fourEvents,
        speed: 2,
        maxGap: const Duration(seconds: 10),
        wait: wait.call,
      );
      await source.start();
      expect(wait.gaps, [
        const Duration(milliseconds: 150),
        const Duration(milliseconds: 750),
        const Duration(seconds: 5),
      ]);
    });

    test('events with the same timestamp go out without a wait', () async {
      final wait = FakeWait();
      final same = parseRecording(
        [
          line(1, '2026-12-02T10:00:00.000Z'),
          line(2, '2026-12-02T10:00:00.000Z'),
        ].join('\n'),
      );
      final source = ReplayEventSource(same, wait: wait.call);
      await source.start();
      expect(wait.gaps, isEmpty);
      expect(source.isPlaying, isFalse);
    });

    test('speed must be above zero', () {
      expect(
        () => ReplayEventSource(fourEvents, speed: 0),
        throwsArgumentError,
      );
    });
  });

  group('control', () {
    test('stop during a gap sends nothing more', () async {
      final wait = FakeWait();
      final source = ReplayEventSource(fourEvents, wait: wait.call);
      final got = <int>[];
      source.events.listen((e) => got.add(e.seq));
      wait.onCall = (n) {
        if (n == 2) source.stop();
      };

      await source.start();
      await pumpEventQueue();

      expect(got, [1, 2]);
      expect(source.isPlaying, isFalse);
    });

    test('a second start while playing returns the same playback', () async {
      final gate = Completer<void>();
      final source = ReplayEventSource(fourEvents, wait: (_) => gate.future);
      final got = <int>[];
      source.events.listen((e) => got.add(e.seq));

      final first = source.start();
      final second = source.start();
      expect(identical(first, second), isTrue);
      expect(source.isPlaying, isTrue);

      gate.complete();
      await first;
      await pumpEventQueue();
      expect(got, [1, 2, 3, 4]);
    });

    test('start after stop plays from the first event again', () async {
      final wait = FakeWait();
      final source = ReplayEventSource(fourEvents, wait: wait.call);
      final got = <int>[];
      source.events.listen((e) => got.add(e.seq));
      wait.onCall = (n) {
        if (n == 1) source.stop();
      };
      await source.start();
      wait.onCall = null;
      await source.start();
      await pumpEventQueue();
      expect(got, [1, 1, 2, 3, 4]);
    });

    test('a disposed source cannot start', () async {
      final source = ReplayEventSource(fourEvents, wait: FakeWait().call);
      await source.dispose();
      expect(source.start, throwsStateError);
    });
  });

  test('feedController sends every event into the controller', () async {
    final source = ReplayEventSource(fourEvents, wait: FakeWait().call);
    final controller = CallController();
    final applied = <AgentEvent>[];
    controller.addListener(() => applied.add(fourEvents[applied.length]));
    final sub = feedController(source, controller);

    await source.start();
    await pumpEventQueue();
    await sub.cancel();

    expect(applied, hasLength(4));
    expect(controller.state.sessionId, 's-1');
  });
}
