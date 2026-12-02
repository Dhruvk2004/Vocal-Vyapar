// Shown instead of the call when the mic is off for the app (owner: Dhruv). After a plain "no"
// it asks again; when the phone won't ask again it sends the user to Settings, then checks again.
import 'package:flutter/material.dart';

import '../../theme/saaf_tokens.dart';

class MicAccessPanel extends StatelessWidget {
  /// The user said no once: [onAllow] shows the system prompt again.
  const MicAccessPanel.denied({super.key, required VoidCallback onAllow})
    : blocked = false,
      onPrimary = onAllow,
      onCheckAgain = null;

  /// The phone won't ask again: [onOpenSettings] opens the app's page in Settings, and
  /// [onCheckAgain] tries once the user is back.
  const MicAccessPanel.blocked({
    super.key,
    required VoidCallback onOpenSettings,
    required VoidCallback this.onCheckAgain,
  }) : blocked = true,
       onPrimary = onOpenSettings;

  final bool blocked;
  final VoidCallback onPrimary;
  final VoidCallback? onCheckAgain;

  static const title = 'Vocal Vyapar needs the mic';
  static const deniedBody =
      'It listens while you sell and writes the bill for you. Nothing is heard until you tap the mic.';
  static const blockedBody =
      'The mic is turned off for Vocal Vyapar. In Settings, open Permissions, then Microphone, and choose Allow.';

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
                color: SaafColors.amberTint,
              ),
              child: const Icon(
                Icons.mic_off,
                size: 36,
                color: SaafColors.amberText,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: SaafType.title,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            blocked ? blockedBody : deniedBody,
            textAlign: TextAlign.center,
            style: SaafType.body.copyWith(color: SaafColors.textMuted),
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: onPrimary,
            icon: Icon(blocked ? Icons.settings : Icons.mic),
            label: Text(blocked ? 'Open settings' : 'Allow the mic'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
          ),
          if (onCheckAgain != null) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: onCheckAgain,
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('I’ve turned it on'),
            ),
          ],
        ],
      ),
    );
  }
}
