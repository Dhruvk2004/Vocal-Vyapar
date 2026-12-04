// One live sitting at the counter (owner: Dhruv): mic tap → mic prompt → token (contract 3) →
// room → agent events into the counter screen, and the leave rule (R6) on the real room. Leaving
// ends the sitting and clears the screen; the next mic tap starts a fresh one in a new room (R3).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;

import '../account/account_api.dart';
import '../events/agent_event_source.dart';
import '../events/live_event_source.dart';
import '../language/call_language.dart';
import '../state/call_controller.dart';
import '../state/call_state.dart';
import '../state/leave_rule.dart';
import 'call_room.dart';
import 'call_token.dart';

enum SittingPhase {
  /// Not in a room: the mic orb says "Tap the mic to start".
  idle,

  /// Getting the token and joining.
  starting,
  live,
  micDenied,
  micBlocked,

  /// Couldn't start; [LiveSitting.problem] says why, and Retry starts again.
  failed,
}

typedef RoomFeedFor = RoomFeed Function(RoomLink link);

class LiveSitting extends ChangeNotifier {
  LiveSitting({
    required this._tokens,
    required this._language,
    required this._room,
    required this._feedFor,
    required this.calls,
    this.idleCheckEvery = const Duration(seconds: 1),
    this.agentWait = const Duration(seconds: 20),
  }) {
    _room.addListener(_onRoom);
    calls.addListener(_onCalls);
    micMuted.addListener(_onMuteTapped);
  }

  final CallTokenApi _tokens;
  final CallLanguage Function() _language;

  /// Owned: disposed with the sitting.
  final CallRoom _room;
  final RoomFeedFor _feedFor;
  final Duration idleCheckEvery;

  /// How long the room may stay without the agent's first `session` event before the sitting
  /// gives up and says so. Without it the counter said "Getting the agent ready…" forever when
  /// no worker took the dispatch (phone run, 4 Dec).
  final Duration agentWait;

  /// What the counter screen draws. Owned: disposed with the sitting.
  final CallController calls;

  /// The orb's local mute (R7), kept in step with the room's.
  final micMuted = ValueNotifier(false);

  SittingPhase _phase = SittingPhase.idle;
  SittingPhase get phase => _phase;

  /// Why the sitting couldn't start ([SittingPhase.failed]).
  String? _problem;
  String? get problem => _problem;

  /// Why the last sitting ended without the user leaving, shown once.
  final notices = StreamController<String>.broadcast();

  RoomFeed? _feed;
  LiveEventSource? _source;
  StreamSubscription<Object?>? _feedSub;
  Timer? _idleTimer;
  Timer? _agentTimer;
  int _attempt = 0;
  bool _disposed = false;

  CallRoom get room => _room;

  /// The mic tap when not in a sitting, and Retry.
  Future<void> start() async {
    if (_disposed ||
        _phase == SittingPhase.starting ||
        _phase == SittingPhase.live) {
      return;
    }
    final attempt = ++_attempt;
    calls.left();
    _problem = null;
    _setPhase(SittingPhase.starting);

    // The mic first: a "no" shouldn't cost a call token.
    if (!await _room.askForMic()) {
      if (attempt == _attempt) await _afterRoom();
      return;
    }
    if (attempt != _attempt) return;

    final CallToken token;
    try {
      token = await _tokens.token(_language());
    } on AccountApiException catch (e) {
      if (attempt == _attempt) _fail(tokenProblem(e.code));
      return;
    } on Object {
      if (attempt == _attempt) _fail(tokenProblem(''));
      return;
    }
    if (attempt != _attempt) return;

    await _room.join(
      url: token.url,
      token: token.token,
      askMic: false,
      beforeConnect: _listen,
    );
    if (attempt != _attempt) return;
    await _afterRoom();
  }

  /// Where the sitting goes from the room's state after the mic prompt or the join.
  Future<void> _afterRoom() async {
    switch (_room.state.phase) {
      case RoomPhase.connected:
        micMuted.value = _room.state.muted;
        calls.joined();
        _idleTimer = Timer.periodic(idleCheckEvery, (_) => _checkIdle());
        _agentTimer = Timer(agentWait, _checkAgent);
        _setPhase(SittingPhase.live);
      case RoomPhase.micDenied:
        await _closeEvents();
        _setPhase(SittingPhase.micDenied);
      case RoomPhase.micBlocked:
        await _closeEvents();
        _setPhase(SittingPhase.micBlocked);
      case RoomPhase.failed:
        await _closeEvents();
        _fail(roomProblem(_room.state.error));
      default:
        await _closeEvents();
        _setPhase(SittingPhase.idle);
    }
  }

  /// Leaves the room, if in one, and clears the screen (R6: an unsaved draft is dropped).
  Future<void> leave([LeaveReason? reason]) =>
      _leaving ??= _leave(reason).whenComplete(() => _leaving = null);

  Future<void>? _leaving;

  Future<void> _leave(LeaveReason? reason) async {
    _attempt++;
    final wasIn = _phase == SittingPhase.live;
    _idleTimer?.cancel();
    _idleTimer = null;
    _agentTimer?.cancel();
    _agentTimer = null;
    await _room.leave();
    await _closeEvents();
    if (_disposed) return;
    calls.left();
    micMuted.value = false;
    _setPhase(SittingPhase.idle);
    if (wasIn && reason != null) {
      final text = leaveNotice(reason);
      if (text != null) notices.add(text);
    }
  }

  /// The app's lifecycle: going to the background leaves (R6).
  void onLifecycle(AppLifecycleState state) {
    final reason = LeaveRule.forLifecycle(state);
    if (reason == null) return;
    if (_phase == SittingPhase.live || _phase == SittingPhase.starting) {
      unawaited(leave(reason));
    }
  }

  Future<bool> openMicSettings() => _room.openMicSettings();

  void _listen(RoomLink link) {
    final feed = _feedFor(link);
    final source = LiveEventSource(feed);
    _feed = feed;
    _source = source;
    _feedSub = feedController(source, calls);
    unawaited(source.start());
  }

  Future<void> _closeEvents() async {
    final sub = _feedSub, source = _source, feed = _feed;
    _feedSub = null;
    _source = null;
    _feed = null;
    await sub?.cancel();
    await source?.dispose();
    await feed?.dispose();
  }

  void _checkIdle() {
    if (calls.checkIdle() != null) {
      unawaited(leave(LeaveReason.idle));
    }
  }

  void _checkAgent() {
    _agentTimer = null;
    if (_phase == SittingPhase.live &&
        calls.state.status == SessionStatus.notJoined) {
      unawaited(_endWith(noAgentNotice));
    }
  }

  void _onRoom() {
    if (_phase != SittingPhase.live) return;
    final s = _room.state;
    switch (s.phase) {
      case RoomPhase.reconnecting:
        calls.setLinkDown(true);
      case RoomPhase.connected:
        calls.setLinkDown(false);
      case RoomPhase.dropped:
        unawaited(_endWith(dropNotice(s.drop)));
        return;
      default:
        break;
    }
    if (s.inRoom && micMuted.value != s.muted) micMuted.value = s.muted;
  }

  void _onCalls() {
    if (_phase == SittingPhase.live &&
        calls.state.status == SessionStatus.ended) {
      unawaited(
        _endWith('The agent ended the session. Tap the mic to start again.'),
      );
    }
  }

  void _onMuteTapped() {
    if (_phase != SittingPhase.live) return;
    if (_room.state.muted != micMuted.value) {
      unawaited(_room.setMuted(micMuted.value));
    }
  }

  Future<void> _endWith(String notice) async {
    if (_leaving != null) return;
    await leave();
    if (!_disposed) notices.add(notice);
  }

  void _fail(String problem) {
    _problem = problem;
    _setPhase(SittingPhase.failed);
  }

  void _setPhase(SittingPhase next) {
    if (_disposed) return;
    _phase = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _attempt++;
    _idleTimer?.cancel();
    _agentTimer?.cancel();
    _room.removeListener(_onRoom);
    calls.removeListener(_onCalls);
    unawaited(_closeEvents());
    _room.dispose();
    calls.dispose();
    unawaited(notices.close());
    micMuted.dispose();
    super.dispose();
  }
}

/// What to say when `POST /livekit/token` fails (contract 3 error codes).
String tokenProblem(String code) => switch (code) {
  'unreachable' => 'Can’t reach the server. Check the internet and try again.',
  'too_many_tries' =>
    'Too many calls started just now. Wait a minute and try again.',
  'unauthenticated' =>
    'You’ve been signed out. Sign in again to start the counter.',
  'not_member' || 'forbidden' =>
    'This account isn’t part of a shop, so it can’t start the counter.',
  _ => 'Couldn’t start the call. Try again.',
};

String roomProblem(String? error) => switch (error) {
  'mic_failed' || 'mic_check_failed' =>
    'The mic didn’t start. Close other apps using it and try again.',
  _ => 'Couldn’t join the call. Check the internet and try again.',
};

/// The agent never joined the room within [LiveSitting.agentWait].
const noAgentNotice =
    'The agent isn’t answering right now. Tap the mic to try again.';

String dropNotice(RoomDrop? drop) => switch (drop) {
  RoomDrop.signedInElsewhere =>
    'This account started the counter on another phone, so this call ended.',
  RoomDrop.serverEnded ||
  RoomDrop.removed => 'The call was closed. Tap the mic to start again.',
  _ => 'The connection was lost. Tap the mic to start again.',
};

String? leaveNotice(LeaveReason reason) => switch (reason) {
  LeaveReason.idle =>
    'Left the call after 2 minutes with no talk. Tap the mic to start again.',
  LeaveReason.background =>
    'Left the call while the app was in the background.',
  LeaveReason.leftScreen => null,
};
