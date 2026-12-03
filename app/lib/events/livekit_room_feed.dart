// The real [RoomFeed] (owner: Dhruv): data messages and participant joins from a LiveKit Room.
import 'dart:async';

import 'package:livekit_client/livekit_client.dart';

import 'live_event_source.dart';

SenderKind senderKindOf(RemoteParticipant? participant) =>
    switch (participant) {
      null => SenderKind.notYetKnown,
      _ when participant.kind == ParticipantKind.AGENT => SenderKind.agent,
      _ => SenderKind.other,
    };

class LiveKitRoomFeed implements RoomFeed {
  /// Make it from the Room before connecting, so the worker's first events aren't missed.
  LiveKitRoomFeed(Room room) : _listener = room.createListener() {
    _listener
      ..on<DataReceivedEvent>(
        (e) => _add(
          RoomData(
            topic: e.topic,
            payload: e.data,
            senderIdentity: e.participant?.identity ?? e.participantIdentity,
            sender: senderKindOf(e.participant),
          ),
        ),
      )
      ..on<ParticipantConnectedEvent>(
        (e) => _add(
          SenderAnnounced(
            e.participant.identity,
            isAgent: e.participant.kind == ParticipantKind.AGENT,
          ),
        ),
      );
  }

  final EventsListener<RoomEvent> _listener;
  final _items = StreamController<RoomFeedItem>.broadcast();

  void _add(RoomFeedItem item) {
    if (!_items.isClosed) _items.add(item);
  }

  @override
  Stream<RoomFeedItem> get items => _items.stream;

  @override
  Future<void> dispose() async {
    await _listener.dispose();
    await _items.close();
  }
}
