// Fakes shared by the call tests: the LiveKit room link, the mic prompt, the token route and
// the room's data feed.
import 'dart:async';
import 'dart:convert';

import 'package:vocal_vyapar/call/call_room.dart';
import 'package:vocal_vyapar/call/call_token.dart';
import 'package:vocal_vyapar/call/mic_permission.dart';
import 'package:vocal_vyapar/events/live_event_source.dart';
import 'package:vocal_vyapar/language/call_language.dart';

class FakeLink implements RoomLink {
  final calls = <String>[];
  final _events = StreamController<RoomLinkEvent>.broadcast(sync: true);

  /// Set to hold connect() open until the test completes it.
  Completer<void>? connectGate;
  Object? connectError;
  Object? micError;
  bool disposed = false;

  void emit(RoomLinkEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  @override
  Stream<RoomLinkEvent> get events => _events.stream;

  @override
  Future<void> connect(String url, String token) async {
    calls.add('connect $url');
    if (connectGate != null) await connectGate!.future;
    if (connectError != null) throw connectError!;
  }

  @override
  Future<void> setMicEnabled(bool enabled) async {
    calls.add('mic $enabled');
    if (micError != null) throw micError!;
  }

  @override
  Future<void> disconnect() async => calls.add('disconnect');

  @override
  Future<void> dispose() async {
    disposed = true;
    await _events.close();
  }
}

class FakeMic implements MicPermission {
  FakeMic(this.answer);

  MicAccess answer;
  Object? error;
  Completer<void>? gate;
  int asked = 0;
  int settingsOpened = 0;

  @override
  Future<MicAccess> request() async {
    asked++;
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
    return answer;
  }

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

class FakeTokens implements CallTokenApi {
  final asked = <CallLanguage>[];
  Object? error;
  Completer<void>? gate;

  @override
  Future<CallToken> token(CallLanguage language) async {
    asked.add(language);
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
    return CallToken(
      url: 'wss://vv.livekit.cloud',
      token: 'jwt-${asked.length}',
      room: 'vv-shop-user-${asked.length}',
    );
  }
}

class FakeFeed implements RoomFeed {
  FakeFeed(this.log);

  final List<String> log;
  final _items = StreamController<RoomFeedItem>.broadcast(sync: true);
  bool disposed = false;

  @override
  Stream<RoomFeedItem> get items => _items.stream;

  /// One worker message, as it arrives on `agent-events`.
  void send(String line) => _items.add(
    RoomData(
      topic: agentEventsTopic,
      payload: utf8.encode(line),
      senderIdentity: 'agent-vv',
      sender: SenderKind.agent,
    ),
  );

  @override
  Future<void> dispose() async {
    disposed = true;
    log.add('feed closed');
    await _items.close();
  }
}
