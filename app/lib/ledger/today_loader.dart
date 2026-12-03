// What the homes show for today (owner: Dhruv): the entries list, and for the owner the summary.
// Loaded when a home opens, on pull to refresh and on coming back from the counter (G7). A failed
// refresh keeps what was already on screen.
import 'package:flutter/foundation.dart';

import '../account/account_api.dart';
import 'ledger_reads.dart';

class TodayLoader extends ChangeNotifier {
  TodayLoader(this._reads, {required this.role});

  final LedgerReads _reads;
  final ShopRole role;

  bool get isSample => _reads.isSample;

  List<LedgerEntry>? _entries;
  List<LedgerEntry>? get entries => _entries;

  TodaySummary? _summary;
  TodaySummary? get summary => _summary;

  bool _loading = false;
  bool get loading => _loading;

  /// Why the last load failed, while nothing older is on screen to keep.
  String? _problem;
  String? get problem => _problem;

  int _run = 0;
  bool _disposed = false;

  Future<void> load() async {
    final run = ++_run;
    _loading = true;
    _notify();
    try {
      // Both at once; Future.wait catches a failure from either.
      final got = await Future.wait<Object>([
        _reads.todayEntries(),
        if (role == ShopRole.owner) _reads.todaySummary(),
      ]);
      if (run != _run) return;
      _entries = got[0] as List<LedgerEntry>;
      _summary = got.length > 1 ? got[1] as TodaySummary : null;
      _problem = null;
    } on LedgerReadException catch (e) {
      if (run != _run) return;
      _problem = readProblem(e.code);
    } on Object {
      if (run != _run) return;
      _problem = readProblem('');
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

String readProblem(
  String code, {
  String what = 'today’s entries',
}) => switch (code) {
  'unreachable' =>
    'Can’t reach the server. Check the internet and pull down to try again.',
  'unauthenticated' => 'You’ve been signed out. Sign in again.',
  _ => 'Couldn’t load $what. Pull down to try again.',
};
