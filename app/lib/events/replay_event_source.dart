// Replay mode (owner: Dhruv): plays a recorded contract-1 file with the gaps between its `ts` values,
// so every screen state can be shown and tested before the agent worker exists.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../contracts/agent_event.dart';
import 'agent_event_source.dart';

/// Recordings bundled with the app (`assets/replays/`). Each passes `contracts/check_events.py`.
enum Replay {
  sampleSale('sample_sale', 'Helper credit sale, barge-in, owner approves'),
  undo('undo', 'Owner cash sale, then undo'),
  approvalRejected('approval_rejected', 'Helper credit sale, owner rejects'),
  approvalExpired(
    'approval_expired',
    'Helper credit sale, no answer in 2 minutes',
  ),
  reconnecting('reconnecting', 'Reconnect while waiting for the owner'),
  newCustomer('new_customer', 'Tamil: new customer added during the sale'),
  payment('payment', 'Telugu: customer pays off part of their due'),
  restock('restock', 'English: owner adds stock'),
  errors('errors', 'Recoverable error, then one that ends the session');

  const Replay(this.fileName, this.label);

  final String fileName;
  final String label;

  String get assetPath => 'assets/replays/$fileName.jsonl';

  Future<List<AgentEvent>> load([AssetBundle? bundle]) async =>
      parseRecording(await (bundle ?? rootBundle).loadString(assetPath));
}

/// Parses a `.jsonl` recording: one contract-1 event per line, blank lines skipped.
/// Throws [FormatException] naming the line for anything outside contract 1.
List<AgentEvent> parseRecording(String jsonl) {
  final events = <AgentEvent>[];
  final lines = const LineSplitter().convert(jsonl);
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].trim().isEmpty) continue;
    try {
      events.add(
        AgentEvent.fromJson(jsonDecode(lines[i]) as Map<String, dynamic>),
      );
    } on Object catch (e) {
      throw FormatException('Recording line ${i + 1}: $e');
    }
  }
  return events;
}

typedef Wait = Future<void> Function(Duration gap);

Future<void> _realWait(Duration gap) => Future<void>.delayed(gap);

class ReplayEventSource implements AgentEventSource {
  /// [speed] 2.0 plays twice as fast. A gap longer than [maxGap] (such as a 2-minute approval
  /// expiry) is cut to [maxGap] before [speed] applies. [wait] is replaced in tests.
  ReplayEventSource(
    List<AgentEvent> recording, {
    this.speed = 1.0,
    this.maxGap = const Duration(seconds: 8),
    Wait? wait,
  }) : recording = List.unmodifiable(recording),
       _wait = wait ?? _realWait {
    if (speed <= 0) throw ArgumentError.value(speed, 'speed', 'must be > 0');
  }

  final List<AgentEvent> recording;
  final double speed;
  final Duration maxGap;
  final Wait _wait;
  final StreamController<AgentEvent> _out = StreamController.broadcast();

  /// Bumped by every start and stop, so a stopped playback never sends another event.
  int _run = 0;
  Future<void>? _playing;

  @override
  Stream<AgentEvent> get events => _out.stream;

  bool get isPlaying => _playing != null;

  /// The pause before event [i], from the recording's own timestamps.
  Duration gapBefore(int i) {
    if (i <= 0) return Duration.zero;
    var gap = recording[i].ts.difference(recording[i - 1].ts);
    if (gap.isNegative) gap = Duration.zero;
    if (gap > maxGap) gap = maxGap;
    return Duration(microseconds: (gap.inMicroseconds / speed).round());
  }

  /// Plays from the first event. A second call while playing returns the same playback.
  @override
  Future<void> start() {
    if (_out.isClosed) throw StateError('ReplayEventSource is disposed');
    final current = _playing;
    if (current != null) return current;
    final done = _play(++_run);
    _playing = done;
    done.whenComplete(() {
      if (identical(_playing, done)) _playing = null;
    }).ignore();
    return done;
  }

  Future<void> _play(int run) async {
    for (var i = 0; i < recording.length; i++) {
      final gap = gapBefore(i);
      if (gap > Duration.zero) await _wait(gap);
      if (run != _run || _out.isClosed) return;
      _out.add(recording[i]);
    }
  }

  @override
  Future<void> stop() async {
    _run++;
    _playing = null;
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _out.close();
  }
}
