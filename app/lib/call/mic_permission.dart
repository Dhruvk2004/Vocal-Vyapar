// Microphone permission for the counter call (owner: Dhruv). The app asks before it joins a
// room; a "no" the phone remembers ([MicAccess.blocked]) can only be undone in Settings.
import 'package:permission_handler/permission_handler.dart';

enum MicAccess {
  granted,

  /// The user said no this time; asking again shows the system prompt again.
  denied,

  /// The phone won't show the prompt again (said no twice, or a policy blocks it). Only the
  /// app's page in Settings can turn the mic back on.
  blocked,
}

abstract interface class MicPermission {
  /// Shows the system prompt when the phone still allows it, and returns the answer.
  Future<MicAccess> request();

  /// Opens this app's page in the phone's Settings. False when the phone couldn't open it.
  Future<bool> openSettings();
}

class SystemMicPermission implements MicPermission {
  const SystemMicPermission();

  @override
  Future<MicAccess> request() async =>
      micAccessFrom(await Permission.microphone.request());

  @override
  Future<bool> openSettings() => openAppSettings();
}

MicAccess micAccessFrom(PermissionStatus status) => switch (status) {
  PermissionStatus.granted ||
  PermissionStatus.limited ||
  PermissionStatus.provisional => MicAccess.granted,
  PermissionStatus.denied => MicAccess.denied,
  PermissionStatus.permanentlyDenied ||
  PermissionStatus.restricted => MicAccess.blocked,
};
