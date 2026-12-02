// The reducer against contract 1, section 3: one group per event type, plus the full sample sale.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';
import 'package:vocal_vyapar/state/call_reducer.dart';
import 'package:vocal_vyapar/state/call_state.dart';

int _seq = 0;

AgentEvent ev(
  String type,
  Map<String, dynamic>? data, {
  String turn = 't-1',
  String session = 's-1',
}) => AgentEvent.fromJson({
  'v': 1,
  'type': type,
  'seq': ++_seq,
  'ts': '2026-12-02T10:00:00.000Z',
  'session_id': session,
  'turn_id': type == 'session' ? null : turn,
  'data': data,
});

CallState run(List<AgentEvent> events, [CallState start = const CallState()]) =>
    events.fold(start, reduceCallState);

Map<String, dynamic> draft({
  String id = 'd-1',
  String status = 'filling',
  List<Map<String, dynamic>>? items,
  String? total,
  Map<String, dynamic>? customer,
}) => {
  'draft_id': id,
  'intent': 'sale',
  'customer':
      customer ??
      {
        'id': 'c-1',
        'name': 'Meena didi',
        'due': '550.00',
        'credit_limit': '600.00',
      },
  'items':
      items ??
      [
        {
          'product_id': 'p-1',
          'name': 'Parle-G',
          'qty': 5,
          'unit_price': '10.00',
          'line_total': '50.00',
        },
      ],
  'total': total,
  'payment': 'credit',
  'missing': <String>[],
  'status': status,
};

final ready = ev('session', {
  'state': 'ready',
  'role': 'helper',
  'language': 'hi',
});

void main() {
  group('session', () {
    test(
      'ready enables the mic and keeps role and language from the worker',
      () {
        final s = run([ready]);
        expect(s.status, SessionStatus.ready);
        expect(s.micEnabled, isTrue);
        expect(s.role, 'helper');
        expect(s.language, 'hi');
        expect(s.sessionId, 's-1');
      },
    );

    test('reconnecting disables the mic, ended goes back to start', () {
      final reconnecting = run([
        ready,
        ev('session', {
          'state': 'reconnecting',
          'role': 'helper',
          'language': 'hi',
        }),
      ]);
      expect(reconnecting.status, SessionStatus.reconnecting);
      expect(reconnecting.micEnabled, isFalse);
      final ended = run([
        ready,
        ev('session', {'state': 'ended', 'role': 'helper', 'language': 'hi'}),
      ]);
      expect(ended.status, SessionStatus.ended);
    });

    test(
      'a new session id starts a clean screen; the same id (GoAway resume) keeps it',
      () {
        final before = run([ready, ev('draft', draft())]);
        final resumed = run([
          ev('session', {'state': 'ready', 'role': 'helper', 'language': 'hi'}),
        ], before);
        expect(resumed.draft, isNotNull);
        final restarted = run([
          ev('session', {
            'state': 'ready',
            'role': 'helper',
            'language': 'hi',
          }, session: 's-2'),
        ], before);
        expect(restarted.sessionId, 's-2');
        expect(restarted.draft, isNull);
      },
    );
  });

  group('transcript', () {
    test('a non-final line is replaced by the next one, then by the final', () {
      final s = run([
        ready,
        ev('transcript', {'speaker': 'user', 'text': 'Meena', 'final': false}),
        ev('transcript', {
          'speaker': 'user',
          'text': 'Meena didi, 2',
          'final': false,
        }),
        ev('transcript', {
          'speaker': 'user',
          'text': 'Meena didi, 2 water bottle',
          'final': true,
        }),
      ]);
      expect(s.lines.map((l) => l.text), ['Meena didi, 2 water bottle']);
      expect(s.lines.single.isFinal, isTrue);
    });

    test(
      'other speaker or other turn is a new line; a final line is never replaced',
      () {
        final s = run([
          ready,
          ev('transcript', {'speaker': 'user', 'text': 'haan', 'final': true}),
          ev('transcript', {
            'speaker': 'agent',
            'text': 'Kitne?',
            'final': false,
          }),
          ev('transcript', {
            'speaker': 'user',
            'text': 'paanch',
            'final': false,
          }, turn: 't-2'),
          ev('transcript', {'speaker': 'user', 'text': 'aur', 'final': true}),
        ]);
        expect(s.lines.map((l) => l.text), ['haan', 'Kitne?', 'paanch', 'aur']);
      },
    );

    test('Devanagari, Tamil and Telugu text is kept exactly', () {
      const text = 'मीना दीदी, இரண்டு, రెండు bottle';
      final s = run([
        ready,
        ev('transcript', {'speaker': 'user', 'text': text, 'final': true}),
      ]);
      expect(s.lines.single.text, text);
    });
  });

  group('turn', () {
    test('phases drive the orb', () {
      expect(
        run([
          ready,
          ev('turn', {'phase': 'user_started'}),
        ]).orb,
        OrbState.listening,
      );
      expect(
        run([
          ready,
          ev('turn', {'phase': 'user_ended'}),
        ]).orb,
        OrbState.thinking,
      );
      expect(
        run([
          ready,
          ev('turn', {'phase': 'agent_started', 'latency_ms': 900}),
        ]).orb,
        OrbState.speaking,
      );
      expect(
        run([
          ready,
          ev('turn', {'phase': 'agent_ended'}),
        ]).orb,
        OrbState.idle,
      );
    });

    test('latency_ms becomes the reply time and is kept per turn', () {
      final s = run([
        ready,
        ev('turn', {'phase': 'agent_started', 'latency_ms': 900}),
        ev('turn', {'phase': 'agent_ended'}),
        ev('turn', {'phase': 'agent_started', 'latency_ms': 1200}, turn: 't-2'),
      ]);
      expect(s.lastLatencyMs, 1200);
      expect(s.latencies, [900, 1200]);
    });
  });

  group('tool', () {
    test(
      'started adds a row; finished updates the same row with ms and summary',
      () {
        final s = run([
          ready,
          ev('tool', {
            'call_id': 'c1',
            'name': 'lookup_customer',
            'status': 'started',
            'args': {'name': 'Meena'},
          }),
          ev('tool', {
            'call_id': 'c2',
            'name': 'calculate_total',
            'status': 'started',
          }),
          ev('tool', {
            'call_id': 'c1',
            'name': 'lookup_customer',
            'status': 'finished',
            'result_summary': '1 match',
            'ms': 182,
          }),
        ]);
        expect(s.tools.length, 2);
        expect(s.tools.first.status, 'finished');
        expect(s.tools.first.ms, 182);
        expect(s.tools.first.resultSummary, '1 match');
        expect(s.tools.last.isRunning, isTrue);
      },
    );

    test('failed and cancelled rows keep the error', () {
      final s = run([
        ready,
        ev('tool', {'call_id': 'c1', 'name': 'commit', 'status': 'started'}),
        ev('tool', {'call_id': 'c1', 'name': 'commit', 'status': 'cancelled'}),
        ev('tool', {
          'call_id': 'c2',
          'name': 'check_rules',
          'status': 'failed',
          'error': 'timeout',
        }),
      ]);
      expect(s.tools.map((t) => t.status), ['cancelled', 'failed']);
      expect(s.tools.last.error, 'timeout');
    });
  });

  group('draft', () {
    test('a snapshot replaces the card whole, never merges', () {
      final s = run([
        ready,
        ev(
          'draft',
          draft(
            items: [
              {
                'product_id': 'p-1',
                'name': 'Parle-G',
                'qty': 5,
                'unit_price': '10.00',
                'line_total': '50.00',
              },
              {
                'product_id': 'p-2',
                'name': 'Water bottle',
                'qty': 2,
                'unit_price': '20.00',
                'line_total': '40.00',
              },
            ],
          ),
        ),
        ev(
          'draft',
          draft(
            items: [
              {
                'product_id': 'p-2',
                'name': 'Water bottle',
                'qty': 3,
                'unit_price': '20.00',
                'line_total': '60.00',
              },
            ],
          ),
        ),
      ]);
      expect(s.draft!.items.map((i) => i.name), ['Water bottle']);
      expect(s.draft!.items.single.qty, 3);
    });

    test('null clears the card', () {
      expect(
        run([ready, ev('draft', draft()), ev('draft', null)]).draft,
        isNull,
      );
    });

    test(
      'money, due, limit and the new-customer flag stay exactly as sent',
      () {
        final s = run([
          ready,
          ev(
            'draft',
            draft(
              total: '90.00',
              customer: {
                'id': 'c-9',
                'name': 'Raju',
                'due': '0.00',
                'credit_limit': '500.00',
                'is_new': true,
              },
            ),
          ),
        ]);
        expect(s.draft!.total, '90.00');
        expect(s.draft!.customerDue, '0.00');
        expect(s.draft!.customerCreditLimit, '500.00');
        expect(s.draft!.customerIsNew, isTrue);
        expect(s.draft!.items.single.lineTotal, '50.00');
      },
    );

    test('hasOpenDraft is false for saved or discarded snapshots', () {
      expect(run([ready, ev('draft', draft())]).hasOpenDraft, isTrue);
      expect(
        run([ready, ev('draft', draft(status: 'saved'))]).hasOpenDraft,
        isFalse,
      );
      expect(
        run([ready, ev('draft', draft(status: 'discarded'))]).hasOpenDraft,
        isFalse,
      );
    });
  });

  group('readback', () {
    final rb = ev('readback', {
      'draft_id': 'd-1',
      'text': '₹90 udhaar, theek hai?',
      'total': '90.00',
      'payment': 'credit',
    });

    test('sets the confirm state', () {
      final s = run([
        ready,
        ev('draft', draft(status: 'ready_for_readback', total: '90.00')),
        rb,
      ]);
      expect(s.readback!.total, '90.00');
      expect(s.readback!.text, '₹90 udhaar, theek hai?');
    });

    test('a correction (draft back to filling) or a cleared draft ends it', () {
      final corrected = run([
        ready,
        ev('draft', draft(status: 'ready_for_readback')),
        rb,
        ev('draft', draft()),
      ]);
      expect(corrected.readback, isNull);
      final cleared = run([
        ready,
        ev('draft', draft(status: 'ready_for_readback')),
        rb,
        ev('draft', null),
      ]);
      expect(cleared.readback, isNull);
    });

    test('the same draft re-sent as ready_for_readback (resync) keeps it', () {
      final s = run([
        ready,
        rb,
        ev('draft', draft(status: 'ready_for_readback')),
      ]);
      expect(s.readback, isNotNull);
    });
  });

  group('saved', () {
    test(
      'shows the tick with the balance and warnings, ends the read-back',
      () {
        final s = run([
          ready,
          ev('readback', {
            'draft_id': 'd-1',
            'text': 'theek hai?',
            'total': '90.00',
            'payment': 'credit',
          }),
          ev('saved', {
            'draft_id': 'd-1',
            'txn_id': 'txn-1',
            'total': '90.00',
            'payment': 'credit',
            'customer_balance': '640.00',
            'warnings': ['Parle-G low stock: 4 left'],
          }),
        ]);
        expect(s.saved!.txnId, 'txn-1');
        expect(s.saved!.customerBalance, '640.00');
        expect(s.saved!.warnings, ['Parle-G low stock: 4 left']);
        expect(s.readback, isNull);
      },
    );
  });

  group('approval', () {
    Map<String, dynamic> a(String status) => {
      'approval_id': 'a-1',
      'draft_id': 'd-1',
      'status': status,
      'reason': 'credit_over_limit',
    };

    test('pending shows waiting for owner', () {
      final s = run([ready, ev('approval', a('pending'))]);
      expect(s.approvalPending, isTrue);
      expect(s.approval!.reason, 'credit_over_limit');
    });

    for (final status in ['approved', 'rejected', 'expired']) {
      test('$status ends the wait', () {
        final s = run([
          ready,
          ev('approval', a('pending')),
          ev('approval', a(status)),
        ]);
        expect(s.approvalPending, isFalse);
        expect(s.approval!.status, status);
      });
    }
  });

  group('interrupted', () {
    test('stops speaking at once and marks the last agent line as cut off', () {
      final s = run([
        ready,
        ev('transcript', {
          'speaker': 'agent',
          'text': 'Pehli line',
          'final': true,
        }),
        ev('transcript', {
          'speaker': 'agent',
          'text': '₹90 udhaar, theek',
          'final': false,
        }),
        ev('transcript', {'speaker': 'user', 'text': 'nahi', 'final': false}),
        ev('turn', {'phase': 'agent_started', 'latency_ms': 800}),
        ev('interrupted', {}),
      ]);
      expect(s.orb, OrbState.listening);
      expect(s.lines[1].cutOff, isTrue);
      expect(s.lines[0].cutOff, isFalse);
    });

    test('with no agent line yet, nothing breaks', () {
      expect(run([ready, ev('interrupted', {})]).lines, isEmpty);
    });
  });

  group('undone', () {
    test('removes the tick of the undone entry and shows the toast', () {
      final s = run([
        ready,
        ev('saved', {
          'draft_id': 'd-1',
          'txn_id': 'txn-1',
          'total': '50.00',
          'payment': 'cash',
          'warnings': <String>[],
        }),
        ev('undone', {'txn_id': 'txn-1', 'total': '50.00'}),
      ]);
      expect(s.saved, isNull);
      expect(s.undone!.total, '50.00');
    });

    test('undoing an older entry keeps the current tick', () {
      final s = run([
        ready,
        ev('saved', {
          'draft_id': 'd-2',
          'txn_id': 'txn-2',
          'total': '20.00',
          'payment': 'cash',
          'warnings': <String>[],
        }),
        ev('undone', {'txn_id': 'txn-1', 'total': '50.00'}),
      ]);
      expect(s.saved!.txnId, 'txn-2');
    });
  });

  group('error', () {
    test(
      'recoverable stays inline; not recoverable shows the error screen',
      () {
        final inline = run([
          ready,
          ev('error', {
            'code': 'tool_slow',
            'message': 'Ledger slow',
            'recoverable': true,
          }),
        ]);
        expect(inline.showErrorScreen, isFalse);
        expect(inline.error!.code, 'tool_slow');
        final fatal = run([
          ready,
          ev('error', {
            'code': 'gemini_down',
            'message': 'Agent unavailable',
            'recoverable': false,
          }),
        ]);
        expect(fatal.showErrorScreen, isTrue);
      },
    );
  });

  group('outcome (the card after a sale ends)', () {
    Map<String, dynamic> savedData({String txn = 'txn-1', String id = 'd-1'}) =>
        {
          'draft_id': id,
          'txn_id': txn,
          'total': '50.00',
          'payment': 'credit',
          'customer_balance': '600.00',
          'warnings': <String>[],
        };
    Map<String, dynamic> approvalData(String status, {String id = 'd-1'}) => {
      'approval_id': 'a-1',
      'draft_id': id,
      'status': status,
      'reason': 'credit_over_limit',
    };

    test('saved keeps the bill after the worker clears the draft', () {
      final s = run([
        ready,
        ev('draft', draft(status: 'ready_for_readback', total: '50.00')),
        ev('saved', savedData()),
        ev('draft', null),
      ]);
      final o = s.outcome as SavedOutcome;
      expect(o.saved.txnId, 'txn-1');
      expect(o.bill?.customerName, 'Meena didi');
      expect(o.bill?.items.single.name, 'Parle-G');
      expect(o.approvedByOwner, isFalse);
    });

    test('saved after the owner approved is marked approved', () {
      final s = run([
        ready,
        ev('draft', draft(status: 'awaiting_approval', total: '50.00')),
        ev('approval', approvalData('pending')),
        ev('approval', approvalData('approved')),
        ev('saved', savedData()),
      ]);
      expect((s.outcome as SavedOutcome).approvedByOwner, isTrue);
    });

    for (final status in ['rejected', 'expired']) {
      test('$status is a not-saved outcome with the bill kept', () {
        final s = run([
          ready,
          ev('draft', draft(status: 'awaiting_approval', total: '50.00')),
          ev('approval', approvalData('pending')),
          ev('approval', approvalData(status)),
          ev('draft', null),
        ]);
        final o = s.outcome as NotSavedOutcome;
        expect(o.expired, status == 'expired');
        expect(o.bill?.total, '50.00');
        expect(s.saved, isNull);
      });
    }

    test('pending and approved leave the outcome alone', () {
      final s = run([
        ready,
        ev('draft', draft(status: 'awaiting_approval')),
        ev('approval', approvalData('pending')),
        ev('approval', approvalData('approved')),
      ]);
      expect(s.outcome, isNull);
    });

    test('undoing the saved entry keeps its bill; another entry has none', () {
      final base = [
        ready,
        ev('draft', draft(status: 'ready_for_readback', total: '50.00')),
        ev('saved', savedData()),
        ev('draft', null),
      ];
      final same = run([
        ...base,
        ev('undone', {'txn_id': 'txn-1', 'total': '50.00'}),
      ]);
      final o = same.outcome as UndoneOutcome;
      expect(o.bill?.customerName, 'Meena didi');
      expect(o.undone.total, '50.00');

      final other = run([
        ...base,
        ev('undone', {'txn_id': 'txn-0', 'total': '20.00'}),
      ]);
      expect((other.outcome as UndoneOutcome).bill, isNull);
    });

    test(
      'a new sale clears the outcome; a resent draft of the same sale does not',
      () {
        final saved = run([
          ready,
          ev('draft', draft(status: 'ready_for_readback', total: '50.00')),
          ev('saved', savedData()),
        ]);
        expect(saved.outcome, isNotNull);
        expect(
          run([ev('draft', draft(id: 'd-1', status: 'saved'))], saved).outcome,
          isNotNull,
        );
        expect(run([ev('draft', draft(id: 'd-2'))], saved).outcome, isNull);
        expect(run([ev('draft', null)], saved).outcome, isNotNull);
      },
    );
  });

  test('a recoverable warning clears when the shopkeeper speaks again', () {
    final warned = run([
      ready,
      ev('error', {'code': 'slow', 'message': 'Slow', 'recoverable': true}),
    ]);
    expect(warned.error, isNotNull);
    expect(
      run([
        ev('turn', {'phase': 'agent_started'}),
      ], warned).error,
      isNotNull,
    );
    expect(
      run([
        ev('turn', {'phase': 'user_started'}),
      ], warned).error,
      isNull,
    );

    final fatal = run([
      ready,
      ev('error', {'code': 'down', 'message': 'Down', 'recoverable': false}),
      ev('turn', {'phase': 'user_started'}),
    ]);
    expect(fatal.showErrorScreen, isTrue);
  });

  test(
    'the sample sale ends saved, approved, with the card cleared and every reply time kept',
    () {
      final events = File('../contracts/fixtures/agent-events.sample.jsonl')
          .readAsLinesSync()
          .where((l) => l.trim().isNotEmpty)
          .map(
            (l) => AgentEvent.fromJson(jsonDecode(l) as Map<String, dynamic>),
          );
      final seq = EventSequencer();
      final s = events
          .where(seq.accept)
          .fold(const CallState(), reduceCallState);
      expect(s.status, SessionStatus.ready);
      expect(s.draft, isNull);
      expect(s.saved!.total, '90.00');
      expect(s.saved!.customerBalance, '640.00');
      expect(s.approval!.status, 'approved');
      expect(s.readback, isNull);
      expect(s.lines.where((l) => l.cutOff), isNotEmpty);
      expect(s.tools.every((t) => !t.isRunning), isTrue);
      expect(s.latencies, isNotEmpty);
    },
  );
}
