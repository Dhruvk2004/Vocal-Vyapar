// The live source on a fake room feed. What gets through: contract-1 messages on `agent-events`
// from an AGENT participant, in order. What doesn't (negative tests): other topics, people, the
// server API, unannounced senders that never turn out to be agents, and anything not contract 1.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/events/agent_event_source.dart';
import 'package:vocal_vyapar/events/live_event_source.dart';
import 'package:vocal_vyapar/events/livekit_room_feed.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/state/call_state.dart';

class FakeFeed implements RoomFeed {
  final _items = StreamController<RoomFeedItem>.broadcast(sync: true);

  @override
  Stream<RoomFeedItem> get items => _items.stream;

  void add(RoomFeedItem item) => _items.add(item);
  Future<void> close() => _items.close();

  @override
  Future<void> dispose() => close();
}

/// The raw lines of a bundled recording, as the worker would send them.
List<String> recordingLines(String name) => File(
  'assets/replays/$name.jsonl',
).readAsLinesSync().where((l) => l.trim().isNotEmpty).toList();

RoomData message(
  String line, {
  String? topic = agentEventsTopic,
  SenderKind sender = SenderKind.agent,
  String identity = 'agent-vv',
}) => RoomData(
  topic: topic,
  payload: utf8.encode(line),
  senderIdentity: identity,
  sender: sender,
);

void main() {
  late List<String> sale;
  late FakeFeed feed;
  late LiveEventSource source;
  late List<AgentEvent> got;
  late List<DropReason> drops;

  setUp(() {
    sale = recordingLines('sample_sale');
    feed = FakeFeed();
    drops = [];
    source = LiveEventSource(feed, onDrop: drops.add);
    got = [];
    source.events.listen(got.add);
    addTearDown(source.dispose);
  });

  test('agent messages on agent-events come through in order', () async {
    unawaited(source.start());
    for (final l in sale.take(5)) {
      feed.add(message(l));
    }
    await pumpEventQueue();

    expect(got.map((e) => e.seq), [1, 2, 3, 4, 5]);
    expect(source.dropped, isEmpty);
  });

  test('nothing is read before start or after stop', () async {
    feed.add(message(sale[0]));
    unawaited(source.start());
    feed.add(message(sale[1]));
    await source.stop();
    feed.add(message(sale[2]));
    await pumpEventQueue();

    expect(got.map((e) => e.seq), [2]);
  });

  group('dropped, never shown', () {
    test('another topic, or none', () async {
      unawaited(source.start());
      feed.add(message(sale[0], topic: 'chat'));
      feed.add(message(sale[0], topic: null));
      await pumpEventQueue();

      expect(got, isEmpty);
      expect(source.dropped, {DropReason.topic: 2});
    });

    test('a person in the room, even on agent-events', () async {
      unawaited(source.start());
      feed.add(message(sale[0], sender: SenderKind.other, identity: 'u-7'));
      await pumpEventQueue();

      expect(got, isEmpty);
      expect(drops, [DropReason.sender]);
    });

    test('the server API or a hidden participant (no identity)', () async {
      unawaited(source.start());
      feed.add(message(sale[0], sender: SenderKind.notYetKnown, identity: ''));
      await pumpEventQueue();

      expect(got, isEmpty);
      expect(source.dropped, {DropReason.sender: 1});
    });

    test('not JSON, wrong version, unknown type, missing fields', () async {
      unawaited(source.start());
      final good = jsonDecode(sale[0]) as Map<String, dynamic>;
      feed.add(message('not json'));
      feed.add(message(jsonEncode({...good, 'v': 2})));
      feed.add(message(jsonEncode({...good, 'type': 'ad'})));
      feed.add(message(jsonEncode({...good}..remove('seq'))));
      feed.add(message('[1, 2]'));
      feed.add(
        RoomData(
          topic: agentEventsTopic,
          payload: const [0xff, 0xfe],
          senderIdentity: 'agent-vv',
          sender: SenderKind.agent,
        ),
      );
      await pumpEventQueue();

      expect(got, isEmpty);
      expect(source.dropped, {DropReason.payload: 6});
    });
  });

  group('a sender LiveKit has not announced yet', () {
    test(
      'is held, then let through in order once announced as an agent',
      () async {
        unawaited(source.start());
        feed.add(message(sale[0], sender: SenderKind.notYetKnown));
        feed.add(message(sale[1], sender: SenderKind.notYetKnown));
        expect(got, isEmpty);

        feed.add(const SenderAnnounced('agent-vv', isAgent: true));
        feed.add(message(sale[2]));
        await pumpEventQueue();

        expect(got.map((e) => e.seq), [1, 2, 3]);
        expect(source.dropped, isEmpty);
      },
    );

    test('is dropped when announced as a person', () async {
      unawaited(source.start());
      feed.add(
        message(sale[0], sender: SenderKind.notYetKnown, identity: 'u-7'),
      );
      feed.add(const SenderAnnounced('u-7', isAgent: false));
      await pumpEventQueue();

      expect(got, isEmpty);
      expect(source.dropped, {DropReason.sender: 1});
    });

    test('someone else being announced does not release it', () async {
      unawaited(source.start());
      feed.add(message(sale[0], sender: SenderKind.notYetKnown));
      feed.add(const SenderAnnounced('agent-other', isAgent: true));
      await pumpEventQueue();

      expect(got, isEmpty);
    });

    test('is dropped if never announced in time', () {
      fakeAsync((time) {
        final s = LiveEventSource(feed, holdFor: const Duration(seconds: 5));
        final out = <AgentEvent>[];
        s.events.listen(out.add);
        s.start();
        feed.add(message(sale[0], sender: SenderKind.notYetKnown));
        feed.add(message(sale[1], sender: SenderKind.notYetKnown));
        time.elapse(const Duration(seconds: 4));
        expect(s.dropped, isEmpty);
        time.elapse(const Duration(seconds: 2));
        expect(s.dropped, {DropReason.unknownSender: 2});

        feed.add(const SenderAnnounced('agent-vv', isAgent: true));
        time.flushMicrotasks();
        expect(out, isEmpty);
        s.dispose();
      });
    });

    test('only maxHeld wait at once', () async {
      final s = LiveEventSource(feed, maxHeld: 2);
      addTearDown(s.dispose);
      unawaited(s.start());
      for (final l in sale.take(3)) {
        feed.add(message(l, sender: SenderKind.notYetKnown));
      }

      expect(s.dropped, {DropReason.unknownSender: 1});
    });

    test('stop forgets held messages', () async {
      unawaited(source.start());
      feed.add(message(sale[0], sender: SenderKind.notYetKnown));
      await source.stop();
      unawaited(source.start());
      feed.add(const SenderAnnounced('agent-vv', isAgent: true));
      await pumpEventQueue();

      expect(got, isEmpty);
    });
  });

  group('running', () {
    test('start twice is one listen', () async {
      final a = source.start();
      final b = source.start();
      feed.add(message(sale[0]));
      await pumpEventQueue();

      expect(identical(a, b), isTrue);
      expect(got, hasLength(1));
    });

    test('start completes on stop, or when the room feed ends', () async {
      var done = false;
      source.start().then((_) => done = true).ignore();
      expect(source.isRunning, isTrue);
      await source.stop();
      await pumpEventQueue();
      expect(done, isTrue);

      done = false;
      source.start().then((_) => done = true).ignore();
      await feed.close();
      await pumpEventQueue();
      expect(done, isTrue);
    });

    test('cannot start after dispose', () async {
      await source.dispose();
      expect(source.start, throwsStateError);
    });
  });

  test(
    'a whole recording through the live source builds the same screen as replay',
    () async {
      final lines = recordingLines('reconnecting');
      final live = CallController();
      final direct = CallController();
      final sub = feedController(source, live);
      addTearDown(sub.cancel);
      unawaited(source.start());
      for (final l in lines) {
        feed.add(message(l));
        direct.apply(
          AgentEvent.fromJson(jsonDecode(l) as Map<String, dynamic>),
        );
      }
      // The worker sending some again (resent after a resume) changes nothing.
      for (final l in lines.take(10)) {
        feed.add(message(l));
      }
      await pumpEventQueue();

      expect(live.state.status, direct.state.status);
      expect(live.state.draft?.total, direct.state.draft?.total);
      expect(live.state.approval?.status, direct.state.approval?.status);
      expect(live.state.lines.length, direct.state.lines.length);
      expect(live.state.tools.length, direct.state.tools.length);
      expect(live.state.status, isNot(SessionStatus.notJoined));
    },
  );

  test('a sender with no participant yet is notYetKnown', () {
    expect(senderKindOf(null), SenderKind.notYetKnown);
  });
}
