// The live counter (owner: Dhruv): the counter screen on a real LiveKit room. Opening it starts a
// sitting; after a leave (R6) the mic orb starts the next one. The mic panel replaces the screen
// when the mic is off for the app, and the error panel when the call can't start.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../call/live_sitting.dart';
import '../../state/leave_rule.dart';
import '../../theme/saaf_tokens.dart';
import '../counter/bill_card.dart';
import '../counter/call_notices.dart';
import '../counter/counter_screen.dart';
import '../counter/mic_access_panel.dart';

class LiveCallPage extends StatefulWidget {
  const LiveCallPage({
    super.key,
    required this.newSitting,
    this.shopName,
    this.startNow = true,
    this.focus = CounterFocus.sale,
    this.onShareBill,
  });

  /// Shares a just-saved sale's bill as a PDF; see [CounterScreen.onShareBill].
  final Future<void> Function(String txnId)? onShareBill;

  /// Where the mic was opened (Home, Credit or Stock); see [CounterFocus].
  final CounterFocus focus;

  final LiveSitting Function() newSitting;

  /// From `GET /me`, shown in the counter header.
  final String? shopName;

  /// Start a sitting as soon as the page opens ("Start counter").
  final bool startNow;

  @override
  State<LiveCallPage> createState() => _LiveCallPageState();
}

class _LiveCallPageState extends State<LiveCallPage> {
  late final LiveSitting _sitting = widget.newSitting();
  late final AppLifecycleListener _life;
  StreamSubscription<String>? _notices;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onStateChange: _sitting.onLifecycle,
      // Back from Settings with the mic turned on: try again without another tap.
      onResume: () {
        if (_sitting.phase == SittingPhase.micBlocked) {
          unawaited(_sitting.start());
        }
      },
    );
    _notices = _sitting.notices.stream.listen((text) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(text)));
    });
    if (widget.startNow) unawaited(_sitting.start());
  }

  @override
  void dispose() {
    _life.dispose();
    unawaited(_notices?.cancel());
    // Leaving the counter screen leaves the room (R6); the discard question was asked on the way.
    _sitting.dispose();
    super.dispose();
  }

  Future<void> _restart() async {
    await _sitting.leave(LeaveReason.leftScreen);
    await _sitting.start();
  }

  Widget _panel(Widget child) => Scaffold(
    appBar: AppBar(
      backgroundColor: SaafColors.screen,
      surfaceTintColor: SaafColors.screen,
      title: Text(widget.shopName ?? 'Vocal Vyapar', style: SaafType.title),
    ),
    body: SafeArea(child: child),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _sitting,
      builder: (context, _) => switch (_sitting.phase) {
        SittingPhase.micDenied => _panel(
          MicAccessPanel.denied(onAllow: () => unawaited(_sitting.start())),
        ),
        SittingPhase.micBlocked => _panel(
          MicAccessPanel.blocked(
            onOpenSettings: () => unawaited(_sitting.openMicSettings()),
            onCheckAgain: () => unawaited(_sitting.start()),
          ),
        ),
        SittingPhase.failed => _panel(
          ErrorPanel(
            message: _sitting.problem ?? '',
            onRetry: () => unawaited(_sitting.start()),
          ),
        ),
        _ => CounterScreen(
          controller: _sitting.calls,
          micMuted: _sitting.micMuted,
          shopName: widget.shopName,
          focus: widget.focus,
          onShareBill: widget.onShareBill,
          onRetry: () => unawaited(_restart()),
          onStart: _sitting.phase == SittingPhase.idle
              ? () => unawaited(_sitting.start())
              : null,
        ),
      },
    );
  }
}
