// The leave rule (R6) with a fake clock, and the controller that applies it.
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/state/call_state.dart';
import 'package:vocal_vyapar/state/leave_rule.dart';

final t0 = DateTime.utc(2026, 12, 2, 10);
int _seq = 0;

AgentEvent ev(
  String type,
  Map<String, dynamic>? data, {
  int? seq,
  String session = 's-1',
}) => AgentEvent.fromJson({
  'v': 1,
  'type': type,
  'seq': seq ?? ++_seq,
  'ts': '2026-12-02T10:00:00.000Z',
  'session_id': session,
  'turn_id': type == 'session' ? null : 't-1',
  'data': data,
});

AgentEvent approval(String status) => ev('approval', {
  'approval_id': 'a-1',
  'draft_id': 'd-1',
  'status': status,
  'reason': 'credit_over_limit',
});

void main() {
  group('idle', () {
    test('leaves after 2 minutes with no turn event, not before', () {
      final rule = LeaveRule()..joined(t0);
      expect(
        rule.checkIdle(t0.add(const Duration(minutes: 1, seconds: 59))),
        isNull,
      );
      expect(
        rule.checkIdle(t0.add(const Duration(minutes: 2))),
        LeaveReason.idle,
      );
    });

    test('a turn event restarts the count; other events do not', () {
      final rule = LeaveRule()..joined(t0);
      rule.onEvent(
        ev('turn', {'phase': 'user_started'}),
        t0.add(const Duration(minutes: 1)),
      );
      rule.onEvent(
        ev('tool', {'call_id': 'c', 'name': 'x', 'status': 'started'}),
        t0.add(const Duration(minutes: 2)),
      );
      expect(
        rule.checkIdle(t0.add(const Duration(minutes: 2, seconds: 59))),
        isNull,
      );
      expect(
        rule.checkIdle(t0.add(const Duration(minutes: 3))),
        LeaveReason.idle,
      );
    });

    test('a pending approval pauses it; the answer restarts the count', () {
      final rule = LeaveRule()..joined(t0);
      rule.onEvent(approval('pending'), t0.add(const Duration(minutes: 1)));
      expect(rule.timeLeft(t0.add(const Duration(minutes: 10))), isNull);
      expect(rule.checkIdle(t0.add(const Duration(minutes: 10))), isNull);
      rule.onEvent(approval('expired'), t0.add(const Duration(minutes: 3)));
      expect(
        rule.checkIdle(t0.add(const Duration(minutes: 4, seconds: 59))),
        isNull,
      );
      expect(
        rule.checkIdle(t0.add(const Duration(minutes: 5))),
        LeaveReason.idle,
      );
    });

    test('nothing counts before joining or after leaving', () {
      final rule = LeaveRule();
      rule.onEvent(ev('turn', {'phase': 'user_started'}), t0);
      expect(rule.checkIdle(t0.add(const Duration(hours: 1))), isNull);
      rule
        ..joined(t0)
        ..left();
      expect(rule.checkIdle(t0.add(const Duration(hours: 1))), isNull);
    });

    test('time left counts down and never goes negative', () {
      final rule = LeaveRule()..joined(t0);
      expect(
        rule.timeLeft(t0.add(const Duration(seconds: 30))),
        const Duration(seconds: 90),
      );
      expect(rule.timeLeft(t0.add(const Duration(minutes: 9))), Duration.zero);
    });
  });

  group('background', () {
    test('hidden, paused and detached leave; inactive and resumed do not', () {
      expect(
        LeaveRule.forLifecycle(AppLifecycleState.hidden),
        LeaveReason.background,
      );
      expect(
        LeaveRule.forLifecycle(AppLifecycleState.paused),
        LeaveReason.background,
      );
      expect(
        LeaveRule.forLifecycle(AppLifecycleState.detached),
        LeaveReason.background,
      );
      expect(LeaveRule.forLifecycle(AppLifecycleState.inactive), isNull);
      expect(LeaveRule.forLifecycle(AppLifecycleState.resumed), isNull);
    });
  });

  group('discard confirmation', () {
    final draft = ev('draft', {
      'draft_id': 'd-1',
      'intent': 'sale',
      'customer': null,
      'items': <Object>[],
      'total': null,
      'payment': null,
      'missing': ['customer'],
      'status': 'filling',
    });

    test('asked only when the user leaves the screen with a sale open', () {
      final c = CallController()..apply(draft);
      expect(
        LeaveRule.needsDiscardConfirm(LeaveReason.leftScreen, c.state),
        isTrue,
      );
      expect(LeaveRule.needsDiscardConfirm(LeaveReason.idle, c.state), isFalse);
      expect(
        LeaveRule.needsDiscardConfirm(LeaveReason.background, c.state),
        isFalse,
      );
      expect(
        LeaveRule.needsDiscardConfirm(
          LeaveReason.leftScreen,
          CallController().state,
        ),
        isFalse,
      );
    });
  });

  group('controller', () {
    test(
      'ignores old or repeated seq, feeds the leave rule, and notifies listeners',
      () {
        var now = t0;
        final c = CallController(clock: () => now);
        var notified = 0;
        c.addListener(() => notified++);
        c.joined();
        expect(
          c.apply(
            ev('session', {
              'state': 'ready',
              'role': 'owner',
              'language': 'ta',
            }, seq: 1),
          ),
          isTrue,
        );
        expect(
          c.apply(
            ev('session', {
              'state': 'ended',
              'role': 'owner',
              'language': 'ta',
            }, seq: 1),
          ),
          isFalse,
        );
        expect(c.state.status, SessionStatus.ready);
        now = t0.add(const Duration(minutes: 1));
        c.apply(ev('turn', {'phase': 'user_started'}, seq: 2));
        expect(
          c.leaveRule.checkIdle(
            t0.add(const Duration(minutes: 2, seconds: 30)),
          ),
          isNull,
        );
        expect(notified, 2);
      },
    );

    test(
      'leaving clears the screen so the next sitting starts from seq 1 again',
      () {
        final c = CallController()
          ..joined()
          ..apply(
            ev('session', {
              'state': 'ready',
              'role': 'owner',
              'language': 'hi',
            }, seq: 5),
          );
        c.left();
        expect(c.state.status, SessionStatus.notJoined);
        expect(
          c.apply(
            ev('session', {
              'state': 'ready',
              'role': 'owner',
              'language': 'hi',
            }, seq: 1),
          ),
          isTrue,
        );
      },
    );
  });
}
