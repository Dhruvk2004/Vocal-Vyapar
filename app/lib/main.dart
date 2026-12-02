// Counter app entry point (owner: Dhruv). Screens are built only for states that contract-1 events drive.
import 'package:flutter/material.dart';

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
      home: const Scaffold(body: Center(child: Text('Vocal Vyapar'))),
    );
  }
}
