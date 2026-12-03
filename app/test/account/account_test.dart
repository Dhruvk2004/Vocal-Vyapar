// The account layer (D24, contract 3): parsing `GET /me` and `POST /shops/join`, shop-code rules,
// the fake server reading the account from the ID token, and where [AccountController] sends the
// user: sign-in, shop code, the app, or a problem page. The role always comes from the server.
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/account/account_controller.dart';
import 'package:vocal_vyapar/account/auth_service.dart';
import 'package:vocal_vyapar/account/fake_account.dart';

void main() {
  group('contract 3 answers', () {
    test('GET /me for an owner carries the shop code', () {
      final me = Me.fromJson({
        'user_id': 'u-1',
        'role': 'owner',
        'shop_id': 's-1',
        'shop_name': 'Sharma Kirana Store',
        'shop_code': 'K7M2QX',
      });
      expect(me.role, ShopRole.owner);
      expect(me.shopName, 'Sharma Kirana Store');
      expect(me.shopCode, 'K7M2QX');
    });

    test('GET /me for a helper has no shop code', () {
      final me = Me.fromJson({
        'user_id': 'u-2',
        'role': 'helper',
        'shop_id': 's-1',
        'shop_name': 'Sharma Kirana Store',
      });
      expect(me.role, ShopRole.helper);
      expect(me.shopCode, isNull);
    });

    test('an unknown role or a missing field is refused', () {
      expect(
        () => Me.fromJson({
          'user_id': 'u-1',
          'role': 'admin',
          'shop_id': 's',
          'shop_name': 'x',
        }),
        throwsFormatException,
      );
      expect(
        () => Me.fromJson({'user_id': 'u-1', 'role': 'owner', 'shop_id': 's'}),
        throwsFormatException,
      );
    });

    test('POST /shops/join answer', () {
      final r = JoinResult.fromJson({
        'shop_id': 's-1',
        'shop_name': 'Sharma Kirana Store',
        'role': 'helper',
      });
      expect(r.role, ShopRole.helper);
      expect(r.shopId, 's-1');
    });
  });

  group('shop code (R4)', () {
    test('six capital letters and digits', () {
      expect(ShopCode.isValid('K7M2QX'), isTrue);
      expect(ShopCode.isValid('K7M2Q'), isFalse);
      expect(ShopCode.isValid('K7M2QXZ'), isFalse);
      expect(ShopCode.isValid('k7m2qx'), isFalse);
      expect(ShopCode.isValid('K7-2QX'), isFalse);
    });

    test('typed spaces and small letters are fixed before sending', () {
      expect(ShopCode.normalize(' k7m 2qx '), 'K7M2QX');
    });
  });

  group('fake server', () {
    test('no ID token: refused as unauthenticated', () async {
      final api = FakeAccountApi.demo(idToken: () async => null);
      await expectLater(
        api.me(),
        throwsA(
          isA<AccountApiException>()
              .having((e) => e.status, 'status', 401)
              .having((e) => e.code, 'code', 'unauthenticated'),
        ),
      );
    });

    test('a forged token is refused', () async {
      final api = FakeAccountApi.demo(idToken: () async => 'u-owner');
      await expectLater(api.me(), throwsA(isA<AccountApiException>()));
    });

    test('too many wrong codes locks joining', () async {
      final auth = FakeAuthService.demo();
      final api = FakeAccountApi.demo(idToken: auth.idToken);
      await auth.signUpWithEmail('new@demo.test', 'secret1');
      for (var i = 0; i < 5; i++) {
        await expectLater(
          api.joinShop('AAAAAA'),
          throwsA(
            isA<AccountApiException>().having(
              (e) => e.code,
              'code',
              'wrong_code',
            ),
          ),
        );
      }
      await expectLater(
        api.joinShop(DemoAccounts.shopCode),
        throwsA(
          isA<AccountApiException>()
              .having((e) => e.status, 'status', 429)
              .having((e) => e.code, 'code', 'too_many_tries'),
        ),
      );
    });
  });

  group('AccountController', () {
    late FakeAuthService auth;
    late FakeAccountApi api;
    late AccountController account;

    setUp(() {
      auth = FakeAuthService.demo();
      api = FakeAccountApi.demo(idToken: auth.idToken);
      account = AccountController(auth: auth, api: api);
    });

    test('starts signed out when nobody signed in before', () async {
      expect(account.status, AccountStatus.starting);
      await account.start();
      expect(account.status, AccountStatus.signedOut);
    });

    test('a saved sign-in goes straight to the shop', () async {
      await auth.signInWithEmail(
        DemoAccounts.ownerEmail,
        DemoAccounts.password,
      );
      await account.start();
      expect(account.status, AccountStatus.ready);
      expect(account.me!.role, ShopRole.owner);
    });

    test('owner signs in: role and shop code come from GET /me', () async {
      await account.start();
      final error = await account.signIn(
        DemoAccounts.ownerEmail,
        DemoAccounts.password,
      );
      expect(error, isNull);
      expect(account.status, AccountStatus.ready);
      expect(account.me!.role, ShopRole.owner);
      expect(account.me!.shopName, DemoAccounts.shopName);
      expect(account.me!.shopCode, DemoAccounts.shopCode);
    });

    test('helper signs in: no shop code', () async {
      await account.signIn(DemoAccounts.helperEmail, DemoAccounts.password);
      expect(account.me!.role, ShopRole.helper);
      expect(account.me!.shopCode, isNull);
    });

    test('wrong password: a message, still signed out', () async {
      await account.start();
      final error = await account.signIn(DemoAccounts.ownerEmail, 'nope');
      expect(error, 'Wrong email or password.');
      expect(account.status, AccountStatus.signedOut);
      expect(auth.currentUser, isNull);
    });

    test('no internet while signing in', () async {
      auth.failNextWith = 'network-request-failed';
      final error = await account.signIn(
        DemoAccounts.ownerEmail,
        DemoAccounts.password,
      );
      expect(error, 'No internet. Check the connection and try again.');
    });

    test('sign-up with an email in use', () async {
      final error = await account.signUp(DemoAccounts.ownerEmail, 'secret1');
      expect(error, startsWith('An account with this email already exists'));
    });

    test('a new account has no shop: asks for the code', () async {
      final error = await account.signUp('new@demo.test', 'secret1');
      expect(error, isNull);
      expect(account.status, AccountStatus.needsShopCode);
      expect(account.me, isNull);
    });

    test(
      'joining with the right code makes a helper, as the server says',
      () async {
        await account.signUp('new@demo.test', 'secret1');
        final error = await account.joinShop(' k7m2qx ');
        expect(error, isNull);
        expect(account.status, AccountStatus.ready);
        expect(account.me!.role, ShopRole.helper);
        expect(account.me!.shopName, DemoAccounts.shopName);
      },
    );

    test('a malformed code is caught before asking the server', () async {
      await account.signUp('new@demo.test', 'secret1');
      final error = await account.joinShop('K7M');
      expect(error, startsWith('Enter the 6-character code'));
      expect(account.status, AccountStatus.needsShopCode);
    });

    test('a wrong code keeps the code screen with a message', () async {
      await account.signUp('new@demo.test', 'secret1');
      final error = await account.joinShop('ZZZZZZ');
      expect(error, 'That code doesn’t match a shop. Check it with the owner.');
      expect(account.status, AccountStatus.needsShopCode);
    });

    test('too many wrong codes', () async {
      await account.signUp('new@demo.test', 'secret1');
      for (var i = 0; i < 5; i++) {
        await account.joinShop('ZZZZZZ');
      }
      final error = await account.joinShop(DemoAccounts.shopCode);
      expect(error, startsWith('Too many wrong codes'));
    });

    test(
      'an account already in a shop is refused (one account, one shop)',
      () async {
        // The owner's account reaching the code screen on another phone.
        await auth.signInWithEmail(
          DemoAccounts.ownerEmail,
          DemoAccounts.password,
        );
        final error = await account.joinShop('ZZZZZZ');
        expect(error, isNull);
        expect(account.status, AccountStatus.refused);
        expect(account.notice, contains('One account works in one shop only'));
      },
    );

    test('Google sign-in with no shop asks for the code', () async {
      final error = await account.signInWithGoogle();
      expect(error, isNull);
      expect(account.status, AccountStatus.needsShopCode);
      expect(account.email, DemoAccounts.googleEmail);
    });

    test('closing the Google sheet changes nothing', () async {
      final auth = FakeAuthService();
      final account = AccountController(
        auth: auth,
        api: FakeAccountApi.demo(idToken: auth.idToken),
      );
      await account.start();
      expect(await account.signInWithGoogle(), isNull);
      expect(account.status, AccountStatus.signedOut);
    });

    test('server unreachable: failed, then Retry opens the shop', () async {
      api.failNext = true;
      await account.signIn(DemoAccounts.ownerEmail, DemoAccounts.password);
      expect(account.status, AccountStatus.failed);
      expect(account.notice, AccountController.unreachableMessage);

      await account.retry();
      expect(account.status, AccountStatus.ready);
    });

    test('server says the token is no good: signed out with a note', () async {
      final api = FakeAccountApi.demo(idToken: () async => 'expired');
      final account = AccountController(auth: auth, api: api);
      await account.signIn(DemoAccounts.ownerEmail, DemoAccounts.password);
      expect(account.status, AccountStatus.signedOut);
      expect(account.notice, 'Please sign in again.');
      expect(auth.currentUser, isNull);
    });

    test('signed out by the server from inside the app', () async {
      await account.signIn(DemoAccounts.ownerEmail, DemoAccounts.password);
      expect(account.status, AccountStatus.ready);
      var changes = 0;
      account.addListener(() => changes++);

      await Future.wait([
        account.signedOutByServer(),
        account.signedOutByServer(),
      ]);
      expect(account.status, AccountStatus.signedOut);
      expect(account.notice, AccountController.signedOutNotice);
      expect(auth.currentUser, isNull);
      expect(changes, 1, reason: 'one refused call can report it twice');
    });

    test('after signing out yourself, a late refusal adds no note', () async {
      await account.signIn(DemoAccounts.ownerEmail, DemoAccounts.password);
      await account.signOut();
      await account.signedOutByServer();
      expect(account.status, AccountStatus.signedOut);
      expect(account.notice, isNull);
    });

    test('password reset never says whether the account exists', () async {
      expect(
        await account.sendPasswordReset('nobody@demo.test'),
        'If nobody@demo.test has an account, a reset link is on its way.',
      );
      expect(
        await account.sendPasswordReset('not-an-email'),
        'That email doesn’t look right.',
      );
    });

    test('sign out', () async {
      await account.signIn(DemoAccounts.ownerEmail, DemoAccounts.password);
      await account.signOut();
      expect(account.status, AccountStatus.signedOut);
      expect(account.me, isNull);
      expect(await auth.idToken(), isNull);
    });

    test('every auth error code has a plain message', () {
      for (final code in [
        'invalid-credential',
        'invalid-email',
        'email-already-in-use',
        'weak-password',
        'user-disabled',
        'too-many-requests',
        'network-request-failed',
        'something-new',
      ]) {
        expect(AuthException(code).message, isNot(contains(code)));
      }
    });
  });
}
