// Live mode (owner: Dhruv): contract-1 events from the agent worker in the LiveKit room. Only data
// messages on topic `agent-events` sent by an AGENT participant get through; everything else is
// dropped and counted, never shown. The screen can't tell this source from replay mode.
import 'dart:async';

import '../contracts/agent_event.dart';
import 'agent_event_source.dart';

export '../contracts/agent_event.dart' show agentEventsTopic;

/// What the room knows about who sent a message.
enum SenderKind {
  agent,
  other,

  /// LiveKit delivered the message before announcing its sender.
  notYetKnown,
}

sealed class RoomFeedItem {
  const RoomFeedItem();
}

/// One data message from the room.
class RoomData extends RoomFeedItem {
  const RoomData({
    required this.topic,
    required this.payload,
    required this.senderIdentity,
    required this.sender,
  });

  final String? topic;
  final List<int> payload;

  /// Empty for data sent by the server API or a hidden participant.
  final String senderIdentity;
  final SenderKind sender;
}

/// A participant the room has now announced, so held messages from it can be judged.
class SenderAnnounced extends RoomFeedItem {
  const SenderAnnounced(this.identity, {required this.isAgent});

  final String identity;
  final bool isAgent;
}

/// The room's data messages and participant joins, so the source can be tested without LiveKit.
abstract interface class RoomFeed {
  Stream<RoomFeedItem> get items;

  /// Stops listening to the room.
  Future<void> dispose();
}

enum DropReason {
  /// Not on topic `agent-events`.
  topic,

  /// Not sent by an agent (a person, the server API, a hidden participant).
  sender,

  /// The sender was never announced in time, or too many messages were waiting.
  unknownSender,

  /// Not a contract-1 event.
  payload,
}

class LiveEventSource implements AgentEventSource {
  /// Create and listen before the room connects: the worker sends its first events the moment it
  /// joins. A message from a sender LiveKit hasn't announced yet waits up to [holdFor] for the
  /// announcement; at most [maxHeld] wait at once.
  LiveEventSource(
    this._feed, {
    this.holdFor = const Duration(seconds: 5),
    this.maxHeld = 32,
    this.onDrop,
  });

  final RoomFeed _feed;
  final Duration holdFor;
  final int maxHeld;

  /// Called for every dropped message, for debug logs. Never shown on screen.
  final void Function(DropReason reason)? onDrop;

  final _out = StreamController<AgentEvent>.broadcast();
  final _dropped = <DropReason, int>{};
  final _held = <String, List<RoomData>>{};
  final _holdTimers = <String, Timer>{};
  StreamSubscription<RoomFeedItem>? _sub;
  Completer<void>? _done;

  @override
  Stream<AgentEvent> get events => _out.stream;

  /// How many messages were dropped, by reason.
  Map<DropReason, int> get dropped => Map.unmodifiable(_dropped);

  bool get isRunning => _sub != null;

  int get _heldCount => _held.values.fold(0, (n, list) => n + list.length);

  /// Listens to the room until [stop], [dispose] or the room's feed ends.
  @override
  Future<void> start() {
    if (_out.isClosed) throw StateError('LiveEventSource is disposed');
    final running = _done;
    if (running != null) return running.future;
    final done = _done = Completer<void>();
    _sub = _feed.items.listen(_onItem, onDone: () => _finish(done));
    return done.future;
  }

  void _onItem(RoomFeedItem item) {
    switch (item) {
      case RoomData():
        _onData(item);
      case SenderAnnounced(:final identity, :final isAgent):
        _holdTimers.remove(identity)?.cancel();
        final held = _held.remove(identity) ?? const [];
        for (final data in held) {
          isAgent ? _emit(data.payload) : _drop(DropReason.sender);
        }
    }
  }

  void _onData(RoomData data) {
    if (data.topic != agentEventsTopic) return _drop(DropReason.topic);
    switch (data.sender) {
      case SenderKind.agent:
        _emit(data.payload);
      case SenderKind.other:
        _drop(DropReason.sender);
      case SenderKind.notYetKnown:
        _hold(data);
    }
  }

  void _hold(RoomData data) {
    final who = data.senderIdentity;
    if (who.isEmpty) return _drop(DropReason.sender);
    if (_heldCount >= maxHeld) return _drop(DropReason.unknownSender);
    _held.putIfAbsent(who, () => []).add(data);
    _holdTimers[who] ??= Timer(holdFor, () {
      _holdTimers.remove(who);
      final expired = _held.remove(who) ?? const [];
      for (var i = 0; i < expired.length; i++) {
        _drop(DropReason.unknownSender);
      }
    });
  }

  void _emit(List<int> payload) {
    final AgentEvent event;
    try {
      event = AgentEvent.fromPayload(payload);
    } on Object {
      return _drop(DropReason.payload);
    }
    if (!_out.isClosed) _out.add(event);
  }

  void _drop(DropReason reason) {
    _dropped.update(reason, (n) => n + 1, ifAbsent: () => 1);
    onDrop?.call(reason);
  }

  void _finish(Completer<void> done) {
    if (!done.isCompleted) done.complete();
    if (identical(_done, done)) _done = null;
  }

  @override
  Future<void> stop() async {
    final sub = _sub;
    _sub = null;
    for (final t in _holdTimers.values) {
      t.cancel();
    }
    _holdTimers.clear();
    _held.clear();
    await sub?.cancel();
    final done = _done;
    if (done != null) _finish(done);
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _out.close();
  }
}
