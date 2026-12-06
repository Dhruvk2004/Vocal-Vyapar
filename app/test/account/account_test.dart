// The account layer (D24, contract 3): parsing `GET /me`, `PUT /me` and `POST /shops/join`,
// shop-code and name rules, the fake server reading the account from the ID token, and where
// [AccountController] sends the user: sign-in, shop code, "Your name", the app, or a problem page.
// The role always comes from the server.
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
      final api = FakeAccountApi.demo(
        idToken: auth.idToken,
        names: DemoAccounts.names,
      );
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
      api = FakeAccountApi.demo(
        idToken: auth.idToken,
        names: DemoAccounts.names,
      );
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
        // A new email account has no name yet: asked once before the shop opens.
        expect(account.status, AccountStatus.needsName);
        expect(account.me!.role, ShopRole.helper);
        expect(account.me!.shopName, DemoAccounts.shopName);
        expect(await account.saveName('Ravi'), isNull);
        expect(account.status, AccountStatus.ready);
        expect(account.me!.name, 'Ravi');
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
        api: FakeAccountApi.demo(
          idToken: auth.idToken,
          names: DemoAccounts.names,
        ),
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

  group('Your name (contract 3, PUT /me)', () {
    late FakeAuthService auth;
    late FakeAccountApi api;
    late AccountController account;

    setUp(() {
      auth = FakeAuthService.demo();
      api = FakeAccountApi.demo(
        idToken: auth.idToken,
      ); // owner and helper have no name yet
      account = AccountController(auth: auth, api: api);
    });

    test('GET /me: name is read, and null or blank means not given', () {
      Map<String, Object?> me(Object? name) => {
        'user_id': 'u-1',
        'name': name,
        'role': 'helper',
        'shop_id': 's-1',
        'shop_name': 'Sharma Kirana Store',
      };
      expect(Me.fromJson(me('Ramu')).name, 'Ramu');
      expect(Me.fromJson(me(null)).name, isNull);
      expect(Me.fromJson(me('  ')).name, isNull);
      expect(Me.fromJson(me(null)..remove('name')).name, isNull);
    });

    test('name rule: trimmed, 1 to 40 characters as the server counts', () {
      expect(PersonName.normalize('  Ramu  '), 'Ramu');
      expect(PersonName.isValid(''), isFalse);
      expect(PersonName.isValid('A'), isTrue);
      expect(PersonName.isValid('a' * 40), isTrue);
      expect(PersonName.isValid('a' * 41), isFalse);
      expect(PersonName.isValid('रामू'), isTrue);
      // 40 characters outside the BMP are 80 UTF-16 units: still 40 for the server.
      expect(PersonName.isValid('𝐀' * 40), isTrue);
      expect(PersonName.isValid('𝐀' * 41), isFalse);
    });

    test('an owner with no name is asked once, then the shop opens', () async {
      await account.signIn(DemoAccounts.ownerEmail, DemoAccounts.password);
      expect(account.status, AccountStatus.needsName);
      expect(account.me!.role, ShopRole.owner);
      expect(account.me!.shopName, DemoAccounts.shopName);

      expect(await account.saveName('  Mohan Sharma '), isNull);
      expect(account.status, AccountStatus.ready);
      expect(account.me!.name, 'Mohan Sharma', reason: 'sent trimmed');
      expect(account.me!.shopCode, DemoAccounts.shopCode);

      // Saved on the server: the next sign-in goes straight in.
      await account.signOut();
      await account.signIn(DemoAccounts.ownerEmail, DemoAccounts.password);
      expect(account.status, AccountStatus.ready);
      expect(account.me!.name, 'Mohan Sharma');
    });

    test('a saved sign-in with no name yet asks on start', () async {
      await auth.signInWithEmail(
        DemoAccounts.helperEmail,
        DemoAccounts.password,
      );
      await account.start();
      expect(account.status, AccountStatus.needsName);
    });

    test(
      'a blank or too-long name is caught before asking the server',
      () async {
        await account.signIn(DemoAccounts.helperEmail, DemoAccounts.password);
        api.failNext = true; // would fail if the server were asked
        expect(
          await account.saveName('   '),
          AccountController.nameRuleMessage,
        );
        expect(
          await account.saveName('a' * 41),
          AccountController.nameRuleMessage,
        );
        expect(account.status, AccountStatus.needsName);
        expect(
          await account.saveName('Ramu'),
          AccountController.unreachableMessage,
        );
      },
    );

    test(
      'Google sign-in: the server already has the name, no question',
      () async {
        await account.signInWithGoogle();
        expect(account.status, AccountStatus.needsShopCode);
        await account.joinShop(DemoAccounts.shopCode);
        expect(account.status, AccountStatus.ready);
        expect(account.me!.name, DemoAccounts.googleName);
      },
    );

    test('server not answering keeps the screen with a message', () async {
      await account.signIn(DemoAccounts.helperEmail, DemoAccounts.password);
      api.failNext = true;
      expect(
        await account.saveName('Ramu'),
        AccountController.unreachableMessage,
      );
      expect(account.status, AccountStatus.needsName);
      expect(await account.saveName('Ramu'), isNull);
      expect(account.status, AccountStatus.ready);
    });

    test('server refusing the name (422) shows the name rule', () async {
      final refusing = AccountController(
        auth: auth,
        api: _AnswersSetName(api, const AccountApiException(422, 'http_422')),
      );
      await refusing.signIn(DemoAccounts.helperEmail, DemoAccounts.password);
      expect(
        await refusing.saveName('Ramu'),
        AccountController.nameRuleMessage,
      );
      expect(refusing.status, AccountStatus.needsName);
    });

    test('no longer in the shop (404) goes to the shop code', () async {
      final removed = AccountController(
        auth: auth,
        api: _AnswersSetName(api, const AccountApiException(404, 'not_member')),
      );
      await removed.signIn(DemoAccounts.helperEmail, DemoAccounts.password);
      expect(await removed.saveName('Ramu'), isNull);
      expect(removed.status, AccountStatus.needsShopCode);
    });

    test('signed out by the server (401) goes back to sign-in', () async {
      final expired = AccountController(
        auth: auth,
        api: _AnswersSetName(
          api,
          const AccountApiException(401, 'unauthenticated'),
        ),
      );
      await expired.signIn(DemoAccounts.helperEmail, DemoAccounts.password);
      expect(await expired.saveName('Ramu'), isNull);
      expect(expired.status, AccountStatus.signedOut);
      expect(expired.notice, AccountController.signedOutNotice);
      expect(auth.currentUser, isNull);
    });

    test('the fake server checks membership and the name rule too', () async {
      await auth.signUpWithEmail('new@demo.test', 'secret1');
      await expectLater(
        api.setName('Ravi'),
        throwsA(
          isA<AccountApiException>().having(
            (e) => e.code,
            'code',
            'not_member',
          ),
        ),
      );
      await api.joinShop(DemoAccounts.shopCode);
      await expectLater(
        api.setName('  '),
        throwsA(
          isA<AccountApiException>().having((e) => e.status, 'status', 422),
        ),
      );
      expect((await api.setName(' Ravi ')).name, 'Ravi');
    });
  });

  group('create a shop (POST /shops)', () {
    late FakeAuthService auth;
    late FakeAccountApi api;
    late AccountController account;

    setUp(() async {
      auth = FakeAuthService.demo();
      api = FakeAccountApi.demo(idToken: auth.idToken);
      account = AccountController(auth: auth, api: api);
      await account.signUp('gupta@demo.test', 'secret1');
    });

    test('a bad name never reaches the server', () async {
      expect(
        await account.createShop('  '),
        AccountController.shopNameRuleMessage,
      );
      expect(
        await account.createShop('x' * (ShopName.maxLength + 1)),
        AccountController.shopNameRuleMessage,
      );
      expect(account.status, AccountStatus.needsShopCode);
      expect(api.shops.length, 1);
    });

    test('creates, shows the code once, then asks the name', () async {
      expect(await account.createShop('  Gupta General Store '), isNull);
      expect(account.status, AccountStatus.shopCreated);
      expect(account.me!.role, ShopRole.owner);
      expect(account.me!.shopName, 'Gupta General Store');
      expect(account.me!.shopCode, isNot(DemoAccounts.shopCode));
      account.openShop();
      expect(account.status, AccountStatus.needsName);
    });

    test('an account already in a shop is refused', () async {
      await account.createShop('Gupta General Store');
      account.openShop();
      expect(await account.createShop('Second Shop'), isNull);
      expect(account.status, AccountStatus.refused);
      expect(account.notice, contains('One account works in one shop'));
    });

    test('no answer keeps the screen with the reason', () async {
      api.failNext = true;
      expect(
        await account.createShop('Gupta General Store'),
        AccountController.unreachableMessage,
      );
      expect(account.status, AccountStatus.needsShopCode);
    });

    test('a 422 from the server shows the name rule', () async {
      final strict = AccountController(
        auth: auth,
        api: _CreateShopFails(api, const AccountApiException(422, 'http_422')),
      );
      expect(
        await strict.createShop('Gupta General Store'),
        AccountController.shopNameRuleMessage,
      );
    });

    test('two shops get different codes', () async {
      await account.createShop('Gupta General Store');
      final first = account.me!.shopCode;
      await account.signOut();
      await account.signUp('verma@demo.test', 'secret1');
      await account.createShop('Verma Kirana');
      expect(account.me!.shopCode, isNot(first));
      expect(account.me!.shopCode, isNot(DemoAccounts.shopCode));
    });
  });
}

/// The fake server, except `POST /shops` always fails with [error].
class _CreateShopFails implements AccountApi {
  _CreateShopFails(this._api, this.error);

  final AccountApi _api;
  final AccountApiException error;

  @override
  Future<Me> me() => _api.me();

  @override
  Future<JoinResult> joinShop(String code) => _api.joinShop(code);

  @override
  Future<CreateShopResult> createShop(String name) async => throw error;

  @override
  Future<Me> setName(String name) => _api.setName(name);
}

/// The fake server, except `PUT /me` always fails with [error].
class _AnswersSetName implements AccountApi {
  _AnswersSetName(this._api, this.error);

  final AccountApi _api;
  final AccountApiException error;

  @override
  Future<Me> me() => _api.me();

  @override
  Future<JoinResult> joinShop(String code) => _api.joinShop(code);

  @override
  Future<CreateShopResult> createShop(String name) => _api.createShop(name);

  @override
  Future<Me> setName(String name) async => throw error;
}
