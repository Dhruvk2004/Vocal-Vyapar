// The starting language kept by the browser (owner: Dhruv). The phone keeps it in a file
// ([FileLanguageStore]); a browser has no such folder, so the web build keeps it in localStorage.
// Everywhere else this falls back to memory, which is never used: the app picks by platform.
export 'browser_language_store_stub.dart'
    if (dart.library.js_interop) 'browser_language_store_web.dart';
