// Counter app entry point (owner: Dhruv). Screens are built only for states that contract-1 events drive.
import 'package:flutter/material.dart';

void main() {
  runApp(const VocalVyaparApp());
}

class VocalVyaparApp extends StatelessWidget {
  const VocalVyaparApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vocal Vyapar',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1A73E8), useMaterial3: true),
      home: const Scaffold(
        body: Center(child: Text('Vocal Vyapar')),
      ),
    );
  }
}
