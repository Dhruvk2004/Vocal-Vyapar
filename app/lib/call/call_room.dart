// One sitting at the counter in a LiveKit room (owner: Dhruv). Asks for the mic, joins with the
// contract-3 answer (url + token), turns the mic on, mutes it locally (R7: the only call
// control) and leaves. Each sitting gets a fresh room link, as each gets a fresh room (R3).
// Events from the agent are read from [CallRoom.link] by the live-events source (P2, PR 6).
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'mic_permission.dart';

enum RoomPhase {
  /// Not in a room. Also where [CallRoom.leave] ends.
  idle,

  /// Waiting for the user's answer to the mic prompt.
  checkingMic,

  /// The user said no to the mic; asking again is allowed.
  micDenied,

  /// The phone won't ask again; the mic can only be turned on in Settings.
  micBlocked,
  connecting,
  connected,

  /// LiveKit is getting the connection back; the mic is not heard until it does.
  reconnecting,

  /// The room closed without the user leaving; see [CallRoomState.drop].
  dropped,

  /// Joining failed; see [CallRoomState.error].
  failed,
}

/// Why the room closed without the user leaving.
enum RoomDrop {
  /// The room was closed on the server (deleted, or the server shut down).
  serverEnded,

  /// The same account joined from another phone.
  signedInElsewhere,

  /// The server removed this phone from the room.
  removed,

  /// The connection was lost and couldn't be got back.
  network,
  unknown,
}

@immutable
class CallRoomState {
  const CallRoomState({
    this.phase = RoomPhase.idle,
    this.muted = false,
    this.drop,
    this.error,
  });

  final RoomPhase phase;

  /// The local mute (R7). Only meaningful while [inRoom].
  final bool muted;
  final RoomDrop? drop;

  /// `connect_failed`, `mic_failed` or `mic_check_failed`.
  final String? error;

  bool get inRoom =>
      phase == RoomPhase.connected || phase == RoomPhase.reconnecting;

  bool get busy =>
      phase == RoomPhase.checkingMic || phase == RoomPhase.connecting;

  /// The agent can hear the shopkeeper right now.
  bool get micLive => phase == RoomPhase.connected && !muted;

  CallRoomState copyWith({RoomPhase? phase, bool? muted, String? error}) =>
      CallRoomState(
        phase: phase ?? this.phase,
        muted: muted ?? this.muted,
        drop: drop,
        error: error ?? this.error,
      );

  @override
  bool operator ==(Object other) =>
      other is CallRoomState &&
      other.phase == phase &&
      other.muted == muted &&
      other.drop == drop &&
      other.error == error;

  @override
  int get hashCode => Object.hash(phase, muted, drop, error);

  @override
  String toString() =>
      'CallRoomState($phase, muted: $muted, drop: $drop, error: $error)';
}

sealed class RoomLinkEvent {
  const RoomLinkEvent();
}

class LinkReconnecting extends RoomLinkEvent {
  const LinkReconnecting();
}

class LinkReconnected extends RoomLinkEvent {
  const LinkReconnected();
}

class LinkDisconnected extends RoomLinkEvent {
  const LinkDisconnected(this.drop);
  final RoomDrop drop;
}

/// The few room calls the counter needs, so [CallRoom] can be tested without LiveKit.
abstract interface class RoomLink {
  Stream<RoomLinkEvent> get events;
  Future<void> connect(String url, String token);
  Future<void> setMicEnabled(bool enabled);
  Future<void> disconnect();
  Future<void> dispose();
}

typedef RoomLinkFactory = RoomLink Function();

class CallRoom extends ValueNotifier<CallRoomState> {
  CallRoom({required this._newLink, required this._mic})
    : super(const CallRoomState());

  final RoomLinkFactory _newLink;
  final MicPermission _mic;

  RoomLink? _link;
  StreamSubscription<RoomLinkEvent>? _linkEvents;

  /// Goes up whenever a sitting starts or ends, so work from an older sitting is dropped.
  int _sitting = 0;
  bool _disposed = false;

  CallRoomState get state => value;

  /// The current sitting's room, or null outside one.
  RoomLink? get link => _link;

  /// Asks for the mic on its own, before anything else is spent on the sitting (such as a
  /// call token). True when granted, with the room back in [RoomPhase.idle]; otherwise the room
  /// ends in [RoomPhase.micDenied], [RoomPhase.micBlocked] or [RoomPhase.failed]
  /// (`mic_check_failed`). False too while a sitting is starting or running, or when a leave
  /// overtakes the prompt.
  Future<bool> askForMic() async {
    if (_disposed || state.busy || state.inRoom) return false;
    final sitting = ++_sitting;
    if (!await _micGranted(sitting)) return false;
    _set(const CallRoomState());
    return true;
  }

  /// Asks for the mic (unless [askMic] is false because [askForMic] just did), joins the room
  /// and turns the mic on. Does nothing while a sitting is starting or running. Ends in
  /// [RoomPhase.connected], or in [RoomPhase.micDenied], [RoomPhase.micBlocked] or
  /// [RoomPhase.failed]. [beforeConnect] gets the new link before it connects, so the agent's
  /// first events can be listened for.
  Future<void> join({
    required String url,
    required String token,
    bool askMic = true,
    void Function(RoomLink link)? beforeConnect,
  }) async {
    if (_disposed || state.busy || state.inRoom) return;
    final sitting = ++_sitting;
    if (askMic && !await _micGranted(sitting)) return;

    _set(const CallRoomState(phase: RoomPhase.connecting));
    final link = _newLink();
    _link = link;
    _linkEvents = link.events.listen((e) => _onLink(sitting, e));
    var failure = 'connect_failed';
    try {
      beforeConnect?.call(link);
      await link.connect(url, token);
      if (sitting != _sitting) return;
      failure = 'mic_failed';
      await link.setMicEnabled(true);
    } catch (_) {
      if (sitting != _sitting) return;
      _sitting++;
      await _close();
      _set(CallRoomState(phase: RoomPhase.failed, error: failure));
      return;
    }
    if (sitting != _sitting) return;
    _set(const CallRoomState(phase: RoomPhase.connected));
  }

  /// The mic prompt for [sitting]: true when granted; otherwise the room's state says why.
  Future<bool> _micGranted(int sitting) async {
    _set(const CallRoomState(phase: RoomPhase.checkingMic));
    final MicAccess access;
    try {
      access = await _mic.request();
    } catch (_) {
      if (sitting == _sitting) {
        _set(
          const CallRoomState(
            phase: RoomPhase.failed,
            error: 'mic_check_failed',
          ),
        );
      }
      return false;
    }
    if (sitting != _sitting) return false;
    if (access != MicAccess.granted) {
      _set(
        CallRoomState(
          phase: access == MicAccess.blocked
              ? RoomPhase.micBlocked
              : RoomPhase.micDenied,
        ),
      );
      return false;
    }
    return true;
  }

  /// The local mute (R7). Shows at once; if the phone refuses, the old value comes back with
  /// `mic_failed`.
  Future<void> setMuted(bool muted) async {
    final link = _link;
    if (link == null || !state.inRoom || state.muted == muted) return;
    final sitting = _sitting;
    _set(state.copyWith(muted: muted));
    try {
      await link.setMicEnabled(!muted);
    } catch (_) {
      if (sitting == _sitting && state.inRoom) {
        _set(state.copyWith(muted: !muted, error: 'mic_failed'));
      }
    }
  }

  Future<void> toggleMute() => setMuted(!state.muted);

  /// Leaves the room (or stops a join that hasn't finished) and goes back to [RoomPhase.idle].
  Future<void> leave() async {
    _sitting++;
    await _close();
    _set(const CallRoomState());
  }

  /// Opens this app's page in Settings, for [RoomPhase.micBlocked].
  Future<bool> openMicSettings() => _mic.openSettings();

  void _onLink(int sitting, RoomLinkEvent event) {
    if (sitting != _sitting) return;
    switch (event) {
      case LinkReconnecting():
        if (state.inRoom) _set(state.copyWith(phase: RoomPhase.reconnecting));
      case LinkReconnected():
        if (state.phase == RoomPhase.reconnecting) {
          _set(state.copyWith(phase: RoomPhase.connected));
        }
      case LinkDisconnected(:final drop):
        // While connecting, the failed connect() says what went wrong instead.
        if (!state.inRoom) return;
        _sitting++;
        unawaited(_close());
        _set(CallRoomState(phase: RoomPhase.dropped, drop: drop));
    }
  }

  Future<void> _close() async {
    final link = _link;
    final events = _linkEvents;
    _link = null;
    _linkEvents = null;
    await events?.cancel();
    if (link == null) return;
    try {
      await link.disconnect();
    } catch (_) {
      // Already gone; nothing left to close.
    }
    try {
      await link.dispose();
    } catch (_) {}
  }

  void _set(CallRoomState next) {
    if (!_disposed) value = next;
  }

  @override
  void dispose() {
    _disposed = true;
    _sitting++;
    unawaited(_close());
    super.dispose();
  }
}
