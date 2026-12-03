// One Ledger API read for a screen (owner: Dhruv): loading, the answer, and why it failed while
// nothing older is on screen. A failed refresh keeps the last answer; a late, older answer is
// dropped. The homes' Today list has its own loader (two reads at once); the other tabs use this.
import 'package:flutter/foundation.dart';

import 'ledger_reads.dart';
import 'today_loader.dart';

class ReadLoader<T> extends ChangeNotifier {
  ReadLoader(this._read, {required this.isSample, required this.what});

  final Future<T> Function() _read;
  final bool isSample;

  /// What failed to load, in the problem text ("the credit list").
  final String what;

  T? _value;
  T? get value => _value;

  bool _loading = false;
  bool get loading => _loading;

  String? _problem;
  String? get problem => _problem;

  int _run = 0;
  bool _disposed = false;

  Future<void> load() async {
    final run = ++_run;
    _loading = true;
    _notify();
    try {
      final got = await _read();
      if (run != _run) return;
      _value = got;
      _problem = null;
    } on LedgerReadException catch (e) {
      if (run != _run) return;
      _problem = readProblem(e.code, what: what);
    } on Object {
      if (run != _run) return;
      _problem = readProblem('', what: what);
    }
    _loading = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
