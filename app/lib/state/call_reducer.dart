// Turns one contract-1 event into the next screen state. Pure: no LiveKit, no I/O, no clock.
// Owner: Dhruv. Every rule here comes from contracts/agent-events.md, section 3.
import '../contracts/agent_event.dart';
import 'call_state.dart';

/// Applies [event] to [state]. Call only with events the [EventSequencer] accepted.
CallState reduceCallState(CallState state, AgentEvent event) {
  // A new session id means a fresh sitting (full restart): start from a clean screen.
  // A GoAway resume keeps the same id, so its resync events land on the existing state.
  if (state.sessionId != null && event.sessionId != state.sessionId) {
    state = const CallState();
  }
  state = state.sessionId == null
      ? state.copyWith(sessionId: event.sessionId)
      : state;
  final data = event.data;

  switch (event.type) {
    case AgentEventType.session:
      return state.copyWith(
        status: switch (data!['state'] as String) {
          'ready' => SessionStatus.ready,
          'reconnecting' => SessionStatus.reconnecting,
          _ => SessionStatus.ended,
        },
        role: data['role'] as String,
        language: data['language'] as String,
        orb: data['state'] == 'ready' ? null : OrbState.idle,
      );

    case AgentEventType.transcript:
      return state.copyWith(
        lines: _withTranscript(state.lines, event.turnId, data!),
      );

    case AgentEventType.turn:
      final phase = data!['phase'] as String;
      final latency = data['latency_ms'] as int?;
      return state.copyWith(
        orb: switch (phase) {
          'user_started' => OrbState.listening,
          'user_ended' => OrbState.thinking,
          'agent_started' => OrbState.speaking,
          _ => OrbState.idle,
        },
        lastLatencyMs: latency,
        latencies: latency == null ? null : [...state.latencies, latency],
        // A recoverable warning stays until the shopkeeper speaks again.
        error: phase == 'user_started' && (state.error?.recoverable ?? false)
            ? () => null
            : null,
      );

    case AgentEventType.tool:
      return state.copyWith(tools: _withTool(state.tools, data!));

    case AgentEventType.draft:
      // Full snapshot: replaces the bill card, never merged. null clears it.
      final draft = data == null ? null : DraftSnapshot.fromJson(data);
      final keepReadback =
          draft != null &&
          draft.status == 'ready_for_readback' &&
          draft.draftId == state.readback?.draftId;
      // A new sale on the card replaces the finished one.
      final newSale = draft != null && draft.draftId != state.outcome?.draftId;
      return state.copyWith(
        draft: () => draft,
        readback: keepReadback ? null : () => null,
        outcome: newSale ? () => null : null,
      );

    case AgentEventType.readback:
      return state.copyWith(
        readback: () => Readback(
          draftId: data!['draft_id'] as String,
          text: data['text'] as String,
          total: data['total'] as String,
          payment: data['payment'] as String,
        ),
      );

    case AgentEventType.saved:
      final saved = SavedEntry(
        draftId: data!['draft_id'] as String,
        txnId: data['txn_id'] as String,
        total: data['total'] as String,
        payment: data['payment'] as String,
        customerBalance: data['customer_balance'] as String?,
        warnings: (data['warnings'] as List).cast<String>(),
      );
      return state.copyWith(
        readback: () => null,
        undone: () => null,
        saved: () => saved,
        outcome: () => SavedOutcome(
          draftId: saved.draftId,
          bill: _billFor(state, saved.draftId),
          saved: saved,
          approvedByOwner:
              state.approval?.draftId == saved.draftId &&
              state.approval?.status == 'approved',
        ),
      );
    case AgentEventType.approval:
      final approval = ApprovalInfo(
        approvalId: data!['approval_id'] as String,
        draftId: data['draft_id'] as String,
        status: data['status'] as String,
        reason: data['reason'] as String,
      );
      final notSaved =
          approval.status == 'rejected' || approval.status == 'expired';
      return state.copyWith(
        approval: () => approval,
        outcome: notSaved
            ? () => NotSavedOutcome(
                draftId: approval.draftId,
                bill: _billFor(state, approval.draftId),
                approval: approval,
              )
            : null,
      );

    case AgentEventType.interrupted:
      return state.copyWith(
        orb: OrbState.listening,
        lines: _cutOffLastAgentLine(state.lines),
      );

    case AgentEventType.undone:
      final txnId = data!['txn_id'] as String;
      final undone = UndoneEntry(txnId: txnId, total: data['total'] as String);
      // Keep the bill only when the undone entry is the one the card shows.
      final shown = state.outcome;
      final sameEntry = shown is SavedOutcome && shown.saved.txnId == txnId;
      return state.copyWith(
        undone: () => undone,
        saved: state.saved?.txnId == txnId ? () => null : null,
        outcome: () => UndoneOutcome(
          draftId: sameEntry ? shown.draftId : txnId,
          bill: sameEntry ? shown.bill : null,
          undone: undone,
        ),
      );

    case AgentEventType.error:
      return state.copyWith(
        error: () => AgentError(
          code: data!['code'] as String,
          message: data['message'] as String,
          recoverable: data['recoverable'] as bool,
        ),
      );
  }
}

/// The draft snapshot of [draftId], if the card still holds it.
DraftSnapshot? _billFor(CallState state, String draftId) =>
    state.draft?.draftId == draftId ? state.draft : null;

/// A non-final line replaces the previous non-final line of the same speaker in the same turn;
/// the final line replaces it too. Anything else is a new line.
List<TranscriptLine> _withTranscript(
  List<TranscriptLine> lines,
  String? turnId,
  Map<String, dynamic> data,
) {
  final line = TranscriptLine(
    turnId: turnId,
    speaker: data['speaker'] as String,
    text: data['text'] as String,
    isFinal: data['final'] as bool,
  );
  final i = lines.lastIndexWhere(
    (l) => l.turnId == turnId && l.speaker == line.speaker && !l.isFinal,
  );
  if (i == -1) return [...lines, line];
  return [...lines]..[i] = line;
}

List<ToolRow> _withTool(List<ToolRow> tools, Map<String, dynamic> data) {
  final callId = data['call_id'] as String;
  final i = tools.indexWhere((t) => t.callId == callId);
  final previous = i == -1 ? null : tools[i];
  final row = ToolRow(
    callId: callId,
    name: data['name'] as String,
    status: data['status'] as String,
    resultSummary: data['result_summary'] as String? ?? previous?.resultSummary,
    ms: data['ms'] as int? ?? previous?.ms,
    error: data['error'] as String? ?? previous?.error,
  );
  if (i == -1) return [...tools, row];
  return [...tools]..[i] = row;
}

List<TranscriptLine> _cutOffLastAgentLine(List<TranscriptLine> lines) {
  final i = lines.lastIndexWhere((l) => l.isAgent);
  if (i == -1) return lines;
  return [...lines]..[i] = lines[i].copyWith(cutOff: true);
}
