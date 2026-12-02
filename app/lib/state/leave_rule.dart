// When the app leaves the LiveKit room (decision R6, AGENTS.md "Leaving the call").
// Owner: Dhruv. Pure logic: the caller passes the time in, so tests use a fake clock.
import 'package:flutter/widgets.dart' show AppLifecycleState;

import '../contracts/agent_event.dart';
import 'call_state.dart';

enum LeaveReason {
  /// No `turn` event for [LeaveRule.idleLimit].
  idle,

  /// The app went to the background.
  background,

  /// The user left the counter screen (opened Dues, Stock…).
  leftScreen,
}

class LeaveRule {
  LeaveRule({this.idleLimit = const Duration(minutes: 2)});

  final Duration idleLimit;
  DateTime? _lastActivity;
  bool _approvalPending = false;

  bool get approvalPending => _approvalPending;

  /// Start counting when the app has joined the room.
  void joined(DateTime now) => _lastActivity = now;

  /// Forget everything when the app leaves the room.
  void left() {
    _lastActivity = null;
    _approvalPending = false;
  }

  /// Feed every accepted event. A `turn` event is activity. A pending approval pauses the timer;
  /// when the owner answers (or it expires) the count starts again from then.
  void onEvent(AgentEvent event, DateTime now) {
    if (_lastActivity == null) return;
    switch (event.type) {
      case AgentEventType.turn:
        _lastActivity = now;
      case AgentEventType.approval:
        final pending = event.data!['status'] == 'pending';
        if (_approvalPending && !pending) _lastActivity = now;
        _approvalPending = pending;
      default:
        break;
    }
  }

  /// Time left before the idle leave, or null when not joined or paused for an approval.
  Duration? timeLeft(DateTime now) {
    if (_lastActivity == null || _approvalPending) return null;
    final left = idleLimit - now.difference(_lastActivity!);
    return left.isNegative ? Duration.zero : left;
  }

  /// [LeaveReason.idle] once the limit has passed, otherwise null.
  LeaveReason? checkIdle(DateTime now) =>
      timeLeft(now) == Duration.zero ? LeaveReason.idle : null;

  /// [LeaveReason.background] when Android moves the app off screen. `inactive` (notification
  /// shade, incoming-call banner) does not count.
  static LeaveReason? forLifecycle(AppLifecycleState state) => switch (state) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => LeaveReason.background,
    _ => null,
  };

  /// Ask "Discard the current sale?" only when the user leaves the screen themselves with a sale
  /// open. Idle and background leave without asking; the unsaved draft is dropped either way.
  static bool needsDiscardConfirm(LeaveReason reason, CallState state) =>
      reason == LeaveReason.leftScreen && state.hasOpenDraft;
}
