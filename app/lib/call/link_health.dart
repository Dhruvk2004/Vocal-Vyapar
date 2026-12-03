// Is the call's link up? (owner: Dhruv). LiveKit (livekit_client 2.14) only starts reconnecting
// once its keep-alive times out, which on a phone in airplane mode can be after the network is
// already back: the counter said "Ready, mic on" while nothing could be heard. This adds the
// phone's own network state, so the Reconnecting strip shows the moment the network goes.
import 'dart:async';

import 'call_room.dart';

class LinkHealth {
  LinkHealth(this._emit, {this.settle = const Duration(seconds: 15)});

  final void Function(RoomLinkEvent event) _emit;

  /// How long the strip stays after the network is back when LiveKit doesn't start
  /// reconnecting: about its keep-alive timeout, after which it would have noticed a dead link.
  final Duration settle;

  bool _offline = false;

  /// The strip is up because of the network, and LiveKit hasn't cleared it yet.
  bool _down = false;
  bool _sdkReconnecting = false;
  Timer? _settleTimer;

  /// The phone's network: false when it has none (airplane mode, no signal).
  void network({required bool online}) {
    if (!online) {
      if (_offline) return;
      _offline = true;
      _settleTimer?.cancel();
      if (!_down && !_sdkReconnecting) _emit(const LinkReconnecting());
      _down = true;
      return;
    }
    if (!_offline) return;
    _offline = false;
    // LiveKit reconnecting already: its Reconnected clears the strip.
    if (_sdkReconnecting) return;
    _settleTimer?.cancel();
    _settleTimer = Timer(settle, () {
      if (!_down || _sdkReconnecting || _offline) return;
      _down = false;
      _emit(const LinkReconnected());
    });
  }

  /// LiveKit started reconnecting.
  void sdkReconnecting() {
    _sdkReconnecting = true;
    _settleTimer?.cancel();
    _emit(const LinkReconnecting());
  }

  /// LiveKit is back: the link works, whatever the network said.
  void sdkReconnected() {
    _sdkReconnecting = false;
    _settleTimer?.cancel();
    _down = false;
    _offline = false;
    _emit(const LinkReconnected());
  }

  void dispose() => _settleTimer?.cancel();
}
