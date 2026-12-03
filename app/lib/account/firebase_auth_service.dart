// Real sign-in (D24), owner: Dhruv: Firebase Authentication behind [AuthService], so the screens
// and the controller are the same ones P1 tested on the fake. Email + password and Continue with
// Google; the Firebase ID token goes on every Ledger API and token call (R4).
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:google_sign_in/google_sign_in.dart';

import 'auth_service.dart';

/// Hands out a Google ID token for Firebase to check. Behind an interface so tests need no
/// Google sheet.
abstract interface class GoogleIdTokens {
  /// Shows the Google account sheet. Null when the user closes it.
  Future<String?> pick();

  Future<void> signOut();
}

/// [GoogleIdTokens] from the google_sign_in plugin. On Android the web client id comes from
/// google-services.json (the `default_web_client_id` resource), so nothing is passed here.
class GoogleSignInTokens implements GoogleIdTokens {
  GoogleSignInTokens([GoogleSignIn? google])
    : _google = google ?? GoogleSignIn.instance;

  final GoogleSignIn _google;
  Future<void>? _ready;

  Future<void> _init() => _ready ??= _google.initialize();

  @override
  Future<String?> pick() async {
    await _init();
    try {
      final account = await _google.authenticate();
      return account.authentication.idToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      throw AuthException('google-${e.code.name}');
    }
  }

  @override
  Future<void> signOut() async {
    await _init();
    await _google.signOut();
  }
}

class FirebaseAuthService implements AuthService {
  FirebaseAuthService({fb.FirebaseAuth? auth, GoogleIdTokens? google})
    : _auth = auth ?? fb.FirebaseAuth.instance,
      _google = google ?? GoogleSignInTokens();

  /// Waits for Firebase to restore a saved sign-in, so [currentUser] is right on the first read.
  static Future<FirebaseAuthService> restore({
    fb.FirebaseAuth? auth,
    GoogleIdTokens? google,
  }) async {
    final service = FirebaseAuthService(auth: auth, google: google);
    await service._auth.authStateChanges().first;
    return service;
  }

  final fb.FirebaseAuth _auth;
  final GoogleIdTokens _google;

  static AuthUser _user(fb.User user) =>
      AuthUser(uid: user.uid, email: user.email ?? '');

  /// Runs a Firebase call and turns its errors into [AuthException] with the same code.
  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on fb.FirebaseAuthException catch (e) {
      throw AuthException(e.code);
    }
  }

  static AuthUser _signedIn(fb.UserCredential credential) {
    final user = credential.user;
    if (user == null) throw const AuthException('internal-error');
    return _user(user);
  }

  @override
  AuthUser? get currentUser {
    final user = _auth.currentUser;
    return user == null ? null : _user(user);
  }

  @override
  Future<AuthUser> signInWithEmail(String email, String password) =>
      _guard(() async {
        final credential = await _auth.signInWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
        return _signedIn(credential);
      });

  @override
  Future<AuthUser> signUpWithEmail(String email, String password) =>
      _guard(() async {
        final credential = await _auth.createUserWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
        return _signedIn(credential);
      });

  @override
  Future<AuthUser?> signInWithGoogle() => _guard(() async {
    final idToken = await _google.pick();
    if (idToken == null) return null;
    final credential = await _auth.signInWithCredential(
      fb.GoogleAuthProvider.credential(idToken: idToken),
    );
    return _signedIn(credential);
  });

  @override
  Future<void> sendPasswordReset(String email) =>
      _guard(() => _auth.sendPasswordResetEmail(email: email.trim()));

  @override
  Future<void> signOut() async {
    // Forget the Google account too, so the next Continue with Google asks again.
    try {
      await _google.signOut();
    } on Object {
      // Not signed in with Google, or the plugin is unavailable: Firebase sign-out still counts.
    }
    await _auth.signOut();
  }

  /// Firebase refreshes the token itself when it is about to expire.
  @override
  Future<String?> idToken() => _guard(() async {
    return _auth.currentUser?.getIdToken();
  });
}
