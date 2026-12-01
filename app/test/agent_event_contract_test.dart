// Plays contracts/fixtures/agent-events.sample.jsonl through the contract-1 parser.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/contracts/agent_event.dart';

List<AgentEvent> loadFixture() =>
    File('../contracts/fixtures/agent-events.sample.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => AgentEvent.fromJson(jsonDecode(l) as Map<String, dynamic>))
        .toList();

void main() {
  test('every fixture event parses', () {
    final events = loadFixture();
    expect(events, isNotEmpty);
    expect(events.first.type, AgentEventType.session);
  });

  test('sequencer drops repeated or old events', () {
    final events = loadFixture();
    final seq = EventSequencer();
    expect(events.every(seq.accept), isTrue);
    expect(seq.accept(events[3]), isFalse);
  });

  test('draft snapshots parse and the last one is cleared after saving', () {
    final drafts = loadFixture()
        .where((e) => e.type == AgentEventType.draft)
        .toList();
    final ready = DraftSnapshot.fromJson(drafts[1].data!);
    expect(ready.total, '90.00');
    expect(ready.items.length, 2);
    expect(ready.customerDue, '550.00');
    expect(ready.customerCreditLimit, '600.00');
    expect(ready.customerIsNew, isFalse);
    expect(drafts.last.data, isNull);
  });

  test('a draft without the optional customer fields still parses', () {
    final d = DraftSnapshot.fromJson({
      'draft_id': 'd-1',
      'intent': 'sale',
      'customer': {'id': 'c-1', 'name': 'Raju', 'is_new': true},
      'items': [],
      'total': null,
      'payment': null,
      'missing': ['payment'],
      'status': 'filling',
    });
    expect(d.customerDue, isNull);
    expect(d.customerIsNew, isTrue);
  });

  test('unknown type is rejected', () {
    expect(
      () => AgentEvent.fromJson({
        'v': 1,
        'type': 'bogus',
        'seq': 1,
        'ts': '2026-12-01T10:00:00.000Z',
        'session_id': 's',
        'turn_id': null,
        'data': null,
      }),
      throwsFormatException,
    );
  });
}
