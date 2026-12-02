// The pure parts of the mic permission and the LiveKit link: how the phone's answers map to
// MicAccess, why a room closed, and the voice settings the counter asks for.
import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:vocal_vyapar/call/call_room.dart';
import 'package:vocal_vyapar/call/livekit_room_link.dart';
import 'package:vocal_vyapar/call/mic_permission.dart';

void main() {
  test('every permission answer maps to granted, denied or blocked', () {
    expect(micAccessFrom(PermissionStatus.granted), MicAccess.granted);
    expect(micAccessFrom(PermissionStatus.limited), MicAccess.granted);
    expect(micAccessFrom(PermissionStatus.provisional), MicAccess.granted);
    expect(micAccessFrom(PermissionStatus.denied), MicAccess.denied);
    expect(
      micAccessFrom(PermissionStatus.permanentlyDenied),
      MicAccess.blocked,
    );
    expect(micAccessFrom(PermissionStatus.restricted), MicAccess.blocked);
  });

  test('disconnect reasons map to what the screen can say', () {
    expect(roomDropFrom(DisconnectReason.roomDeleted), RoomDrop.serverEnded);
    expect(roomDropFrom(DisconnectReason.serverShutdown), RoomDrop.serverEnded);
    expect(
      roomDropFrom(DisconnectReason.duplicateIdentity),
      RoomDrop.signedInElsewhere,
    );
    expect(roomDropFrom(DisconnectReason.participantRemoved), RoomDrop.removed);
    expect(roomDropFrom(DisconnectReason.disconnected), RoomDrop.network);
    expect(
      roomDropFrom(DisconnectReason.signalingConnectionFailure),
      RoomDrop.network,
    );
    expect(roomDropFrom(DisconnectReason.joinFailure), RoomDrop.network);
    expect(roomDropFrom(DisconnectReason.stateMismatch), RoomDrop.network);
    expect(roomDropFrom(null), RoomDrop.unknown);
    expect(roomDropFrom(DisconnectReason.unknown), RoomDrop.unknown);
  });

  test(
    'the counter mic turns on echo cancellation, noise suppression and auto gain',
    () {
      expect(counterVoice.echoCancellation, isTrue);
      expect(counterVoice.noiseSuppression, isTrue);
      expect(counterVoice.autoGainControl, isTrue);
      expect(counterVoice.highPassFilter, isTrue);
      expect(counterVoice.stopAudioCaptureOnMute, isTrue);
    },
  );

  test('the room uses those settings, audio on the loudspeaker', () {
    expect(counterRoomOptions.defaultAudioCaptureOptions, same(counterVoice));
    expect(counterRoomOptions.defaultAudioOutputOptions.speakerOn, isTrue);
    expect(counterRoomOptions.adaptiveStream, isFalse);
    expect(counterRoomOptions.dynacast, isFalse);
  });
}
