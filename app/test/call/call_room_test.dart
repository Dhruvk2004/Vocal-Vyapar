// CallRoom on a fake room and a fake mic prompt: the join order, the mic answers, the local
// mute (R7), reconnecting, the room closing under us, and leaving at awkward moments.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/call/call_room.dart';
import 'package:vocal_vyapar/call/mic_permission.dart';

class FakeLink implements RoomLink {
  final calls = <String>[];
  final _events = StreamController<RoomLinkEvent>.broadcast(sync: true);

  /// Set to hold connect() open until the test completes it.
  Completer<void>? connectGate;
  Object? connectError;
  Object? micError;
  bool disposed = false;

  void emit(RoomLinkEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  @override
  Stream<RoomLinkEvent> get events => _events.stream;

  @override
  Future<void> connect(String url, String token) async {
    calls.add('connect $url');
    if (connectGate != null) await connectGate!.future;
    if (connectError != null) throw connectError!;
  }

  @override
  Future<void> setMicEnabled(bool enabled) async {
    calls.add('mic $enabled');
    if (micError != null) throw micError!;
  }

  @override
  Future<void> disconnect() async => calls.add('disconnect');

  @override
  Future<void> dispose() async {
    disposed = true;
    await _events.close();
  }
}

class FakeMic implements MicPermission {
  FakeMic(this.answer);

  MicAccess answer;
  Object? error;
  Completer<void>? gate;
  int asked = 0;
  int settingsOpened = 0;

  @override
  Future<MicAccess> request() async {
    asked++;
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
    return answer;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

const url = 'wss://vv.livekit.cloud';
const token = 'jwt';

void main() {
  late List<FakeLink> links;
  late FakeMic mic;
  late CallRoom room;
  late List<RoomPhase> phases;

  FakeLink Function() linkMaker({void Function(FakeLink)? setUp}) => () {
    final l = FakeLink();
    setUp?.call(l);
    links.add(l);
    return l;
  };

  void build({void Function(FakeLink)? setUp}) {
    room = CallRoom(
      newLink: linkMaker(setUp: setUp),
      mic: mic,
    );
    phases = [];
    room.addListener(() => phases.add(room.state.phase));
    addTearDown(room.dispose);
  }

  setUp(() {
    links = [];
    mic = FakeMic(MicAccess.granted);
  });

  group('join', () {
    test('asks for the mic, connects, then turns the mic on', () async {
      build();
      await room.join(url: url, token: token);

      expect(mic.asked, 1);
      expect(links.single.calls, ['connect $url', 'mic true']);
      expect(phases, [
        RoomPhase.checkingMic,
        RoomPhase.connecting,
        RoomPhase.connected,
      ]);
      expect(room.state, const CallRoomState(phase: RoomPhase.connected));
      expect(room.state.micLive, isTrue);
      expect(room.link, same(links.single));
    });

    test('a plain no to the mic stops before any room', () async {
      mic.answer = MicAccess.denied;
      build();
      await room.join(url: url, token: token);

      expect(room.state.phase, RoomPhase.micDenied);
      expect(links, isEmpty);
    });

    test(
      'a remembered no ends in micBlocked, and Settings can be opened',
      () async {
        mic.answer = MicAccess.blocked;
        build();
        await room.join(url: url, token: token);

        expect(room.state.phase, RoomPhase.micBlocked);
        expect(links, isEmpty);
        expect(await room.openMicSettings(), isTrue);
        expect(mic.settingsOpened, 1);
      },
    );

    test('after a no, joining again asks again and can go through', () async {
      mic.answer = MicAccess.denied;
      build();
      await room.join(url: url, token: token);
      mic.answer = MicAccess.granted;
      await room.join(url: url, token: token);

      expect(mic.asked, 2);
      expect(room.state.phase, RoomPhase.connected);
    });

    test('the mic prompt throwing ends in mic_check_failed', () async {
      mic.error = Exception('no activity');
      build();
      await room.join(url: url, token: token);

      expect(
        room.state,
        const CallRoomState(phase: RoomPhase.failed, error: 'mic_check_failed'),
      );
    });

    test(
      'a failed connect ends in connect_failed and closes the link',
      () async {
        build(setUp: (l) => l.connectError = Exception('401'));
        await room.join(url: url, token: token);

        expect(
          room.state,
          const CallRoomState(phase: RoomPhase.failed, error: 'connect_failed'),
        );
        expect(links.single.calls, ['connect $url', 'disconnect']);
        expect(links.single.disposed, isTrue);
        expect(room.link, isNull);
      },
    );

    test(
      'a mic that won\'t start ends in mic_failed and leaves the room',
      () async {
        build(setUp: (l) => l.micError = Exception('busy'));
        await room.join(url: url, token: token);

        expect(room.state.error, 'mic_failed');
        expect(room.state.phase, RoomPhase.failed);
        expect(links.single.calls.last, 'disconnect');
      },
    );

    test('a second join while one is running does nothing', () async {
      build();
      await room.join(url: url, token: token);
      await room.join(url: url, token: token);

      expect(links, hasLength(1));
      expect(mic.asked, 1);
    });

    test(
      'a second join while the first is still connecting does nothing',
      () async {
        final gate = Completer<void>();
        build(setUp: (l) => l.connectGate = gate);
        final first = room.join(url: url, token: token);
        await pumpEventQueue();
        await room.join(url: url, token: token);
        gate.complete();
        await first;

        expect(links, hasLength(1));
        expect(room.state.phase, RoomPhase.connected);
      },
    );

    test('after a failure a new join uses a fresh link (R3)', () async {
      var first = true;
      build(
        setUp: (l) {
          if (first) l.connectError = Exception('down');
          first = false;
        },
      );
      await room.join(url: url, token: token);
      await room.join(url: url, token: token);

      expect(links, hasLength(2));
      expect(room.state.phase, RoomPhase.connected);
    });
  });

  group('local mute (R7)', () {
    test('mutes and unmutes the mic only, staying in the room', () async {
      build();
      await room.join(url: url, token: token);
      await room.toggleMute();

      expect(room.state.muted, isTrue);
      expect(room.state.micLive, isFalse);
      expect(room.state.phase, RoomPhase.connected);

      await room.toggleMute();
      expect(room.state.muted, isFalse);
      expect(links.single.calls, [
        'connect $url',
        'mic true',
        'mic false',
        'mic true',
      ]);
    });

    test('shows the mute at once, before the phone answers', () async {
      build();
      await room.join(url: url, token: token);
      final pending = room.setMuted(true);
      expect(room.state.muted, isTrue);
      await pending;
    });

    test(
      'if the phone refuses, the old value comes back with mic_failed',
      () async {
        build();
        await room.join(url: url, token: token);
        links.single.micError = Exception('refused');
        await room.setMuted(true);

        expect(room.state.muted, isFalse);
        expect(room.state.error, 'mic_failed');
        expect(room.state.phase, RoomPhase.connected);
      },
    );

    test('setting the same value again does not touch the mic', () async {
      build();
      await room.join(url: url, token: token);
      await room.setMuted(false);

      expect(links.single.calls, ['connect $url', 'mic true']);
    });

    test('does nothing outside a room', () async {
      build();
      await room.setMuted(true);

      expect(room.state, const CallRoomState());
    });

    test('muting still works while reconnecting', () async {
      build();
      await room.join(url: url, token: token);
      links.single.emit(const LinkReconnecting());
      await room.setMuted(true);

      expect(room.state.muted, isTrue);
      expect(room.state.phase, RoomPhase.reconnecting);
    });
  });

  group('room events', () {
    test('reconnecting and back keeps the mute', () async {
      build();
      await room.join(url: url, token: token);
      await room.setMuted(true);
      links.single.emit(const LinkReconnecting());

      expect(room.state.phase, RoomPhase.reconnecting);
      expect(room.state.micLive, isFalse);

      links.single.emit(const LinkReconnected());
      expect(room.state.phase, RoomPhase.connected);
      expect(room.state.muted, isTrue);
    });

    test('the room closing under us ends in dropped with the reason', () async {
      build();
      await room.join(url: url, token: token);
      final link = links.single;
      link.emit(const LinkDisconnected(RoomDrop.signedInElsewhere));
      await pumpEventQueue();

      expect(
        room.state,
        const CallRoomState(
          phase: RoomPhase.dropped,
          drop: RoomDrop.signedInElsewhere,
        ),
      );
      expect(link.disposed, isTrue);
      expect(room.link, isNull);
    });

    test(
      'a disconnect while connecting is left to the failed connect',
      () async {
        final gate = Completer<void>();
        build(
          setUp: (l) {
            l.connectGate = gate;
            l.connectError = Exception('closed');
          },
        );
        final joining = room.join(url: url, token: token);
        await pumpEventQueue();
        links.single.emit(const LinkDisconnected(RoomDrop.network));
        expect(room.state.phase, RoomPhase.connecting);
        gate.complete();
        await joining;

        expect(room.state.phase, RoomPhase.failed);
        expect(room.state.error, 'connect_failed');
      },
    );

    test('events from an earlier sitting\'s link are ignored', () async {
      build();
      await room.join(url: url, token: token);
      final old = links.single;
      await room.leave();
      await room.join(url: url, token: token);
      old.emit(const LinkReconnecting());
      old.emit(const LinkDisconnected(RoomDrop.network));

      expect(room.state, const CallRoomState(phase: RoomPhase.connected));
    });
  });

  group('leave', () {
    test('disconnects, disposes and goes back to idle', () async {
      build();
      await room.join(url: url, token: token);
      await room.setMuted(true);
      await room.leave();

      expect(room.state, const CallRoomState());
      expect(links.single.calls.last, 'disconnect');
      expect(links.single.disposed, isTrue);
      expect(room.link, isNull);
    });

    test('leaving while the mic prompt is up never joins', () async {
      mic.gate = Completer<void>();
      build();
      final joining = room.join(url: url, token: token);
      await pumpEventQueue();
      await room.leave();
      mic.gate!.complete();
      await joining;

      expect(links, isEmpty);
      expect(room.state, const CallRoomState());
    });

    test(
      'leaving while connecting closes the link and never turns the mic on',
      () async {
        final gate = Completer<void>();
        build(setUp: (l) => l.connectGate = gate);
        final joining = room.join(url: url, token: token);
        await pumpEventQueue();
        await room.leave();
        gate.complete();
        await joining;

        expect(links.single.calls, ['connect $url', 'disconnect']);
        expect(room.state, const CallRoomState());
      },
    );

    test('a new sitting after leaving gets a fresh link (R3)', () async {
      build();
      await room.join(url: url, token: token);
      await room.leave();
      await room.join(url: url, token: token);

      expect(links, hasLength(2));
      expect(links.first.disposed, isTrue);
      expect(room.link, same(links.last));
    });

    test('dispose closes the room', () async {
      final r = CallRoom(newLink: linkMaker(), mic: mic);
      await r.join(url: url, token: token);
      r.dispose();
      await pumpEventQueue();

      expect(links.single.calls.last, 'disconnect');
      expect(links.single.disposed, isTrue);
    });
  });

  test('state helpers', () {
    const s = CallRoomState(phase: RoomPhase.reconnecting, muted: false);
    expect(s.inRoom, isTrue);
    expect(s.micLive, isFalse);
    expect(s.busy, isFalse);
    expect(const CallRoomState(phase: RoomPhase.connecting).busy, isTrue);
    expect(s.toString(), contains('reconnecting'));
  });
}
