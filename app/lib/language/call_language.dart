// The language the agent starts the call in (S31, D8), owner: Dhruv. Picked once on this phone
// and sent as `language` to `POST /livekit/token` (contract 3). It is only where the agent
// starts: the shopkeeper can switch language mid-sentence and the app never resets or blocks
// for it (J1). No language chip during the call (R7). App text stays English.
import 'dart:io';

import 'package:flutter/foundation.dart';

enum CallLanguage {
  hi('hi', 'हिन्दी', 'Hindi', 'Hindi and Hinglish'),
  ta('ta', 'தமிழ்', 'Tamil', 'Tamil and Tanglish'),
  te('te', 'తెలుగు', 'Telugu', 'Telugu'),
  en('en', 'English', 'English', 'English');

  const CallLanguage(this.code, this.nativeName, this.englishName, this.covers);

  /// The value contract 3 sends: `hi`, `ta`, `te` or `en`.
  final String code;

  /// The name in its own script, as the shopkeeper reads it.
  final String nativeName;
  final String englishName;

  /// What the agent understands when it starts in this language (D8).
  final String covers;

  static CallLanguage? fromCode(String? code) {
    for (final l in values) {
      if (l.code == code) return l;
    }
    return null;
  }
}

/// Where the pick is kept on the phone.
abstract interface class LanguageStore {
  /// Null when nothing was picked yet (or what was kept is unreadable).
  Future<CallLanguage?> read();
  Future<void> write(CallLanguage language);
}

class MemoryLanguageStore implements LanguageStore {
  MemoryLanguageStore([this._language]);

  CallLanguage? _language;

  @override
  Future<CallLanguage?> read() async => _language;

  @override
  Future<void> write(CallLanguage language) async => _language = language;
}

/// Keeps the code in a small file in the app's private folder. Survives sign-out: it belongs to
/// the phone, not the account.
class FileLanguageStore implements LanguageStore {
  FileLanguageStore(this.folder);

  /// The app's private folder (`getApplicationSupportDirectory` in the app).
  final Future<Directory> Function() folder;

  static const fileName = 'call_language';

  Future<File> get _file async => File('${(await folder()).path}/$fileName');

  @override
  Future<CallLanguage?> read() async {
    final file = await _file;
    if (!await file.exists()) return null;
    return CallLanguage.fromCode((await file.readAsString()).trim());
  }

  @override
  Future<void> write(CallLanguage language) async {
    final file = await _file;
    await file.parent.create(recursive: true);
    await file.writeAsString(language.code, flush: true);
  }
}

class LanguageController extends ChangeNotifier {
  LanguageController(this.store);

  final LanguageStore store;

  bool _loaded = false;

  /// False until the kept pick has been read (splash until then).
  bool get loaded => _loaded;

  CallLanguage? _language;

  /// Null until the shopkeeper picks one on this phone.
  CallLanguage? get language => _language;

  Future<void> load() async {
    try {
      _language = await store.read();
    } catch (e) {
      // An unreadable file just means asking again.
      debugPrint('Language pick unreadable: $e');
      _language = null;
    }
    _loaded = true;
    notifyListeners();
  }

  /// Takes effect at once; if the phone can't keep it, it still holds for this run.
  Future<void> choose(CallLanguage language) async {
    _language = language;
    notifyListeners();
    try {
      await store.write(language);
    } catch (e) {
      debugPrint('Language pick not kept: $e');
    }
  }
}
