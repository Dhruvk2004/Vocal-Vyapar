import 'call_language.dart';

/// Not a browser: nothing to keep it in, so memory (the app uses the file store here).
LanguageStore browserLanguageStore() => MemoryLanguageStore();
