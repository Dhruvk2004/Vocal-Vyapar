// LinkHealth on fake time: the phone losing its network shows Reconnecting at once (found on the
// phone: LiveKit said nothing while in airplane mode); back online, LiveKit's own reconnect clears
// it, or the settle time does when LiveKit never noticed.
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/call/call_room.dart';
import 'package:vocal_vyapar/call/link_health.dart';
import 'package:vocal_vyapar/call/mic_permission.dart';

import 'room_fakes.dart';

const settle = Duration(seconds: 15);

void main() {
  late List<String> out;
  late LinkHealth health;

  String name(RoomLinkEvent e) => switch (e) {
    LinkReconnecting() => 'reconnecting',
    LinkReconnected() => 'reconnected',
    LinkDisconnected() => 'disconnected',
  };

  setUp(() {
    out = [];
    health = LinkHealth((e) => out.add(name(e)), settle: settle);
    addTearDown(health.dispose);
  });

  test('network gone: Reconnecting at once, once', () {
    health.network(online: false);
    health.network(online: false);
    expect(out, ['reconnecting']);
  });

  test('online again on its own changes nothing', () {
    health.network(online: true);
    expect(out, isEmpty);
  });

  test('back online, LiveKit reconnects: cleared by LiveKit', () {
    fakeAsync((time) {
      health.network(online: false);
      time.elapse(const Duration(seconds: 5));
      health.network(online: true);
      time.elapse(const Duration(seconds: 3));
      health.sdkReconnecting();
      time.elapse(settle * 2);
      expect(out, ['reconnecting', 'reconnecting'], reason: 'no early clear');

      health.sdkReconnected();
      expect(out.last, 'reconnected');
    });
  });

  test('back online, LiveKit never noticed: cleared after the settle time', () {
    fakeAsync((time) {
      health.network(online: false);
      health.network(online: true);
      time.elapse(settle - const Duration(seconds: 1));
      expect(out, ['reconnecting']);

      time.elapse(const Duration(seconds: 1));
      expect(out, ['reconnecting', 'reconnected']);
      time.elapse(settle * 2);
      expect(out, hasLength(2));
    });
  });

  test('going offline again during the settle time keeps the strip', () {
    fakeAsync((time) {
      health.network(online: false);
      health.network(online: true);
      time.elapse(const Duration(seconds: 10));
      health.network(online: false);
      time.elapse(settle * 2);
      expect(out, ['reconnecting']);

      health.network(online: true);
      time.elapse(settle);
      expect(out, ['reconnecting', 'reconnected']);
    });
  });

  test(
    'LiveKit already reconnecting when the network goes: no second strip',
    () {
      fakeAsync((time) {
        health.sdkReconnecting();
        health.network(online: false);
        health.network(online: true);
        time.elapse(settle * 2);
        expect(out, ['reconnecting'], reason: 'waits for LiveKit');

        health.sdkReconnected();
        expect(out, ['reconnecting', 'reconnected']);
      });
    },
  );

  test('LiveKit alone, network fine: passed straight through', () {
    health.sdkReconnecting();
    health.sdkReconnected();
    expect(out, ['reconnecting', 'reconnected']);
  });

  test('dispose stops a pending clear', () {
    fakeAsync((time) {
      health.network(online: false);
      health.network(online: true);
      health.dispose();
      time.elapse(settle * 2);
      expect(out, ['reconnecting']);
    });
  });

  test('on the room: the strip state follows the network', () async {
    final link = FakeLink();
    final room = CallRoom(newLink: () => link, mic: FakeMic(MicAccess.granted));
    addTearDown(room.dispose);
    await room.join(url: 'wss://vv.livekit.cloud', token: 'jwt');
    final onLink = LinkHealth(link.emit, settle: Duration.zero);
    addTearDown(onLink.dispose);

    onLink.network(online: false);
    expect(room.state.phase, RoomPhase.reconnecting);
    expect(room.state.micLive, isFalse);

    onLink.network(online: true);
    await Future<void>.delayed(Duration.zero);
    expect(room.state.phase, RoomPhase.connected);
  });
}
