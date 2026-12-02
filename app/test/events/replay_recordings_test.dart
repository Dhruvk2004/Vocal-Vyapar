// The bundled recordings: each one loads from the app's assets, drives the screen state to the
// right end, and together they cover every event type and every state the screens must show.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/events/replay_event_source.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/state/call_state.dart';

/// Every state the controller passes through while a recording plays.
List<CallState> statesOf(List<AgentEvent> events) {
  final controller = CallController();
  final states = <CallState>[];
  for (final e in events) {
    controller.apply(e);
    states.add(controller.state);
  }
  return states;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<Replay, List<AgentEvent>> recordings;

  setUpAll(() async {
    recordings = {for (final r in Replay.values) r: await r.load()};
  });

  test(
    'every file in assets/replays is listed in Replay, and the other way round',
    () {
      final files = Directory('assets/replays')
          .listSync()
          .map((f) => f.uri.pathSegments.last)
          .where((n) => n.endsWith('.jsonl'))
          .toSet();
      expect(files, Replay.values.map((r) => '${r.fileName}.jsonl').toSet());
    },
  );

  test('sample_sale is the contract-1 fixture, byte for byte', () {
    expect(
      File('assets/replays/sample_sale.jsonl').readAsStringSync(),
      File(
        '../contracts/fixtures/agent-events.sample.jsonl',
      ).readAsStringSync(),
    );
  });

  test('each recording is one session with seq 1, 2, 3… (none is dropped)', () {
    for (final MapEntry(key: replay, value: events) in recordings.entries) {
      expect(
        events.map((e) => e.sessionId).toSet(),
        hasLength(1),
        reason: replay.name,
      );
      expect(
        events.map((e) => e.seq),
        List.generate(events.length, (i) => i + 1),
        reason: replay.name,
      );
    }
  });

  group('together they cover', () {
    late List<AgentEvent> all;
    setUpAll(() => all = recordings.values.expand((e) => e).toList());

    Set<Object?> field(AgentEventType type, String key) => all
        .where((e) => e.type == type && e.data != null)
        .map((e) => e.data![key])
        .toSet();

    test('all 11 event types', () {
      expect(all.map((e) => e.type).toSet(), AgentEventType.values.toSet());
    });
    test('every session state, tool status and approval status', () {
      expect(field(AgentEventType.session, 'state'), {
        'ready',
        'reconnecting',
        'ended',
      });
      expect(field(AgentEventType.tool, 'status'), {
        'started',
        'finished',
        'failed',
        'cancelled',
      });
      expect(field(AgentEventType.approval, 'status'), {
        'pending',
        'approved',
        'rejected',
        'expired',
      });
    });
    test('sale, payment and restock, in all four languages', () {
      expect(field(AgentEventType.draft, 'intent'), {
        'sale',
        'payment',
        'restock',
      });
      expect(field(AgentEventType.session, 'language'), {
        'hi',
        'ta',
        'te',
        'en',
      });
    });
    test('recoverable and non-recoverable errors', () {
      expect(field(AgentEventType.error, 'recoverable'), {true, false});
    });
  });

  group('end states', () {
    CallState endOf(Replay r) => statesOf(recordings[r]!).last;

    test('undo: the tick is removed and the session ends', () {
      final s = endOf(Replay.undo);
      expect(s.saved, isNull);
      expect(s.undone?.txnId, 'txn-0051');
      expect(s.undone?.total, '30.00');
      expect(s.status, SessionStatus.ended);
    });

    test('rejected: nothing saved, card cleared, result shown', () {
      final s = endOf(Replay.approvalRejected);
      expect(s.approval?.status, 'rejected');
      expect(s.saved, isNull);
      expect(s.draft, isNull);
      expect(s.approvalPending, isFalse);
    });

    test('expired: nothing saved, card cleared, result shown', () {
      final s = endOf(Replay.approvalExpired);
      expect(s.approval?.status, 'expired');
      expect(s.saved, isNull);
      expect(s.draft, isNull);
    });

    test(
      'reconnecting: mic off during it, the held sale comes back, then it is saved',
      () {
        final states = statesOf(recordings[Replay.reconnecting]!);
        final i = states.indexWhere(
          (s) => s.status == SessionStatus.reconnecting,
        );
        expect(i, isNot(-1));
        expect(states[i].micEnabled, isFalse);

        final resynced = states
            .skip(i)
            .firstWhere((s) => s.status == SessionStatus.ready);
        expect(resynced.draft?.status, 'awaiting_approval');
        expect(resynced.approvalPending, isTrue);

        final end = states.last;
        expect(end.saved?.customerBalance, '606.00');
        expect(end.approval?.status, 'approved');
        expect(end.draft, isNull);
      },
    );

    test('new customer: the card is tagged new, then the sale is saved', () {
      final states = statesOf(recordings[Replay.newCustomer]!);
      final tagged = states.where((s) => s.draft?.customerIsNew ?? false);
      expect(tagged, isNotEmpty);
      expect(tagged.first.draft?.customerName, 'Ravi anna');
      expect(tagged.first.draft?.customerDue, '0.00');
      expect(
        states.any((s) => s.tools.any((t) => t.name == 'add_customer')),
        isTrue,
      );
      expect(states.last.saved?.customerBalance, '20.00');
      expect(states.last.language, 'ta');
    });

    test('payment: no items, the new due comes from the server', () {
      final states = statesOf(recordings[Replay.payment]!);
      final card = states.firstWhere((s) => s.draft != null).draft!;
      expect(card.intent, 'payment');
      expect(card.items, isEmpty);
      expect(states.last.saved?.total, '200.00');
      expect(states.last.saved?.customerBalance, '350.00');
    });

    test('restock: no customer, saved without a balance', () {
      final states = statesOf(recordings[Replay.restock]!);
      final card = states.firstWhere((s) => s.draft != null).draft!;
      expect(card.intent, 'restock');
      expect(card.customerName, isNull);
      expect(states.last.saved?.total, '336.00');
      expect(states.last.saved?.customerBalance, isNull);
    });

    test(
      'errors: a warning first, then the error screen and the session ends',
      () {
        final states = statesOf(recordings[Replay.errors]!);
        final warned = states.firstWhere((s) => s.error != null);
        expect(warned.error?.recoverable, isTrue);
        expect(warned.showErrorScreen, isFalse);
        expect(warned.tools.any((t) => t.status == 'failed'), isTrue);

        final end = states.last;
        expect(end.showErrorScreen, isTrue);
        expect(end.error?.code, 'agent_unavailable');
        expect(end.status, SessionStatus.ended);
        expect(end.tools.any((t) => t.status == 'cancelled'), isTrue);
        expect(end.tools.any((t) => t.isRunning), isFalse);
      },
    );

    test('no recording leaves a tool row spinning', () {
      for (final r in Replay.values) {
        expect(
          endOf(r).tools.where((t) => t.isRunning),
          isEmpty,
          reason: r.name,
        );
      }
    });
  });
}
