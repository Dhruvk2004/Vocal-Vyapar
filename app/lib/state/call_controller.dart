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

  /// The app joined a room: the idle count starts.
  void joined() => leaveRule.joined(_clock());

  /// The app left the room: the next mic tap starts a fresh sitting with a clean screen.
  void left() {
    leaveRule.left();
    _sequencer = EventSequencer();
    _state = const CallState();
    notifyListeners();
  }
}
