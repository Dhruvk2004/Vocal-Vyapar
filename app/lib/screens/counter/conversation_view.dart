// The conversation (canvas S05, S09): transcript lines as bubbles, newest at the bottom.
// Owner: Dhruv. A line still being heard is muted; an agent line cut off by barge-in is marked.
import 'package:flutter/material.dart';

import '../../state/call_state.dart';
import '../../theme/saaf_tokens.dart';

class ConversationView extends StatelessWidget {
  const ConversationView({super.key, required this.lines, required this.ready});

  final List<TranscriptLine> lines;

  /// When nothing has been said yet, the hint shows only once the agent is ready.
  final bool ready;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) {
      return Center(
        child: Text(
          ready ? 'Speak naturally, like to a customer' : '',
          style: SaafType.body.copyWith(color: SaafColors.textMuted),
          textAlign: TextAlign.center,
        ),
      );
    }
    // Reversed so the newest line sits at the bottom and stays in view as lines arrive.
    return ListView.separated(
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      itemCount: lines.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) => Bubble(line: lines[lines.length - 1 - i]),
    );
  }
}

class Bubble extends StatelessWidget {
  const Bubble({super.key, required this.line});

  final TranscriptLine line;

  @override
  Widget build(BuildContext context) {
    final agent = line.isAgent;
    final quiet = line.cutOff || !line.isFinal;
    const big = Radius.circular(18);
    const small = Radius.circular(6);

    return Align(
      alignment: agent ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: agent && !line.cutOff
                ? SaafColors.blueTint
                : SaafColors.card,
            border: Border.all(
              color: line.cutOff ? SaafColors.frame : SaafColors.border,
            ),
            borderRadius: BorderRadius.only(
              topLeft: big,
              topRight: big,
              bottomLeft: agent ? big : small,
              bottomRight: agent ? small : big,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  Text(
                    agent ? 'Vocal Vyapar' : 'You',
                    style: SaafType.meta.copyWith(
                      fontWeight: FontWeight.w700,
                      color: agent ? SaafColors.blueText : SaafColors.textMuted,
                    ),
                  ),
                  if (line.cutOff)
                    Text(
                      'Cut off',
                      style: SaafType.meta.copyWith(
                        color: SaafColors.textMuted,
                      ),
                    ),
                ],
              ),
              Text(
                line.text,
                style: SaafType.body.copyWith(
                  color: quiet ? SaafColors.textMuted : SaafColors.textBody,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
