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
    this.onStart,
  });

  final SessionStatus status;
  final OrbState orb;
  final bool muted;
  final VoidCallback onToggleMute;

  /// Set while no sitting is running: tapping the orb starts one (R6, next mic tap rejoins).
  final VoidCallback? onStart;

  bool get _enabled => status == SessionStatus.ready;

  String get label {
    if (onStart != null) return 'Tap the mic to start';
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
    final start = onStart;
    if (start != null) {
      return _orb(
        bg: SaafColors.blueButton,
        fg: SaafColors.screen,
        icon: Icons.mic,
        semantics: 'Start the counter',
        onTap: start,
      );
    }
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

    return _orb(
      bg: bg,
      fg: fg,
      icon: icon,
      semantics: muted ? 'Mic off' : 'Mic on',
      enabled: _enabled,
      toggled: _enabled ? !muted : null,
      outlined: muted && _enabled,
      onTap: _enabled ? onToggleMute : null,
    );
  }

  Widget _orb({
    required Color bg,
    required Color fg,
    required IconData icon,
    required String semantics,
    required VoidCallback? onTap,
    bool enabled = true,
    bool? toggled,
    bool outlined = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Semantics(
          button: true,
          enabled: enabled,
          toggled: toggled,
          label: semantics,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: bg,
                  border: outlined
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
