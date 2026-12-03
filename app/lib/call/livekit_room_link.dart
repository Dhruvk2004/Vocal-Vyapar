// The real room behind [RoomLink] (owner: Dhruv): a LiveKit Room set up for a voice call at a
// noisy counter. Echo cancellation, noise suppression and auto gain are set here on purpose, not
// left to defaults, and agent audio plays on the loudspeaker. The phone losing its network shows
// as reconnecting at once ([LinkHealth]), not only when LiveKit's keep-alive notices.
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:livekit_client/livekit_client.dart';

import 'call_room.dart';
import 'link_health.dart';

/// Mic settings for the counter. The high-pass filter cuts fan and traffic hum; muting stops
/// the capture, so the phone's mic indicator goes off while muted.
const counterVoice = AudioCaptureOptions(
  echoCancellation: true,
  noiseSuppression: true,
  autoGainControl: true,
  highPassFilter: true,
  voiceIsolation: true,
  typingNoiseDetection: true,
  stopAudioCaptureOnMute: true,
);

const counterRoomOptions = RoomOptions(
  defaultAudioCaptureOptions: counterVoice,
  defaultAudioOutputOptions: AudioOutputOptions(speakerOn: true),
  // Audio only: nothing to adapt or simulcast.
  adaptiveStream: false,
  dynacast: false,
  stopLocalTrackOnUnpublish: true,
);

RoomDrop roomDropFrom(DisconnectReason? reason) => switch (reason) {
  DisconnectReason.serverShutdown ||
  DisconnectReason.roomDeleted => RoomDrop.serverEnded,
  DisconnectReason.duplicateIdentity => RoomDrop.signedInElsewhere,
  DisconnectReason.participantRemoved => RoomDrop.removed,
  DisconnectReason.disconnected ||
  DisconnectReason.signalingConnectionFailure ||
  DisconnectReason.joinFailure ||
  DisconnectReason.stateMismatch => RoomDrop.network,
  _ => RoomDrop.unknown,
};

/// True while the phone has some network (Wi-Fi, mobile data, ethernet…).
Stream<bool> phoneOnline() => Connectivity().onConnectivityChanged.map(
  (r) => !r.contains(ConnectivityResult.none),
);

class LiveKitRoomLink implements RoomLink {
  LiveKitRoomLink({this._online = phoneOnline})
    : room = Room(roomOptions: counterRoomOptions) {
    _health = LinkHealth(_add);
    _listener = room.createListener()
      ..on<RoomReconnectingEvent>((_) => _health.sdkReconnecting())
      ..on<RoomReconnectedEvent>((_) => _health.sdkReconnected())
      ..on<RoomDisconnectedEvent>(
        (e) => _add(LinkDisconnected(roomDropFrom(e.reason))),
      );
  }

  /// The LiveKit room, for reading the agent's data messages (P2, PR 6).
  final Room room;
  final Stream<bool> Function() _online;
  late final LinkHealth _health;
  late final EventsListener<RoomEvent> _listener;
  StreamSubscription<bool>? _network;
  final _events = StreamController<RoomLinkEvent>.broadcast();

  void _add(RoomLinkEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  @override
  Stream<RoomLinkEvent> get events => _events.stream;

  @override
  Future<void> connect(String url, String token) async {
    await room.connect(url, token);
    // Only once in the room: before that, a missing network is a failed connect.
    _network ??= _online().listen((online) => _health.network(online: online));
  }

  @override
  Future<void> setMicEnabled(bool enabled) async {
    final me = room.localParticipant;
    if (me == null) throw StateError('not in a room');
    await me.setMicrophoneEnabled(enabled, audioCaptureOptions: counterVoice);
  }

  @override
  Future<void> disconnect() async {
    await _stopWatching();
    await room.disconnect();
  }

  Future<void> _stopWatching() async {
    final network = _network;
    _network = null;
    _health.dispose();
    await network?.cancel();
  }

  @override
  Future<void> dispose() async {
    await _stopWatching();
    await _listener.dispose();
    await _events.close();
    await room.dispose();
  }
}
