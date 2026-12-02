// Contract 1: agent events (agent worker -> app), v1. Source of truth: contracts/agent-events.md.
// Owner of this file: Dhruv. Do not add fields that are not in the contract (AGENTS.md, rule 7).
import 'dart:convert';

/// LiveKit data topic the app listens to.
const String agentEventsTopic = 'agent-events';

enum AgentEventType {
  session,
  transcript,
  turn,
  tool,
  draft,
  readback,
  saved,
  approval,
  interrupted,
  undone,
  error,
}

class AgentEvent {
  AgentEvent({
    required this.v,
    required this.type,
    required this.seq,
    required this.ts,
    required this.sessionId,
    required this.turnId,
    required this.data,
  });

  final int v;
  final AgentEventType type;
  final int seq;
  final DateTime ts;
  final String sessionId;
  final String? turnId;
  final Map<String, dynamic>? data;

  /// Throws [FormatException] for anything outside contract 1.
  factory AgentEvent.fromJson(Map<String, dynamic> json) {
    if (json['v'] != 1) {
      throw FormatException('Unsupported agent event version: ${json['v']}');
    }
    final typeName = json['type'] as String;
    final type = AgentEventType.values.firstWhere(
      (t) => t.name == typeName,
      orElse: () =>
          throw FormatException('Unknown agent event type: $typeName'),
    );
    return AgentEvent(
      v: 1,
      type: type,
      seq: json['seq'] as int,
      ts: DateTime.parse(json['ts'] as String),
      sessionId: json['session_id'] as String,
      turnId: json['turn_id'] as String?,
      data: json['data'] as Map<String, dynamic>?,
    );
  }

  factory AgentEvent.fromPayload(List<int> utf8Bytes) => AgentEvent.fromJson(
    jsonDecode(utf8.decode(utf8Bytes)) as Map<String, dynamic>,
  );
}

/// Contract 1, section 2: apply an event only if its seq is higher than the last one applied
/// for the same session. Returns false for events the app must ignore.
class EventSequencer {
  final Map<String, int> _lastSeq = {};
  final Set<String> _replaced = {};
  String? _current;

  /// True when [event] should be applied: its `seq` is higher than the last one applied for its
  /// session, and its session hasn't been replaced. A new `session_id` (the worker restarted)
  /// replaces the one before, so a late event from the old session can't change the screen.
  bool accept(AgentEvent event) {
    final id = event.sessionId;
    if (_replaced.contains(id)) return false;
    final last = _lastSeq[id] ?? 0;
    if (event.seq <= last) return false;
    final current = _current;
    if (current != null && current != id) _replaced.add(current);
    _current = id;
    _lastSeq[id] = event.seq;
    return true;
  }
}

/// The `draft` snapshot. Always replaces the bill card completely (contract 1, section 3).
/// Money stays a String: the app never calculates money.
class DraftSnapshot {
  DraftSnapshot({
    required this.draftId,
    required this.intent,
    required this.customerName,
    this.customerDue,
    this.customerCreditLimit,
    this.customerIsNew = false,
    required this.items,
    required this.total,
    required this.payment,
    required this.missing,
    required this.status,
  });

  final String draftId;
  final String? intent;
  final String? customerName;

  /// What the customer owed before this sale, as sent (decimal string). Display only.
  final String? customerDue;

  /// The customer's credit limit, as sent (decimal string). Display only.
  final String? customerCreditLimit;

  /// True when the agent added this customer during this sale (R17).
  final bool customerIsNew;
  final List<DraftItem> items;
  final String? total;
  final String? payment;
  final List<String> missing;
  final String status;

  factory DraftSnapshot.fromJson(Map<String, dynamic> json) {
    final customer = json['customer'] as Map<String, dynamic>?;
    return DraftSnapshot(
      draftId: json['draft_id'] as String,
      intent: json['intent'] as String?,
      customerName: customer?['name'] as String?,
      customerDue: customer?['due'] as String?,
      customerCreditLimit: customer?['credit_limit'] as String?,
      customerIsNew: customer?['is_new'] as bool? ?? false,
      items: (json['items'] as List)
          .map((i) => DraftItem.fromJson(i as Map<String, dynamic>))
          .toList(),
      total: json['total'] as String?,
      payment: json['payment'] as String?,
      missing: (json['missing'] as List).cast<String>(),
      status: json['status'] as String,
    );
  }
}

class DraftItem {
  DraftItem({
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.lineTotal,
  });

  final String name;
  final int? qty;
  final String? unitPrice;
  final String? lineTotal;

  factory DraftItem.fromJson(Map<String, dynamic> json) => DraftItem(
    name: json['name'] as String,
    qty: json['qty'] as int?,
    unitPrice: json['unit_price'] as String?,
    lineTotal: json['line_total'] as String?,
  );
}
