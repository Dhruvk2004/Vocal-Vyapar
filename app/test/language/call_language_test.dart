// The agent's starting language (S31, contract 3): the codes sent to the token route, keeping the
// pick on the phone, and never blocking the app when the phone can't keep it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/language/call_language.dart';

class _BrokenStore implements LanguageStore {
  @override
  Future<CallLanguage?> read() => Future.error(const FileSystemException('no'));

  @override
  Future<void> write(CallLanguage language) =>
      Future.error(const FileSystemException('no'));
}

void main() {
  test('the four codes contract 3 accepts, in picker order', () {
    expect(CallLanguage.values.map((l) => l.code), ['hi', 'ta', 'te', 'en']);
    for (final l in CallLanguage.values) {
      expect(CallLanguage.fromCode(l.code), l);
    }
    expect(CallLanguage.fromCode('mr'), isNull);
    expect(CallLanguage.fromCode(null), isNull);
  });

  test('each name is in its own script', () {
    expect(CallLanguage.hi.nativeName, 'हिन्दी');
    expect(CallLanguage.ta.nativeName, 'தமிழ்');
    expect(CallLanguage.te.nativeName, 'తెలుగు');
  });

  group('FileLanguageStore', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('lang'));
    tearDown(() => dir.delete(recursive: true));

    test('nothing kept yet', () async {
      expect(await FileLanguageStore(() async => dir).read(), isNull);
    });

    test('keeps the pick across app starts', () async {
      await FileLanguageStore(() async => dir).write(CallLanguage.te);
      expect(await FileLanguageStore(() async => dir).read(), CallLanguage.te);
      expect(
        File('${dir.path}/${FileLanguageStore.fileName}').readAsStringSync(),
        'te',
      );
    });

    test('creates the folder if it is missing', () async {
      final nested = Directory('${dir.path}/a/b');
      await FileLanguageStore(() async => nested).write(CallLanguage.ta);
      expect(
        await FileLanguageStore(() async => nested).read(),
        CallLanguage.ta,
      );
    });

    test('an unknown code in the file asks again', () async {
      File('${dir.path}/${FileLanguageStore.fileName}').writeAsStringSync('xx');
      expect(await FileLanguageStore(() async => dir).read(), isNull);
    });
  });

  group('LanguageController', () {
    test('loads what was kept', () async {
      final c = LanguageController(MemoryLanguageStore(CallLanguage.ta));
      expect(c.loaded, isFalse);
      await c.load();
      expect(c.loaded, isTrue);
      expect(c.language, CallLanguage.ta);
    });

    test('choose keeps it', () async {
      final store = MemoryLanguageStore();
      final c = LanguageController(store);
      await c.load();
      expect(c.language, isNull);
      await c.choose(CallLanguage.en);
      expect(c.language, CallLanguage.en);
      expect(await store.read(), CallLanguage.en);
    });

    test('a phone that cannot keep it still works for this run', () async {
      final c = LanguageController(_BrokenStore());
      await c.load();
      expect(c.loaded, isTrue);
      expect(c.language, isNull);
      await c.choose(CallLanguage.hi);
      expect(c.language, CallLanguage.hi);
    });
  });
}
