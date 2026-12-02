// Counter app entry point (owner: Dhruv). Screens are built only for states that contract-1 events drive.
import 'package:flutter/material.dart';

import 'screens/replay/replay_screens.dart';
import 'theme/font_licenses.dart';
import 'theme/saaf_theme.dart';

void main() {
  registerFontLicenses();
  runApp(const VocalVyaparApp());
}

class VocalVyaparApp extends StatelessWidget {
  const VocalVyaparApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vocal Vyapar',
      theme: buildSaafTheme(),
      // Replay mode until sign-in (P1, PR 6) and the LiveKit call (P2) exist.
      home: const ReplayPickerScreen(),
    );
  }
}
