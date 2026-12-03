// Holds the counter screen's state: filters events by seq, reduces them, and tracks the leave rule.
// Owner: Dhruv. Event sources (replay now, LiveKit in P2) call [apply]; widgets listen.
import 'package:flutter/foundation.dart';

import '../contracts/agent_event.dart';
import 'call_reducer.dart';
import 'call_state.dart';
import 'leave_rule.dart';

class CallController extends ChangeNotifier {
  CallController({LeaveRule? leaveRule, DateTime Function()? clock})
    : leaveRule = leaveRule ?? LeaveRule(),
      _clock = clock ?? DateTime.now;

  final LeaveRule leaveRule;
  final DateTime Function() _clock;
  EventSequencer _sequencer = EventSequencer();
  CallState _state = const CallState();

  CallState get state => _state;

  /// Applies [event] if it is newer than the last one for its session. Returns false when ignored.
  bool apply(AgentEvent event) {
    if (!_sequencer.accept(event)) return false;
    _state = reduceCallState(_state, event);
    leaveRule.onEvent(event, _clock());
    notifyListeners();
    return true;
  }

  /// [LeaveReason.idle] once no `turn` event has come for the leave rule's limit (R6).
  LeaveReason? checkIdle() => leaveRule.checkIdle(_clock());

  /// The app joined a room: the idle count starts.
  void joined() => leaveRule.joined(_clock());

  /// The phone's connection to the room dropped ([down] true) or came back. While down, the
  /// screen shows "Reconnecting" and the mic is off. When it's back, the worker resends the session,
  /// the draft and any pending approval (contract 1, section 4), and those replace what is shown.
  void setLinkDown(bool down) {
    if (_state.linkDown == down) return;
    _state = _state.copyWith(linkDown: down);
    notifyListeners();
  }

  /// The app left the room: the next mic tap starts a fresh sitting with a clean screen.
  void left() {
    leaveRule.left();
    _sequencer = EventSequencer();
    _state = const CallState();
    notifyListeners();
  }
}
