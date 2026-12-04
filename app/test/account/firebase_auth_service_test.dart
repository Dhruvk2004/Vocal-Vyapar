// Real sign-in (D24) on a mocked Firebase: each call reaches Firebase with the right arguments,
// Firebase's error codes come back as the same AuthException codes the screens already show, and
// the Google path, sign-out and the ID token behave. Plus the stand-in Ledger API used until
// contract 3 is deployed (owner by uid, R21).
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/account/auth_service.dart';
import 'package:vocal_vyapar/account/fake_account.dart';
import 'package:vocal_vyapar/account/firebase_auth_service.dart';

class _Auth extends Mock implements fb.FirebaseAuth {}

class _User extends Mock implements fb.User {}

class _Credential extends Mock implements fb.UserCredential {}

class _Google extends Mock implements GoogleSignIn {}

class _Account extends Mock implements GoogleSignInAccount {}

class _Tokens implements GoogleIdTokens {
  _Tokens(this.token);

  String? token;
  int signOuts = 0;
  bool failSignOut = false;

  @override
  Future<String?> pick() async => token;

  @override
  Future<void> signOut() async {
    signOuts++;
    if (failSignOut) throw StateError('no Google session');
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(fb.GoogleAuthProvider.credential(idToken: 'x'));
    registerFallbackValue(fb.GoogleAuthProvider());
  });

  late _Auth auth;
  late _Tokens google;
  late FirebaseAuthService service;

  _User user(String uid, String? email) {
    final u = _User();
    when(() => u.uid).thenReturn(uid);
    when(() => u.email).thenReturn(email);
    return u;
  }

  _Credential credentialFor(fb.User? u) {
    final c = _Credential();
    when(() => c.user).thenReturn(u);
    return c;
  }

  setUp(() {
    auth = _Auth();
    google = _Tokens('google-id-token');
    service = FirebaseAuthService(auth: auth, google: google);
  });

  group('current user', () {
    test('null when signed out', () {
      when(() => auth.currentUser).thenReturn(null);
      expect(service.currentUser, isNull);
    });

    test('uid and email from Firebase; a missing email is empty', () {
      final noEmail = user('uid-1', null);
      when(() => auth.currentUser).thenReturn(noEmail);
      expect(service.currentUser!.uid, 'uid-1');
      expect(service.currentUser!.email, '');
    });

    test('restore waits for Firebase to load the saved sign-in', () async {
      final saved = user('uid-saved', 'owner@shop.in');
      when(
        () => auth.authStateChanges(),
      ).thenAnswer((_) => Stream.value(saved));
      when(() => auth.currentUser).thenReturn(saved);
      final restored = await FirebaseAuthService.restore(
        auth: auth,
        google: google,
      );
      expect(restored.currentUser!.uid, 'uid-saved');
      verify(() => auth.authStateChanges()).called(1);
    });
  });

  group('email and password', () {
    test('sign-in trims the email and returns the account', () async {
      final ravi = credentialFor(user('uid-2', 'ravi@shop.in'));
      when(
        () => auth.signInWithEmailAndPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer((_) async => ravi);
      final signedIn = await service.signInWithEmail(
        '  ravi@shop.in ',
        'secret1',
      );
      expect(signedIn.uid, 'uid-2');
      verify(
        () => auth.signInWithEmailAndPassword(
          email: 'ravi@shop.in',
          password: 'secret1',
        ),
      ).called(1);
    });

    test(
      'a wrong password keeps Firebase’s code and the same message',
      () async {
        when(
          () => auth.signInWithEmailAndPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(fb.FirebaseAuthException(code: 'invalid-credential'));
        await expectLater(
          service.signInWithEmail('ravi@shop.in', 'nope'),
          throwsA(
            isA<AuthException>()
                .having((e) => e.code, 'code', 'invalid-credential')
                .having(
                  (e) => e.message,
                  'message',
                  'Wrong email or password.',
                ),
          ),
        );
      },
    );

    test('sign-up creates the account; a taken email says so', () async {
      final created = credentialFor(user('uid-3', 'new@shop.in'));
      when(
        () => auth.createUserWithEmailAndPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer((_) async => created);
      expect(
        (await service.signUpWithEmail('new@shop.in', 'secret1')).uid,
        'uid-3',
      );

      when(
        () => auth.createUserWithEmailAndPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenThrow(fb.FirebaseAuthException(code: 'email-already-in-use'));
      await expectLater(
        service.signUpWithEmail('new@shop.in', 'secret1'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            'email-already-in-use',
          ),
        ),
      );
    });

    test(
      'an answer without a user is an error, not a silent sign-in',
      () async {
        final empty = credentialFor(null);
        when(
          () => auth.signInWithEmailAndPassword(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async => empty);
        await expectLater(
          service.signInWithEmail('ravi@shop.in', 'secret1'),
          throwsA(
            isA<AuthException>().having(
              (e) => e.code,
              'code',
              'internal-error',
            ),
          ),
        );
      },
    );

    test('password reset trims the email and maps errors', () async {
      when(
        () => auth.sendPasswordResetEmail(email: any(named: 'email')),
      ).thenAnswer((_) async {});
      await service.sendPasswordReset(' ravi@shop.in ');
      verify(
        () => auth.sendPasswordResetEmail(email: 'ravi@shop.in'),
      ).called(1);

      when(
        () => auth.sendPasswordResetEmail(email: any(named: 'email')),
      ).thenThrow(fb.FirebaseAuthException(code: 'invalid-email'));
      await expectLater(
        service.sendPasswordReset('nope'),
        throwsA(
          isA<AuthException>().having((e) => e.code, 'code', 'invalid-email'),
        ),
      );
    });
  });

  group('Continue with Google', () {
    test('the Google ID token signs in to Firebase', () async {
      final viaGoogle = credentialFor(user('uid-g', 'shop@gmail.com'));
      when(
        () => auth.signInWithCredential(any()),
      ).thenAnswer((_) async => viaGoogle);
      final signedIn = await service.signInWithGoogle();
      expect(signedIn!.uid, 'uid-g');
      final sent =
          verify(() => auth.signInWithCredential(captureAny())).captured.single
              as fb.OAuthCredential;
      expect(sent.idToken, 'google-id-token');
      expect(sent.providerId, 'google.com');
    });

    test('closing the Google sheet is no sign-in and no error', () async {
      google.token = null;
      expect(await service.signInWithGoogle(), isNull);
      verifyNever(() => auth.signInWithCredential(any()));
    });

    test('Firebase refusing the Google account keeps its code', () async {
      when(
        () => auth.signInWithCredential(any()),
      ).thenThrow(fb.FirebaseAuthException(code: 'user-disabled'));
      await expectLater(
        service.signInWithGoogle(),
        throwsA(
          isA<AuthException>().having((e) => e.code, 'code', 'user-disabled'),
        ),
      );
    });
  });

  group('Continue with Google on the web: Firebase\'s popup', () {
    late FirebaseAuthService webService;

    setUp(() {
      webService = FirebaseAuthService(auth: auth, google: google, web: true);
    });

    test('the popup signs in; the plugin sheet is never used', () async {
      when(
        () => auth.signInWithPopup(any()),
      ).thenAnswer((_) async => credentialFor(user('uid-w', 'shop@gmail.com')));
      google.token = null; // the sheet would say "closed"
      final signedIn = await webService.signInWithGoogle();
      expect(signedIn!.uid, 'uid-w');
      final provider =
          verify(() => auth.signInWithPopup(captureAny())).captured.single
              as fb.GoogleAuthProvider;
      expect(provider.providerId, 'google.com');
      verifyNever(() => auth.signInWithCredential(any()));
    });

    for (final code in [
      'popup-closed-by-user',
      'cancelled-popup-request',
      'user-cancelled',
    ]) {
      test('$code is no sign-in and no error', () async {
        when(
          () => auth.signInWithPopup(any()),
        ).thenThrow(fb.FirebaseAuthException(code: code));
        expect(await webService.signInWithGoogle(), isNull);
      });
    }

    test('a blocked popup keeps its code', () async {
      when(
        () => auth.signInWithPopup(any()),
      ).thenThrow(fb.FirebaseAuthException(code: 'popup-blocked'));
      await expectLater(
        webService.signInWithGoogle(),
        throwsA(
          isA<AuthException>().having((e) => e.code, 'code', 'popup-blocked'),
        ),
      );
    });

    test('sign-out is Firebase only, no plugin call', () async {
      when(() => auth.signOut()).thenAnswer((_) async {});
      await webService.signOut();
      expect(google.signOuts, 0);
      verify(() => auth.signOut()).called(1);
    });
  });

  group('Google plugin', () {
    late _Google plugin;
    late GoogleSignInTokens tokens;

    setUp(() {
      plugin = _Google();
      when(() => plugin.initialize()).thenAnswer((_) async {});
      tokens = GoogleSignInTokens(plugin);
    });

    test('returns the picked account’s ID token, initialising once', () async {
      final account = _Account();
      when(
        () => account.authentication,
      ).thenReturn(const GoogleSignInAuthentication(idToken: 'tok'));
      when(() => plugin.authenticate()).thenAnswer((_) async => account);
      expect(await tokens.pick(), 'tok');
      expect(await tokens.pick(), 'tok');
      verify(() => plugin.initialize()).called(1);
    });

    test('cancelled or interrupted is null', () async {
      for (final code in [
        GoogleSignInExceptionCode.canceled,
        GoogleSignInExceptionCode.interrupted,
      ]) {
        when(
          () => plugin.authenticate(),
        ).thenThrow(GoogleSignInException(code: code));
        expect(await tokens.pick(), isNull);
      }
    });

    test('a set-up problem is an AuthException with a google- code', () async {
      when(() => plugin.authenticate()).thenThrow(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.clientConfigurationError,
        ),
      );
      await expectLater(
        tokens.pick(),
        throwsA(
          isA<AuthException>()
              .having((e) => e.code, 'code', 'google-clientConfigurationError')
              .having(
                (e) => e.message,
                'message',
                'Couldn’t sign in. Try again.',
              ),
        ),
      );
    });
  });

  group('sign-out and the ID token', () {
    test('signs out of Google and Firebase', () async {
      when(() => auth.signOut()).thenAnswer((_) async {});
      await service.signOut();
      expect(google.signOuts, 1);
      verify(() => auth.signOut()).called(1);
    });

    test('a Google sign-out failure still signs out of Firebase', () async {
      google.failSignOut = true;
      when(() => auth.signOut()).thenAnswer((_) async {});
      await service.signOut();
      verify(() => auth.signOut()).called(1);
    });

    test('no token when signed out; the user’s token when signed in', () async {
      when(() => auth.currentUser).thenReturn(null);
      expect(await service.idToken(), isNull);

      final u = user('uid-4', 'a@b.in');
      when(() => u.getIdToken()).thenAnswer((_) async => 'firebase-jwt');
      when(() => auth.currentUser).thenReturn(u);
      expect(await service.idToken(), 'firebase-jwt');
    });

    test('a token refresh failure is an AuthException', () async {
      final u = user('uid-5', 'a@b.in');
      when(
        () => u.getIdToken(),
      ).thenThrow(fb.FirebaseAuthException(code: 'network-request-failed'));
      when(() => auth.currentUser).thenReturn(u);
      await expectLater(
        service.idToken(),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            'network-request-failed',
          ),
        ),
      );
    });
  });

  group('stand-in Ledger API (until contract 3 is deployed)', () {
    String? uid;
    String? token;
    late FakeAccountApi api;

    setUp(() {
      uid = null;
      token = null;
      api = FakeAccountApi.standIn(
        idToken: () async => token,
        callerUid: () => uid,
        ownerUid: 'uid-owner',
      );
    });

    test('the owner is found by uid (R21)', () async {
      uid = 'uid-owner';
      token = 'jwt';
      final me = await api.me();
      expect(me.role, ShopRole.owner);
      expect(me.shopCode, DemoAccounts.shopCode);
    });

    test('anyone else is not a member, then joins as a helper', () async {
      uid = 'uid-ravi';
      token = 'jwt';
      await expectLater(
        api.me(),
        throwsA(
          isA<AccountApiException>().having(
            (e) => e.code,
            'code',
            'not_member',
          ),
        ),
      );
      final joined = await api.joinShop(DemoAccounts.shopCode);
      expect(joined.role, ShopRole.helper);
      expect((await api.me()).role, ShopRole.helper);
    });

    test('no token or no user is unauthenticated', () async {
      await expectLater(
        api.me(),
        throwsA(
          isA<AccountApiException>().having((e) => e.status, 'status', 401),
        ),
      );
      token = 'jwt';
      await expectLater(
        api.me(),
        throwsA(
          isA<AccountApiException>().having((e) => e.status, 'status', 401),
        ),
      );
    });

    test('no owner uid given: nobody is the owner', () async {
      final noOwner = FakeAccountApi.standIn(
        idToken: () async => 'jwt',
        callerUid: () => 'uid-owner',
      );
      await expectLater(
        noOwner.me(),
        throwsA(
          isA<AccountApiException>().having(
            (e) => e.code,
            'code',
            'not_member',
          ),
        ),
      );
    });
  });
}
