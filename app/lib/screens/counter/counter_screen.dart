// The counter screen (canvas S05–S12, Saaf Card): header, what the agent is doing with the reply
// time, the bill card, the conversation, the action log and the mic orb. Owner: Dhruv.
// It draws only what [CallController] holds, so replay and the LiveKit room look the same.
import 'package:flutter/material.dart';

import '../../state/call_controller.dart';
import '../../state/call_state.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';
import 'action_log.dart';
import 'bill_card.dart';
import 'conversation_view.dart';
import 'mic_orb.dart';

class CounterScreen extends StatefulWidget {
  const CounterScreen({
    super.key,
    required this.controller,
    required this.micMuted,
    this.shopName,
    this.headerAction,
  });

  final CallController controller;

  /// The local mic mute (R7). The call layer listens to it and turns the phone's mic off.
  final ValueNotifier<bool> micMuted;

  /// From `GET /me` once sign-in exists (P2); until then the app name.
  final String? shopName;

  /// Optional button at the right of the header (replay mode puts "play again" here).
  final Widget? headerAction;

  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends State<CounterScreen> {
  bool _logExpanded = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.controller, widget.micMuted]),
          builder: (context, _) {
            final s = widget.controller.state;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  shopName: widget.shopName ?? 'Vocal Vyapar',
                  state: s,
                  action: widget.headerAction,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                  child: ActivityRow(state: s),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: box.maxHeight * 0.5,
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: BillCard(draft: s.draft),
                          ),
                        ),
                        Expanded(
                          child: ConversationView(
                            lines: s.lines,
                            ready: s.status == SessionStatus.ready,
                          ),
                        ),
                        if (s.tools.isNotEmpty)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: box.maxHeight * 0.3,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: ActionLog(
                                tools: s.tools,
                                expanded: _logExpanded,
                                onToggle: () => setState(
                                  () => _logExpanded = !_logExpanded,
                                ),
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
                      status: s.status,
                      orb: s.orb,
                      muted: widget.micMuted.value,
                      onToggleMute: () =>
                          widget.micMuted.value = !widget.micMuted.value,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.shopName, required this.state, this.action});

  final String shopName;
  final CallState state;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final (Color dot, String dotLabel) = switch (state.status) {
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
  const ActivityRow({super.key, required this.state});

  final CallState state;

  String get activity {
    switch (state.status) {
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
