// The mic orb (canvas S05, S10): shows listening / thinking / speaking from `turn` events, and
// tapping it mutes or unmutes the phone's mic. That local mute is the only call control (R7).
// Owner: Dhruv.
import 'package:flutter/material.dart';

import '../../state/call_state.dart';
import '../../theme/saaf_tokens.dart';

class MicOrb extends StatelessWidget {
  const MicOrb({
    super.key,
    required this.status,
    required this.orb,
    required this.muted,
    required this.onToggleMute,
  });

  final SessionStatus status;
  final OrbState orb;
  final bool muted;
  final VoidCallback onToggleMute;

  bool get _enabled => status == SessionStatus.ready;

  String get label {
    if (!_enabled) {
      return switch (status) {
        SessionStatus.reconnecting => 'Reconnecting…',
        SessionStatus.ended => 'Session ended',
        _ => 'Connecting…',
      };
    }
    if (muted) return 'Mic off · tap to turn on';
    return switch (orb) {
      OrbState.listening => 'Listening…',
      OrbState.thinking => 'Thinking…',
      OrbState.speaking => 'Speaking…',
      OrbState.idle => 'Mic on · tap to mute',
    };
  }

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = !_enabled
        ? (SaafColors.border, SaafColors.textMuted, Icons.mic_none)
        : muted
        ? (SaafColors.card, SaafColors.textMuted, Icons.mic_off)
        : switch (orb) {
            OrbState.listening => (
              SaafColors.blue,
              SaafColors.screen,
              Icons.mic,
            ),
            OrbState.thinking => (
              SaafColors.blueTint,
              SaafColors.blueText,
              Icons.more_horiz,
            ),
            OrbState.speaking => (
              SaafColors.green,
              SaafColors.screen,
              Icons.graphic_eq,
            ),
            OrbState.idle => (
              SaafColors.blueButton,
              SaafColors.screen,
              Icons.mic,
            ),
          };

    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Semantics(
          button: true,
          enabled: _enabled,
          toggled: _enabled ? !muted : null,
          label: muted ? 'Mic off' : 'Mic on',
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _enabled ? onToggleMute : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: bg,
                  border: muted && _enabled
                      ? Border.all(color: SaafColors.frame, width: 1.5)
                      : null,
                ),
                child: Icon(icon, size: 36, color: fg),
              ),
            ),
          ),
        ),
        Text(label, style: SaafType.meta),
      ],
    );
  }
}
