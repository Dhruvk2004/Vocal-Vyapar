// Sign-in (D24), owner: Dhruv. The app talks to this interface only; P1 runs on
// [FakeAuthService], P2 plugs Firebase Authentication in behind the same calls. Error codes are
// Firebase's, so the screens and their messages stay the same when the real one arrives.
abstract interface class AuthService {
  /// The signed-in account, or null when signed out.
  AuthUser? get currentUser;

  Future<AuthUser> signInWithEmail(String email, String password);

  /// Email + password sign-up. The new account belongs to no shop yet (`GET /me` → `not_member`).
  Future<AuthUser> signUpWithEmail(String email, String password);

  /// Continue with Google. Null when the user closed the Google sheet.
  Future<AuthUser?> signInWithGoogle();

  Future<void> sendPasswordReset(String email);

  Future<void> signOut();

  /// The ID token sent as `Authorization: Bearer …` on every Ledger API call (R4).
  /// Null when signed out.
  Future<String?> idToken();
}

class AuthUser {
  const AuthUser({required this.uid, required this.email});

  final String uid;
  final String email;
}

/// A sign-in failure, with Firebase Auth's error code.
class AuthException implements Exception {
  const AuthException(this.code);

  /// `invalid-credential`, `invalid-email`, `email-already-in-use`, `weak-password`,
  /// `user-disabled`, `too-many-requests`, `network-request-failed`, …
  final String code;

  /// What the screen says. Never says which half of a wrong email/password was wrong.
  String get message => switch (code) {
    'invalid-credential' ||
    'wrong-password' ||
    'user-not-found' => 'Wrong email or password.',
    'invalid-email' => 'That email doesn’t look right.',
    'email-already-in-use' =>
      'An account with this email already exists. Sign in instead.',
    'weak-password' => 'Use at least 6 characters for the password.',
    'user-disabled' => 'This account is switched off.',
    'too-many-requests' => 'Too many tries. Wait a minute and try again.',
    'network-request-failed' =>
      'No internet. Check the connection and try again.',
    'popup-blocked' =>
      'The browser blocked the Google window. Allow pop-ups for this site and try again.',
    _ => 'Couldn’t sign in. Try again.',
  };

  @override
  String toString() => 'AuthException($code)';
}
