// Where the counter screen's events come from (owner: Dhruv). Replay mode now; the LiveKit room in P2.
// Both give the same contract-1 events, so the screen and its tests never know which one is running.
import 'dart:async';

import '../contracts/agent_event.dart';
import '../state/call_controller.dart';

abstract interface class AgentEventSource {
  /// Contract-1 events in the order they arrive. Listen before calling [start].
  Stream<AgentEvent> get events;

  /// Starts sending events. Completes when the source has nothing more to send or is stopped.
  Future<void> start();

  /// Stops sending events. Safe to call when not started.
  Future<void> stop();

  /// Frees the source. It can't be started again.
  Future<void> dispose();
}

/// Feeds every event from [source] into [controller]. Cancel the subscription to unhook them.
StreamSubscription<AgentEvent> feedController(
  AgentEventSource source,
  CallController controller,
) => source.events.listen(controller.apply);
