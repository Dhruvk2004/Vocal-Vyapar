import 'package:web/web.dart' as web;

import 'call_language.dart';

LanguageStore browserLanguageStore() => _LocalStorageLanguageStore();

/// One key in this site's localStorage. Like the phone's file, it belongs to the browser, not
/// the account, so it survives sign-out.
class _LocalStorageLanguageStore implements LanguageStore {
  static const key = 'vv.call_language';

  @override
  Future<CallLanguage?> read() async {
    final code = web.window.localStorage.getItem(key);
    return code == null ? null : CallLanguage.fromCode(code.trim());
  }

  @override
  Future<void> write(CallLanguage language) async =>
      web.window.localStorage.setItem(key, language.code);
}
