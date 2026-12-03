// The tabs' read loader: loading, a failure naming what didn't load, a failed refresh keeping the
// last answer, and an older, slower answer dropped.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/ledger/ledger_reads.dart';
import 'package:vocal_vyapar/ledger/read_loader.dart';

void main() {
  late List<Completer<int>> answers;
  late ReadLoader<int> loader;

  setUp(() {
    answers = [];
    loader = ReadLoader(
      () {
        final c = Completer<int>();
        answers.add(c);
        return c.future;
      },
      isSample: false,
      what: 'the credit list',
    );
  });

  test('loads', () async {
    final l = loader.load();
    expect(loader.loading, isTrue);
    answers.last.complete(7);
    await l;
    expect(loader.loading, isFalse);
    expect(loader.value, 7);
    expect(loader.problem, isNull);
  });

  test('a failure names what didn’t load', () async {
    final l = loader.load();
    answers.last.completeError(Exception('500'));
    await l;
    expect(loader.value, isNull);
    expect(
      loader.problem,
      'Couldn’t load the credit list. Pull down to try again.',
    );
  });

  test('a failed refresh keeps the last answer', () async {
    var l = loader.load();
    answers.last.complete(7);
    await l;
    l = loader.load();
    answers.last.completeError(const LedgerReadException('unreachable'));
    await l;
    expect(loader.value, 7);
    expect(loader.problem, contains('Can’t reach the server'));
  });

  test('an older, slower answer is dropped', () async {
    final first = loader.load();
    final second = loader.load();
    answers[1].complete(2);
    await second;
    answers[0].complete(1);
    await first;
    expect(loader.value, 2);
  });
}
