// What the counter screen shows, built only from contract-1 events (contracts/agent-events.md).
// Owner: Dhruv. Money is always the String the worker sent: the app never parses or adds it.
import 'package:flutter/foundation.dart';

import '../contracts/agent_event.dart';

/// Contract 1, `session.state`, plus [notJoined] before the first `session` event arrives.
enum SessionStatus { notJoined, ready, reconnecting, ended }

/// The mic orb. Driven by `turn` phases; [idle] when nobody is speaking or thinking.
enum OrbState { idle, listening, thinking, speaking }

@immutable
class TranscriptLine {
  const TranscriptLine({
    required this.turnId,
    required this.speaker,
    required this.text,
    required this.isFinal,
    this.cutOff = false,
  });

  final String? turnId;

  /// `user` or `agent`.
  final String speaker;
  final String text;
  final bool isFinal;

  /// True when the shopkeeper barged in while this agent line was being spoken.
  final bool cutOff;

  bool get isAgent => speaker == 'agent';

  TranscriptLine copyWith({String? text, bool? isFinal, bool? cutOff}) =>
      TranscriptLine(
        turnId: turnId,
        speaker: speaker,
        text: text ?? this.text,
        isFinal: isFinal ?? this.isFinal,
        cutOff: cutOff ?? this.cutOff,
      );
}

/// One row of the action log, keyed by `call_id`.
@immutable
class ToolRow {
  const ToolRow({
    required this.callId,
    required this.name,
    required this.status,
    this.resultSummary,
    this.ms,
    this.error,
  });

  final String callId;
  final String name;

  /// `started`, `finished`, `failed` or `cancelled`.
  final String status;
  final String? resultSummary;
  final int? ms;
  final String? error;

  bool get isRunning => status == 'started';
}

@immutable
class Readback {
  const Readback({
    required this.draftId,
    required this.text,
    required this.total,
    required this.payment,
  });

  final String draftId;
  final String text;
  final String total;
  final String payment;
}

@immutable
class SavedEntry {
  const SavedEntry({
    required this.draftId,
    required this.txnId,
    required this.total,
    required this.payment,
    required this.warnings,
    this.customerBalance,
  });

  final String draftId;
  final String txnId;
  final String total;
  final String payment;
  final String? customerBalance;
  final List<String> warnings;
}

@immutable
class ApprovalInfo {
  const ApprovalInfo({
    required this.approvalId,
    required this.draftId,
    required this.status,
    required this.reason,
  });

  final String approvalId;
  final String draftId;

  /// `pending`, `approved`, `rejected` or `expired`.
  final String status;

  /// `credit_over_limit`, `unusual_rate` or `unknown_customer`.
  final String reason;

  bool get isPending => status == 'pending';
}

@immutable
class UndoneEntry {
  const UndoneEntry({required this.txnId, required this.total});

  final String txnId;
  final String total;
}

@immutable
class AgentError {
  const AgentError({
    required this.code,
    required this.message,
    required this.recoverable,
  });

  final String code;
  final String message;
  final bool recoverable;
}

/// The whole screen state for one sitting. Replaced, never mutated.
@immutable
class CallState {
  const CallState({
    this.sessionId,
    this.status = SessionStatus.notJoined,
    this.role,
    this.language,
    this.orb = OrbState.idle,
    this.lines = const [],
    this.tools = const [],
    this.draft,
    this.readback,
    this.saved,
    this.approval,
    this.undone,
    this.error,
    this.lastLatencyMs,
    this.latencies = const [],
  });

  final String? sessionId;
  final SessionStatus status;

  /// `owner` or `helper`, as the worker reports it (the server decided it).
  final String? role;

  /// The starting language (`hi`, `ta`, `te`, `en`). Gemini may switch during the call.
  final String? language;
  final OrbState orb;
  final List<TranscriptLine> lines;
  final List<ToolRow> tools;

  /// The bill card. Always the latest full snapshot, or null when cleared.
  final DraftSnapshot? draft;

  /// Set while the agent is asking "theek hai?" for [draft].
  final Readback? readback;

  /// The last saved entry (green tick, toast). Cleared when it is undone.
  final SavedEntry? saved;
  final ApprovalInfo? approval;

  /// The last undo (toast).
  final UndoneEntry? undone;
  final AgentError? error;

  /// Reply time of the latest turn, from `turn.agent_started`.
  final int? lastLatencyMs;

  /// Every reply time this sitting, in order.
  final List<int> latencies;

  bool get micEnabled => status == SessionStatus.ready;

  /// "Waiting for owner": the idle timer is paused while this is true (R6).
  bool get approvalPending => approval?.isPending ?? false;

  /// A sale is open on the bill card (not saved, not discarded).
  bool get hasOpenDraft =>
      draft != null && draft!.status != 'saved' && draft!.status != 'discarded';

  /// Error screen with Retry (contract 1: `error` with `recoverable: false`).
  bool get showErrorScreen => error != null && !error!.recoverable;

  CallState copyWith({
    String? sessionId,
    SessionStatus? status,
    String? role,
    String? language,
    OrbState? orb,
    List<TranscriptLine>? lines,
    List<ToolRow>? tools,
    ValueGetter<DraftSnapshot?>? draft,
    ValueGetter<Readback?>? readback,
    ValueGetter<SavedEntry?>? saved,
    ValueGetter<ApprovalInfo?>? approval,
    ValueGetter<UndoneEntry?>? undone,
    ValueGetter<AgentError?>? error,
    int? lastLatencyMs,
    List<int>? latencies,
  }) => CallState(
    sessionId: sessionId ?? this.sessionId,
    status: status ?? this.status,
    role: role ?? this.role,
    language: language ?? this.language,
    orb: orb ?? this.orb,
    lines: lines ?? this.lines,
    tools: tools ?? this.tools,
    draft: draft != null ? draft() : this.draft,
    readback: readback != null ? readback() : this.readback,
    saved: saved != null ? saved() : this.saved,
    approval: approval != null ? approval() : this.approval,
    undone: undone != null ? undone() : this.undone,
    error: error != null ? error() : this.error,
    lastLatencyMs: lastLatencyMs ?? this.lastLatencyMs,
    latencies: latencies ?? this.latencies,
  );
}
