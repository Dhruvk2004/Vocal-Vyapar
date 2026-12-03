// Replay mode (owner: Dhruv): pick a bundled recording and watch the counter screen play it.
// Opened from the homes' ⋮ menu (R22), for the demo and for testing without the agent worker.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../events/agent_event_source.dart';
import '../../events/replay_event_source.dart';
import '../../state/call_controller.dart';
import '../../theme/saaf_tokens.dart';
import '../counter/counter_screen.dart';

class ReplayPickerScreen extends StatelessWidget {
  const ReplayPickerScreen({super.key, this.shopName});

  /// From `GET /me`, shown in the counter header.
  final String? shopName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Replay a recorded call', style: SaafType.title),
        backgroundColor: SaafColors.screen,
        surfaceTintColor: SaafColors.screen,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        children: [
          for (final replay in Replay.values) ...[
            Card(
              child: ListTile(
                minTileHeight: 64,
                title: Text(replay.label, style: SaafType.row),
                subtitle: Text(
                  '${replay.fileName}.jsonl',
                  style: SaafType.meta,
                ),
                trailing: const Icon(
                  Icons.play_arrow,
                  color: SaafColors.blueButton,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ReplayCallPage(replay: replay, shopName: shopName),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

/// Plays one recording into a fresh [CallController] and shows the counter screen.
class ReplayCallPage extends StatefulWidget {
  const ReplayCallPage({
    super.key,
    required this.replay,
    this.wait,
    this.shopName,
  });

  final Replay replay;

  /// From `GET /me`, shown in the counter header.
  final String? shopName;

  /// Replaces the real pause between events (tests only).
  final Wait? wait;

  @override
  State<ReplayCallPage> createState() => _ReplayCallPageState();
}

class _ReplayCallPageState extends State<ReplayCallPage> {
  final _controller = CallController();
  final _micMuted = ValueNotifier(false);
  ReplayEventSource? _source;
  StreamSubscription<Object?>? _feed;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final events = await widget.replay.load(DefaultAssetBundle.of(context));
    if (!mounted) return;
    final source = ReplayEventSource(events, wait: widget.wait);
    _source = source;
    _feed = feedController(source, _controller);
    _play();
  }

  void _play() {
    final source = _source;
    if (source == null) return;
    unawaited(source.stop());
    _controller.left();
    _controller.joined();
    unawaited(source.start());
  }

  @override
  void dispose() {
    unawaited(_feed?.cancel());
    unawaited(_source?.dispose());
    _controller.dispose();
    _micMuted.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CounterScreen(
      controller: _controller,
      micMuted: _micMuted,
      shopName: widget.shopName,
      onRetry: _play,
      headerAction: IconButton(
        tooltip: 'Play again',
        icon: const Icon(Icons.replay, color: SaafColors.blueText),
        onPressed: _play,
      ),
    );
  }
}
