// "What the agent did" (canvas S06): one row per `tool` event with its time. Owner: Dhruv.
// Collapsed it shows the latest step only; tap the header for every step this sitting.
import 'package:flutter/material.dart';

import '../../state/call_state.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';

class ActionLog extends StatelessWidget {
  const ActionLog({
    super.key,
    required this.tools,
    required this.expanded,
    required this.onToggle,
  });

  final List<ToolRow> tools;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final shown = expanded ? tools : tools.sublist(tools.length - 1);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      decoration: BoxDecoration(
        color: SaafColors.card,
        borderRadius: BorderRadius.circular(SaafShape.panelRadius),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(SaafShape.rowRadius),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: SaafShape.minTap),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        'What the agent did',
                        style: SaafType.body.copyWith(
                          fontWeight: FontWeight.w700,
                          color: SaafColors.textStrong,
                        ),
                      ),
                    ),
                    Text(
                      tools.length == 1 ? '1 step' : '${tools.length} steps',
                      style: SaafType.meta,
                    ),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: SaafColors.textMuted,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              reverse: true,
              child: Column(
                spacing: 4,
                children: [for (final t in shown) ToolLogRow(row: t)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ToolLogRow extends StatelessWidget {
  const ToolLogRow({super.key, required this.row});

  final ToolRow row;

  @override
  Widget build(BuildContext context) {
    final label = toolLabel(row.name);
    final (
      IconData icon,
      Color fg,
      Color bg,
      String text,
    ) = switch (row.status) {
      'finished' => (
        Icons.check,
        SaafColors.greenText,
        SaafColors.greenTint,
        row.resultSummary ?? label,
      ),
      'failed' => (
        Icons.close,
        SaafColors.redText,
        SaafColors.redTint,
        row.error == null ? '$label failed' : '$label failed: ${row.error}',
      ),
      'cancelled' => (
        Icons.remove,
        SaafColors.textMuted,
        SaafColors.screen,
        '$label stopped',
      ),
      _ => (Icons.autorenew, SaafColors.blue, SaafColors.blueTint, '$label…'),
    };
    final running = row.isRunning;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        spacing: 12,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: bg,
              border: row.status == 'cancelled'
                  ? Border.all(color: SaafColors.border)
                  : null,
            ),
            child: Icon(icon, size: 16, color: fg),
          ),
          Expanded(
            child: Text(
              text,
              style: SaafType.body.copyWith(
                fontWeight: running ? FontWeight.w700 : FontWeight.w400,
                color: switch (row.status) {
                  'started' => SaafColors.blueText,
                  'failed' => SaafColors.redText,
                  'cancelled' => SaafColors.textMuted,
                  _ => SaafColors.textBody,
                },
              ),
            ),
          ),
          if (row.ms != null)
            Text(formatSeconds(row.ms!), style: SaafType.meta),
        ],
      ),
    );
  }
}
