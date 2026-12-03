// The Ledger API's read side for the homes (owner: Dhruv). Fields are the ones AGENTS.md contract 2
// lists for "Today's entries" (S03, S04, S29) and "Today summary" (S04); paths and JSON names are
// Khushbu's call, so the HTTP client and its parsing come when contract 2 is merged. Money stays
// the decimal string the server sent: the app shows it and adds nothing up (rule 3).
import 'package:flutter/foundation.dart';

abstract interface class LedgerReads {
  /// True for the built-in sample data (no Ledger API yet): the homes say so on screen.
  bool get isSample;

  /// Today's entries for the caller's shop, newest first. The server returns a helper's own
  /// entries only and the owner's whole shop (from the membership, never a request field).
  Future<List<LedgerEntry>> todayEntries();

  /// Owner only.
  Future<TodaySummary> todaySummary();
}

enum PaymentKind {
  cash,
  credit;

  String get label => switch (this) {
    PaymentKind.cash => 'Cash',
    PaymentKind.credit => 'Credit',
  };
}

enum EntryStatus {
  saved,

  /// Held for the owner's approval (contract 4).
  pending,
  rejected,
  undone,
}

@immutable
class EntryItem {
  const EntryItem(this.name, this.qty);

  final String name;

  /// As sent ("2", "1.5").
  final String qty;
}

@immutable
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.time,
    required this.items,
    required this.amount,
    required this.payment,
    required this.enteredBy,
    required this.status,
    this.customer,
  });

  final String id;
  final DateTime time;

  /// Null for a walk-in cash sale.
  final String? customer;
  final List<EntryItem> items;

  /// Decimal string, e.g. "90.00".
  final String amount;
  final PaymentKind payment;

  /// The name of whoever spoke the entry.
  final String enteredBy;
  final EntryStatus status;
}

@immutable
class TodaySummary {
  const TodaySummary({
    required this.salesToday,
    required this.totalDue,
    required this.customersWithDues,
    this.cashInDrawer,
    this.creditGiven,
    this.creditRepaid,
  });

  /// Decimal strings.
  final String salesToday;
  final String totalDue;
  final int customersWithDues;

  /// The S04 canvas's other tiles, not in contract 2 yet: shown only when the server sends them,
  /// never worked out here (rule 3).
  final String? cashInDrawer;
  final String? creditGiven;
  final String? creditRepaid;
}

/// Thrown when a read fails; [code] as in contract 3 (`unreachable`, `unauthenticated`, …).
class LedgerReadException implements Exception {
  const LedgerReadException(this.code);

  final String code;

  @override
  String toString() => 'LedgerReadException($code)';
}
