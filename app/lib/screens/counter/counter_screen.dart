// The counter screen (canvas S05–S18, S21–S24, S30, Saaf Card): header, what the agent is doing
// with the reply time, the bill card or the finished sale, the conversation, the action log and
// the mic orb. Owner: Dhruv. It draws only what [CallController] holds, so replay and the LiveKit
// room look the same.
import 'package:flutter/material.dart';

import '../../state/call_controller.dart';
import '../../state/call_state.dart';
import '../../state/leave_rule.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';
import 'action_log.dart';
import 'bill_card.dart';
import 'call_notices.dart';
import 'conversation_view.dart';
import 'mic_orb.dart';
import 'outcome_card.dart';

class CounterScreen extends StatefulWidget {
  const CounterScreen({
    super.key,
    required this.controller,
    required this.micMuted,
    this.shopName,
    this.headerAction,
    this.onRetry,
    this.onStart,
    this.focus = CounterFocus.sale,
    this.onShareBill,
  });

  /// Shares a just-saved sale's bill as a PDF, by its entry id. No button when null.
  final Future<void> Function(String txnId)? onShareBill;

  final CallController controller;

  /// Where the mic was opened (Home, Credit or Stock); shapes the card until the draft says
  /// what it is.
  final CounterFocus focus;

  /// The local mic mute (R7). The call layer listens to it and turns the phone's mic off.
  final ValueNotifier<bool> micMuted;

  /// From `GET /me` once sign-in exists (P2); until then the app name.
  final String? shopName;

  /// Optional button at the right of the header (replay mode puts "play again" here).
  final Widget? headerAction;

  /// "Retry" on the error screen: start a fresh sitting. No button when null.
  final VoidCallback? onRetry;

  /// Set while no sitting is running (live mode, R6): the mic orb starts one when tapped.
  final VoidCallback? onStart;

  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

/// The conversation always keeps at least this much (about two lines) under the card.
const double _minConversation = 64;

/// The collapsed action log (its header and the latest step) never takes more than this.
const double _collapsedLog = 100;

/// The most of the middle the card may take: everything except the action log's room and two
/// lines of conversation. The card is only as tall as what it shows, so it starts small and
/// grows with each customer detail and item; only past this height do its lines scroll, under a
/// total that stays in sight.
double cardMaxHeight(CallState s, double middle, {bool logExpanded = false}) {
  final log = s.tools.isEmpty
      ? 0.0
      : logExpanded
      ? middle * 0.3
      : _collapsedLog;
  return (middle - log - _minConversation).clamp(0.0, middle);
}

/// Below this height (dp at normal text size) even the pinned total wouldn't fit, so the whole
/// card area scrolls instead.
const double _pinnedMinHeight = 160;

/// Which card the screen shows: the open sale, the sale that just ended, or an empty bill.
Widget cardFor(
  CallState s, {
  CounterFocus focus = CounterFocus.sale,
  Future<void> Function(String txnId)? onShareBill,
}) {
  final d = s.draft;
  final open = d != null && d.status != 'saved' && d.status != 'discarded';
  if (open) {
    final onHold =
        d.status == 'awaiting_approval' ||
        (s.approvalPending && s.approval!.draftId == d.draftId);
    final mode = onHold
        ? BillCardMode.waiting
        : s.readback?.draftId == d.draftId
        ? BillCardMode.readback
        : BillCardMode.normal;
    return BillCard(
      draft: d,
      mode: mode,
      approval: onHold && s.approvalPending ? s.approval : null,
      focus: focus,
    );
  }
  final outcome = s.outcome;
  if (outcome != null) {
    return OutcomeCard(outcome: outcome, onShareBill: onShareBill);
  }
  return BillCard(draft: null, focus: focus);
}

class _CounterScreenState extends State<CounterScreen> {
  bool _logExpanded = false;
  String? _toastedSave;
  String? _toastedUndo;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.state;
    _toastedSave = s.saved?.txnId;
    _toastedUndo = s.undone?.txnId;
    widget.controller.addListener(_toasts);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_toasts);
    super.dispose();
  }

  /// A short message when a sale is saved or undone (contract 1: `saved`, `undone`).
  void _toasts() {
    final s = widget.controller.state;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final saved = s.saved;
    if (saved != null && saved.txnId != _toastedSave) {
      _toastedSave = saved.txnId;
      final how = saved.payment == 'credit' ? 'credit' : 'cash';
      messenger?.showSnackBar(
        SnackBar(content: Text('Saved ${formatRupees(saved.total)} · $how')),
      );
    }
    final undone = s.undone;
    if (undone != null && undone.txnId != _toastedUndo) {
      _toastedUndo = undone.txnId;
      messenger?.showSnackBar(
        SnackBar(
          content: Text('Undone · ${formatRupees(undone.total)} entry removed'),
        ),
      );
    }
  }

  Future<void> _onBack(bool didPop) async {
    if (didPop) return;
    final navigator = Navigator.of(context);
    if (await confirmDiscard(context) && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, widget.micMuted]),
      builder: (context, _) {
        final s = widget.controller.state;
        return PopScope(
          // Leaving with a sale open asks first (R6).
          canPop: !LeaveRule.needsDiscardConfirm(LeaveReason.leftScreen, s),
          onPopInvokedWithResult: (didPop, _) => _onBack(didPop),
          child: Scaffold(
            body: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(
                    shopName: widget.shopName ?? 'Vocal Vyapar',
                    state: s,
                    action: widget.headerAction,
                  ),
                  if (s.liveStatus == SessionStatus.reconnecting)
                    const ReconnectingStrip(),
                  if (s.showErrorScreen)
                    Expanded(
                      child: ErrorPanel(
                        message: s.error!.message,
                        onRetry: widget.onRetry,
                      ),
                    )
                  else
                    ..._call(s),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// The card in its share of the middle. A bill card gets the height limit, so it keeps its
  /// total in sight; with a warning on top, a finished sale, or almost no room, the whole area
  /// scrolls instead, so nothing is ever cut off.
  Widget _cardArea(BuildContext context, CallState s, BoxConstraints box) {
    final card = cardFor(
      s,
      focus: widget.focus,
      onShareBill: widget.onShareBill,
    );
    final cap = cardMaxHeight(s, box.maxHeight, logExpanded: _logExpanded);
    final room = MediaQuery.textScalerOf(context).scale(_pinnedMinHeight);
    if (card is BillCard && s.error == null && cap >= room) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [Flexible(child: card)],
        ),
      );
    }
    // A warning rides on top of the card, inside its share, so a small phone never runs out
    // of room.
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (s.error != null) InlineWarning(message: s.error!.message),
          card,
        ],
      ),
    );
  }

  List<Widget> _call(CallState s) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: ActivityRow(state: s, startable: widget.onStart != null),
    ),
    Expanded(
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: cardMaxHeight(
                  s,
                  box.maxHeight,
                  logExpanded: _logExpanded,
                ),
              ),
              child: _cardArea(context, s, box),
            ),
            Expanded(
              child: ConversationView(
                lines: s.lines,
                ready: s.liveStatus == SessionStatus.ready,
              ),
            ),
            if (s.tools.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: _logExpanded ? box.maxHeight * 0.3 : _collapsedLog,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ActionLog(
                    tools: s.tools,
                    expanded: _logExpanded,
                    onToggle: () =>
                        setState(() => _logExpanded = !_logExpanded),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Center(
        child: MicOrb(
          onStart: widget.onStart,
          status: s.liveStatus,
          orb: s.orb,
          muted: widget.micMuted.value,
          onToggleMute: () => widget.micMuted.value = !widget.micMuted.value,
        ),
      ),
    ),
  ];
}

class _Header extends StatelessWidget {
  const _Header({required this.shopName, required this.state, this.action});

  final String shopName;
  final CallState state;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final (Color dot, String dotLabel) = switch (state.liveStatus) {
      SessionStatus.ready => (SaafColors.green, 'Online'),
      SessionStatus.reconnecting => (SaafColors.amber, 'Reconnecting'),
      _ => (SaafColors.frame, 'Offline'),
    };
    final role = switch (state.role) {
      'owner' => 'Owner',
      'helper' => 'Helper',
      _ => '',
    };
    return SizedBox(
      height: 60,
      child: Row(
        children: [
          const SizedBox(width: 4),
          const BackButton(color: SaafColors.textBody),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shopName,
                  overflow: TextOverflow.ellipsis,
                  style: SaafType.body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: SaafColors.textStrong,
                  ),
                ),
                if (role.isNotEmpty) Text(role, style: SaafType.meta),
              ],
            ),
          ),
          ?action,
          Semantics(
            label: dotLabel,
            child: Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the agent is doing now, and the latest reply time (`turn.latency_ms`).
class ActivityRow extends StatelessWidget {
  const ActivityRow({super.key, required this.state, this.startable = false});

  final CallState state;

  /// No sitting is running and the mic orb starts one.
  final bool startable;

  String get activity {
    if (startable) return 'Tap the mic to start';
    switch (state.liveStatus) {
      case SessionStatus.notJoined:
        return 'Getting the agent ready…';
      case SessionStatus.reconnecting:
        return 'Reconnecting…';
      case SessionStatus.ended:
        return 'Session ended';
      case SessionStatus.ready:
        break;
    }
    final running = state.tools.where((t) => t.isRunning);
    if (running.isNotEmpty) return '${toolLabel(running.last.name)}…';
    if (state.approvalPending) return 'Waiting for owner…';
    final draft = state.draft;
    final askingYesNo =
        state.hasOpenDraft && state.readback?.draftId == draft?.draftId;
    if (askingYesNo &&
        (state.orb == OrbState.listening || state.orb == OrbState.idle)) {
      return 'Say “haan” to save';
    }
    return switch (state.orb) {
      OrbState.listening => 'Listening…',
      OrbState.thinking => 'Thinking…',
      OrbState.speaking => 'Speaking…',
      OrbState.idle => 'Ready',
    };
  }

  @override
  Widget build(BuildContext context) {
    final latency = state.lastLatencyMs;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 8,
      children: [
        Flexible(
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: SaafColors.blueTint,
              borderRadius: BorderRadius.circular(SaafShape.chipRadius),
            ),
            child: Text(
              activity,
              overflow: TextOverflow.ellipsis,
              style: SaafType.body.copyWith(
                fontWeight: FontWeight.w700,
                color: SaafColors.blueText,
              ),
            ),
          ),
        ),
        if (latency != null)
          Semantics(
            label: 'Reply time ${formatSeconds(latency)}',
            excludeSemantics: true,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(SaafShape.chipRadius),
                border: Border.all(color: SaafColors.border),
              ),
              child: Text(
                'Reply ${formatSeconds(latency)}',
                style: SaafType.meta.copyWith(color: SaafColors.textBody),
              ),
            ),
          ),
      ],
    );
  }
}
