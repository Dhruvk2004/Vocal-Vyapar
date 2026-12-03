// Approval pushes (contract 4, owner: Dhruv). After sign-in, and whenever FCM hands out a new token,
// the phone registers with `POST /devices {fcm_token}`. A push carries data
// `{type: "approval", approval_id}` with a short notification from the Ledger API. Tapping it, from
// the background or a closed app, opens the approval; one that arrives while the app is open is
// shown in the app instead (Android shows no notification then).
import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../account/account_api.dart';
import '../api/ledger_http.dart';

abstract interface class ApprovalPushes {
  /// Approval ids from tapped notifications, including the one that opened the app.
  Stream<String> get opened;

  /// Approvals pushed while the app is open.
  Stream<ApprovalPush> get arrived;

  /// Asks for notification permission, registers this phone, and starts listening. Safe to call
  /// on every sign-in: it registers again and listens once.
  Future<void> start();
}

@immutable
class ApprovalPush {
  const ApprovalPush({required this.id, this.title, this.body});

  final String id;

  /// The notification text the Ledger API wrote, e.g. "Sita: ₹90 credit to Meena didi, over limit
  /// by ₹40".
  final String? title;
  final String? body;
}

/// The approval id a push carries, if it is an approval push.
String? approvalIdOf(RemoteMessage m) {
  final id = m.data['approval_id'];
  return m.data['type'] == 'approval' && id is String && id.isNotEmpty
      ? id
      : null;
}

class FcmApprovalPushes implements ApprovalPushes {
  FcmApprovalPushes({
    required this.register,
    required this.askPermission,
    required this.token,
    required this.tokenRefresh,
    required this.initialMessage,
    required this.openedApp,
    required this.foreground,
  });

  /// Firebase Cloud Messaging on this phone.
  factory FcmApprovalPushes.firebase({
    required Future<void> Function(String token) register,
  }) {
    final m = FirebaseMessaging.instance;
    return FcmApprovalPushes(
      register: register,
      askPermission: () => m.requestPermission(),
      token: m.getToken,
      tokenRefresh: m.onTokenRefresh,
      initialMessage: m.getInitialMessage,
      openedApp: FirebaseMessaging.onMessageOpenedApp,
      foreground: FirebaseMessaging.onMessage,
    );
  }

  final Future<void> Function(String token) register;
  final Future<void> Function() askPermission;
  final Future<String?> Function() token;
  final Stream<String> tokenRefresh;
  final Future<RemoteMessage?> Function() initialMessage;
  final Stream<RemoteMessage> openedApp;
  final Stream<RemoteMessage> foreground;

  final _opened = StreamController<String>.broadcast();
  final _arrived = StreamController<ApprovalPush>.broadcast();
  bool _listening = false;

  @override
  Stream<String> get opened => _opened.stream;

  @override
  Stream<ApprovalPush> get arrived => _arrived.stream;

  @override
  Future<void> start() async {
    if (!_listening) {
      _listening = true;
      tokenRefresh.listen(_register);
      openedApp.listen(_open);
      foreground.listen((m) {
        final id = approvalIdOf(m);
        if (id == null) return;
        _arrived.add(
          ApprovalPush(
            id: id,
            title: m.notification?.title,
            body: m.notification?.body,
          ),
        );
      });
      // The tap that opened a closed app.
      final first = await initialMessage();
      if (first != null) _open(first);
    }
    try {
      await askPermission();
    } on Object catch (e) {
      debugPrint('notification permission: $e');
    }
    final t = await token();
    if (t != null) await _register(t);
  }

  void _open(RemoteMessage m) {
    final id = approvalIdOf(m);
    if (id != null) _opened.add(id);
  }

  Future<void> _register(String token) async {
    try {
      await register(token);
    } on Object catch (e) {
      // Not fatal: the next sign-in or token refresh tries again.
      debugPrint('POST /devices failed: $e');
    }
  }
}

/// `POST /devices {fcm_token}` on the Ledger API (contract 4). Any 2xx is enough: contract 4
/// names no reply, so an empty body (204) counts as registered.
Future<void> Function(String token) registerDevice(LedgerHttp http) =>
    (token) async {
      try {
        await http.post('/devices', {'fcm_token': token});
      } on AccountApiException catch (e) {
        if (e.status < 200 || e.status >= 300) rethrow;
      }
    };
