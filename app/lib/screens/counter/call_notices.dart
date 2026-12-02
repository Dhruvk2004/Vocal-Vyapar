// Notices around the call (owner: Dhruv): the reconnecting strip (`session: reconnecting`),
// the inline warning (`error`, recoverable) and the error panel with Retry (`error`, not
// recoverable; canvas S30). Plus the "Discard the current sale?" question when leaving (R6).
import 'package:flutter/material.dart';

import '../../theme/saaf_tokens.dart';

class ReconnectingStrip extends StatelessWidget {
  const ReconnectingStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        color: SaafColors.amberTint,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          spacing: 10,
          children: [
            const Icon(Icons.sync, size: 20, color: SaafColors.amberText),
            Expanded(
              child: Text(
                'Reconnecting… the mic is off until it’s back',
                style: SaafType.body.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: SaafColors.amberText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InlineWarning extends StatelessWidget {
  const InlineWarning({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: SaafColors.amberTint,
          borderRadius: BorderRadius.circular(SaafShape.rowRadius),
        ),
        child: Row(
          spacing: 10,
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              size: 20,
              color: SaafColors.amberText,
            ),
            Expanded(
              child: Text(
                message,
                style: SaafType.body.copyWith(
                  fontSize: 15,
                  color: SaafColors.amberText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Replaces the call when the worker says it can't go on. [onRetry] starts a fresh sitting.
class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          Center(
            child: Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: SaafColors.redTint,
              ),
              child: const Icon(
                Icons.cloud_off,
                size: 36,
                color: SaafColors.redText,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Can’t continue right now',
            textAlign: TextAlign.center,
            style: SaafType.title,
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: SaafType.body.copyWith(color: SaafColors.textMuted),
          ),
          const Spacer(),
          if (onRetry != null)
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Discard the current sale?" (R6). True when the user chose to leave.
Future<bool> confirmDiscard(BuildContext context) async {
  final leave = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Discard the current sale?', style: SaafType.title),
      content: Text(
        'The bill on screen isn’t saved. Leaving ends the call and drops it.',
        style: SaafType.body,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Stay'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: SaafColors.redButton),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Discard and leave'),
        ),
      ],
    ),
  );
  return leave ?? false;
}
