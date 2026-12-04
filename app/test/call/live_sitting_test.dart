// LiveSitting on fakes: mic tap → token → room → agent events on the counter screen; what the
// user sees when a step fails; the local mute; reconnecting; and every way a sitting ends (R6).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/call/call_room.dart';
import 'package:vocal_vyapar/call/live_sitting.dart';
import 'package:vocal_vyapar/call/mic_permission.dart';
import 'package:vocal_vyapar/language/call_language.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/state/call_state.dart';
import 'package:vocal_vyapar/state/leave_rule.dart';

import 'room_fakes.dart';

final sale = File(
  'assets/replays/sample_sale.jsonl',
).readAsLinesSync().where((l) => l.trim().isNotEmpty).toList();

/// A copy of [line] with a new seq and, optionally, new data.
String reworked(String line, int seq, {Map<String, dynamic>? data}) {
  final json = jsonDecode(line) as Map<String, dynamic>;
  return jsonEncode({...json, 'seq': seq, 'data': ?data});
}

void main() {
  late FakeTokens tokens;
  late FakeMic mic;
  late List<FakeLink> links;
  late List<FakeFeed> feeds;
  late List<String> log;
  late LiveSitting sitting;
  late List<String> notices;

  LiveSitting build({
    CallController? calls,
    Duration idleCheckEvery = const Duration(seconds: 1),
    Duration agentWait = const Duration(seconds: 20),
    void Function(FakeLink)? linkSetUp,
  }) {
    final s = LiveSitting(
      tokens: tokens,
      language: () => CallLanguage.ta,
      room: CallRoom(
        newLink: () {
          final l = FakeLink();
          linkSetUp?.call(l);
          links.add(l);
          return l;
        },
        mic: mic,
      ),
      feedFor: (link) {
        log.add('feed for link ${links.indexOf(link as FakeLink)}');
        final f = FakeFeed(log);
        feeds.add(f);
        return f;
      },
      calls: calls ?? CallController(),
      idleCheckEvery: idleCheckEvery,
      agentWait: agentWait,
    );
    s.notices.stream.listen(notices.add);
    return s;
  }

  setUp(() {
    tokens = FakeTokens();
    mic = FakeMic(MicAccess.granted);
    links = [];
    feeds = [];
    log = [];
    notices = [];
    sitting = build();
    addTearDown(sitting.dispose);
  });

  Future<void> goLive() async {
    await sitting.start();
    feeds.last.send(sale[0]); // session: ready
    await pumpEventQueue();
  }

  group('start', () {
    test(
      'mic, then a token in the picked language, then the room, listening before it connects',
      () async {
        await sitting.start();

        expect(tokens.asked, [CallLanguage.ta]);
        expect(mic.asked, 1, reason: 'asked once, not again at the join');
        expect(sitting.phase, SittingPhase.live);
        expect(log.first, 'feed for link 0');
        expect(links.single.calls, [
          'connect wss://vv.livekit.cloud',
          'mic true',
        ]);
      },
    );

    test('no token is asked for until the mic is answered', () async {
      mic.gate = Completer<void>();
      final starting = sitting.start();
      await pumpEventQueue();
      expect(mic.asked, 1);
      expect(tokens.asked, isEmpty);

      mic.gate!.complete();
      await starting;
      expect(tokens.asked, hasLength(1));
      expect(sitting.phase, SittingPhase.live);
    });

    test('the agent\'s events reach the counter screen', () async {
      await goLive();

      expect(sitting.calls.state.liveStatus, SessionStatus.ready);
      expect(sitting.calls.state.role, isNotNull);
    });

    test('starting twice while starting or live does nothing', () async {
      final a = sitting.start();
      final b = sitting.start();
      await Future.wait([a, b]);
      await sitting.start();

      expect(tokens.asked, hasLength(1));
      expect(links, hasLength(1));
    });

    test('the screen is cleared at the start of a sitting', () async {
      await goLive();
      await sitting.leave();
      expect(sitting.calls.state.status, SessionStatus.notJoined);
    });
  });

  group('when it can\'t start', () {
    for (final (code, words) in [
      ('unreachable', 'Can’t reach the server'),
      ('too_many_tries', 'Too many calls'),
      ('unauthenticated', 'signed out'),
      ('not_member', 'isn’t part of a shop'),
      ('server_error', 'Couldn’t start the call'),
    ]) {
      test('token $code says so, with no room', () async {
        tokens.error = AccountApiException(0, code);
        await sitting.start();

        expect(sitting.phase, SittingPhase.failed);
        expect(sitting.problem, contains(words));
        expect(links, isEmpty);
      });
    }

    test('a bad token answer is a plain failure', () async {
      tokens.error = const FormatException('url must be wss');
      await sitting.start();

      expect(sitting.problem, 'Couldn’t start the call. Try again.');
    });

    test('Retry after a failure starts again', () async {
      tokens.error = const AccountApiException.unreachable();
      await sitting.start();
      tokens.error = null;
      await sitting.start();

      expect(sitting.phase, SittingPhase.live);
      expect(sitting.problem, isNull);
    });

    test('mic said no: the mic panel, no token, no room', () async {
      mic.answer = MicAccess.denied;
      await sitting.start();
      expect(sitting.phase, SittingPhase.micDenied);
      expect(tokens.asked, isEmpty);
      expect(links, isEmpty);
      expect(feeds, isEmpty);

      mic.answer = MicAccess.blocked;
      await sitting.start();
      expect(sitting.phase, SittingPhase.micBlocked);
      expect(tokens.asked, isEmpty);
      expect(await sitting.openMicSettings(), isTrue);
    });

    test('the mic prompt failing says so, with no token', () async {
      mic.error = Exception('no activity');
      await sitting.start();

      expect(sitting.phase, SittingPhase.failed);
      expect(sitting.problem, contains('mic'));
      expect(tokens.asked, isEmpty);
    });

    test('the room not connecting closes the event feed', () async {
      final s = build(linkSetUp: (l) => l.connectError = Exception('401'));
      addTearDown(s.dispose);
      await s.start();

      expect(s.phase, SittingPhase.failed);
      expect(s.problem, contains('Couldn’t join the call'));
      expect(feeds.last.disposed, isTrue);
    });
  });

  group('in the call', () {
    test('the orb\'s mute turns the room\'s mic off and on (R7)', () async {
      await goLive();
      sitting.micMuted.value = true;
      await pumpEventQueue();
      sitting.micMuted.value = false;
      await pumpEventQueue();

      expect(links.single.calls.skip(2), ['mic false', 'mic true']);
      expect(sitting.room.state.muted, isFalse);
    });

    test('if the phone refuses the mute, the orb goes back', () async {
      await goLive();
      links.single.micError = Exception('refused');
      sitting.micMuted.value = true;
      await pumpEventQueue();

      expect(sitting.micMuted.value, isFalse);
    });

    test('the link dropping shows Reconnecting; back, it goes', () async {
      await goLive();
      links.single.emit(const LinkReconnecting());
      expect(sitting.calls.state.liveStatus, SessionStatus.reconnecting);
      expect(sitting.calls.state.micEnabled, isFalse);

      links.single.emit(const LinkReconnected());
      expect(sitting.calls.state.liveStatus, SessionStatus.ready);
    });
  });

  group('ending (R6)', () {
    test('the room closing under us: idle, cleared, told why', () async {
      await goLive();
      links.single.emit(const LinkDisconnected(RoomDrop.signedInElsewhere));
      await pumpEventQueue();

      expect(sitting.phase, SittingPhase.idle);
      expect(sitting.calls.state.status, SessionStatus.notJoined);
      expect(feeds.single.disposed, isTrue);
      expect(notices.single, contains('another phone'));
    });

    test('the worker ending the session leaves the room', () async {
      await goLive();
      final ended = reworked(
        sale[0],
        200,
        data: {'state': 'ended', 'role': 'helper', 'language': 'hi'},
      );
      feeds.single.send(ended);
      feeds.single.send(reworked(ended, 201));
      await pumpEventQueue();

      expect(sitting.phase, SittingPhase.idle);
      expect(links.single.calls.last, 'disconnect');
      expect(notices, [
        'The agent ended the session. Tap the mic to start again.',
      ]);
    });

    test(
      'going to the background leaves; the notification shade does not',
      () async {
        await goLive();
        sitting.onLifecycle(AppLifecycleState.inactive);
        await pumpEventQueue();
        expect(sitting.phase, SittingPhase.live);

        sitting.onLifecycle(AppLifecycleState.paused);
        await pumpEventQueue();
        expect(sitting.phase, SittingPhase.idle);
        expect(notices.single, contains('background'));
      },
    );

    test(
      'going to the background while the token is on its way never joins',
      () async {
        tokens.gate = Completer<void>();
        final starting = sitting.start();
        sitting.onLifecycle(AppLifecycleState.hidden);
        tokens.gate!.complete();
        await starting;
        await pumpEventQueue();

        expect(links, isEmpty);
        expect(sitting.phase, SittingPhase.idle);
      },
    );

    test(
      'going to the background while the mic prompt is up never fetches a token',
      () async {
        mic.gate = Completer<void>();
        final starting = sitting.start();
        sitting.onLifecycle(AppLifecycleState.paused);
        mic.gate!.complete();
        await starting;
        await pumpEventQueue();

        expect(tokens.asked, isEmpty);
        expect(links, isEmpty);
        expect(sitting.phase, SittingPhase.idle);
      },
    );

    test('no agent in the room within the wait: leaves and says so', () async {
      final s = build(agentWait: const Duration(milliseconds: 100));
      addTearDown(s.dispose);
      await s.start();
      expect(s.phase, SittingPhase.live);
      expect(s.calls.state.status, SessionStatus.notJoined);

      await Future<void>.delayed(const Duration(milliseconds: 200));
      await pumpEventQueue();
      expect(s.phase, SittingPhase.idle);
      expect(links.last.calls.last, 'disconnect');
      expect(notices, [noAgentNotice]);
    });

    test('the agent joining in time keeps the sitting', () async {
      final s = build(agentWait: const Duration(milliseconds: 100));
      addTearDown(s.dispose);
      await s.start();
      feeds.last.send(sale[0]); // session: ready
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await pumpEventQueue();
      expect(s.phase, SittingPhase.live);
      expect(notices, isEmpty);
    });

    test('leaving before the wait ends: no notice later', () async {
      final s = build(agentWait: const Duration(milliseconds: 100));
      addTearDown(s.dispose);
      await s.start();
      await s.leave(LeaveReason.leftScreen);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await pumpEventQueue();
      expect(notices, isEmpty);
    });

    test('leaving the screen says nothing', () async {
      await goLive();
      await sitting.leave(LeaveReason.leftScreen);
      expect(notices, isEmpty);
      expect(links.single.disposed, isTrue);
    });

    test(
      'the next mic tap starts a fresh sitting in a new room (R3)',
      () async {
        await goLive();
        await sitting.leave();
        await sitting.start();

        expect(links, hasLength(2));
        expect(tokens.asked, hasLength(2));
        expect(sitting.phase, SittingPhase.live);
      },
    );

    test(
      'no turn for the idle limit leaves; a pending approval pauses it',
      () async {
        // The real rule is 2 minutes; the same rule with a short limit, on real time.
        const limit = Duration(milliseconds: 300);
        Future<void> wait(int ms) => Future.delayed(Duration(milliseconds: ms));
        final s = build(
          calls: CallController(leaveRule: LeaveRule(idleLimit: limit)),
          idleCheckEvery: const Duration(milliseconds: 20),
        );
        addTearDown(s.dispose);
        await s.start();
        feeds.last.send(sale[0]);

        final approval = sale.firstWhere(
          (l) => l.contains('"type": "approval"'),
        );
        final answered = sale.lastWhere(
          (l) => l.contains('"type": "approval"'),
        );
        await wait(150);
        feeds.last.send(reworked(approval, 50));
        await wait(500);
        expect(s.phase, SittingPhase.live, reason: 'paused while pending');

        feeds.last.send(reworked(answered, 51));
        await wait(150);
        expect(
          s.phase,
          SittingPhase.live,
          reason: 'count restarts on the answer',
        );
        await wait(350);
        expect(s.phase, SittingPhase.idle);
        expect(notices.last, contains('no talk'));
      },
    );
  });

  test('dispose closes the room and the feed', () async {
    final s = build();
    await s.start();
    s.dispose();
    await pumpEventQueue();

    expect(links.last.disposed, isTrue);
    expect(feeds.last.disposed, isTrue);
  });

  test('every leave reason and drop has words', () {
    expect(leaveNotice(LeaveReason.leftScreen), isNull);
    expect(leaveNotice(LeaveReason.idle), isNotNull);
    for (final d in [...RoomDrop.values, null]) {
      expect(dropNotice(d), isNotEmpty);
    }
    expect(roomProblem('mic_failed'), contains('mic'));
    expect(roomProblem(null), contains('join'));
  });
}
