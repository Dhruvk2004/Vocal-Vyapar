// Replay mode (owner: Dhruv): pick a bundled recording and watch the counter screen play it.
// The app's start screen until sign-in (P1 PR 6) and the LiveKit call (P2) exist; after that it
// stays reachable for the demo and for testing on a phone without the agent worker.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../account/account_api.dart';
import '../../call/live_sitting.dart';
import '../../events/agent_event_source.dart';
import '../../events/replay_event_source.dart';
import '../../state/call_controller.dart';
import '../../theme/saaf_tokens.dart';
import '../../language/call_language.dart';
import '../account/account_card.dart';
import '../counter/counter_screen.dart';
import '../language/language_picker_screen.dart';
import '../live/live_call_page.dart';

class ReplayPickerScreen extends StatelessWidget {
  const ReplayPickerScreen({
    super.key,
    this.me,
    this.onSignOut,
    this.languages,
    this.newSitting,
  });

  /// The signed-in account's shop and role (`GET /me`). Null in tests of replay alone.
  final Me? me;
  final VoidCallback? onSignOut;

  /// The agent's starting language, changeable here (not during the call, R7).
  final LanguageController? languages;

  /// Set when the app can reach the token endpoint (contract 3): shows "Start counter".
  final LiveSitting Function()? newSitting;

  @override
  Widget build(BuildContext context) {
    final me = this.me;
    final languages = this.languages;
    final newSitting = this.newSitting;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          newSitting == null ? 'Replay a recorded call' : 'Vocal Vyapar',
          style: SaafType.title,
        ),
        backgroundColor: SaafColors.screen,
        surfaceTintColor: SaafColors.screen,
        actions: [
          if (onSignOut != null)
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout, color: SaafColors.textBody),
              onPressed: onSignOut,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        children: [
          if (me != null) ...[AccountCard(me: me), const SizedBox(height: 12)],
          if (languages != null) ...[
            LanguageRow(languages: languages),
            const SizedBox(height: 16),
          ],
          if (newSitting != null) ...[
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LiveCallPage(
                    newSitting: newSitting,
                    shopName: me?.shopName,
                  ),
                ),
              ),
              icon: const Icon(Icons.mic),
              label: const Text('Start counter'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
            ),
            const SizedBox(height: 24),
            Text('Replay a recorded call', style: SaafType.row),
            const SizedBox(height: 8),
          ],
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
                        ReplayCallPage(replay: replay, shopName: me?.shopName),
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
