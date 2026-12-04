// Firebase on the web build (owner: Dhruv). Android reads android/app/google-services.json; a
// browser has no such file, so the web app's config comes in at build time from the gitignored
// app/firebase_web.json (`--dart-define-from-file=firebase_web.json`), the same rule (G14).
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

const _apiKey = String.fromEnvironment('FIREBASE_WEB_API_KEY');
const _appId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
const _senderId = String.fromEnvironment('FIREBASE_WEB_SENDER_ID');
const _projectId = String.fromEnvironment('FIREBASE_WEB_PROJECT_ID');
const _authDomain = String.fromEnvironment('FIREBASE_WEB_AUTH_DOMAIN');
const _storageBucket = String.fromEnvironment('FIREBASE_WEB_STORAGE_BUCKET');

/// The options [Firebase.initializeApp] needs in a browser; null on a phone, where the
/// google-services plugin supplies them.
FirebaseOptions? webFirebaseOptions() {
  if (!kIsWeb) return null;
  if (_apiKey.isEmpty || _appId.isEmpty || _projectId.isEmpty) {
    throw StateError(
      'Web build without Firebase config: build with '
      '--dart-define-from-file=firebase_web.json',
    );
  }
  return const FirebaseOptions(
    apiKey: _apiKey,
    appId: _appId,
    messagingSenderId: _senderId,
    projectId: _projectId,
    authDomain: _authDomain,
    storageBucket: _storageBucket,
  );
}
