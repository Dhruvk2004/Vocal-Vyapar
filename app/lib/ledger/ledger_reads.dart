// The Ledger API's read side for the homes (owner: Dhruv). Fields are the ones AGENTS.md contract 2
// lists for "Today's entries" (S03, S04, S29), "Today summary" (S04), "Credit list" (S26), "Stock
// list" (S27) and "Bill" (S23); paths and JSON names are Khushbu's call, so the HTTP client and its
// parsing come when contract 2 is merged. Money stays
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

  /// Owner only: who owes what (S26).
  Future<CreditList> creditList();

  /// Owner only: every product and how much is left (S27).
  Future<List<StockItem>> stockList();

  /// One saved sale's bill (S23), owner or helper; `not_found` for an entry with no bill.
  Future<Bill> bill(String entryId);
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
    this.approvalId,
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

  /// A pending entry's approval (contract 4), so the owner can open it from the list. Not in
  /// contract 2's entry fields yet.
  final String? approvalId;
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

/// S26: the shop's credit, and each customer who owes.
@immutable
class CreditList {
  const CreditList({
    required this.totalDue,
    required this.customersWithDues,
    required this.overLimit,
    required this.customers,
  });

  /// A decimal string.
  final String totalDue;
  final int customersWithDues;

  /// How many customers are over their credit limit.
  final int overLimit;
  final List<CreditCustomer> customers;
}

@immutable
class CreditCustomer {
  const CreditCustomer({
    required this.name,
    required this.due,
    required this.limit,
    this.overBy,
    this.receivedToday,
  });

  final String name;

  /// Decimal strings, as the server sent them.
  final String due;
  final String limit;

  /// Set when the due is over the limit.
  final String? overBy;

  /// Set when the customer paid something back today.
  final String? receivedToday;
}

/// From the server; the app never compares quantities itself.
enum StockStatus { ok, low, out }

/// S27: one product.
@immutable
class StockItem {
  const StockItem({
    required this.name,
    required this.left,
    required this.reorderLevel,
    required this.status,
  });

  final String name;

  /// As the server sent it: a whole count or a decimal (loose goods); below zero when more was
  /// sold than the shop had on record.
  final String left;
  final String reorderLevel;
  final StockStatus status;

  /// Sold more than was on record: the owner should count it again.
  bool get oversold => left.trim().startsWith('-');
}

/// S23: one line of a bill. Money as decimal strings.
@immutable
class BillItem {
  const BillItem({
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.lineTotal,
  });

  final String name;
  final String qty;
  final String unitPrice;
  final String lineTotal;
}

/// S23: a saved sale as the customer sees it, with their dues after it. Money as decimal strings
/// from the server; the app adds nothing up (rule 3).
@immutable
class Bill {
  const Bill({
    required this.shopName,
    required this.time,
    required this.enteredBy,
    required this.items,
    required this.total,
    required this.payment,
    this.customer,
    this.previousDue,
    this.thisCredit,
    this.totalDue,
  });

  final String shopName;
  final DateTime time;
  final String enteredBy;
  final List<BillItem> items;
  final String total;
  final PaymentKind payment;

  /// Null for a walk-in cash sale, which has no dues.
  final String? customer;

  /// What the customer owed before this sale.
  final String? previousDue;

  /// Set on a credit sale.
  final String? thisCredit;

  /// What the customer owes now.
  final String? totalDue;
}

/// Thrown when a read fails; [code] as in contract 3 (`unreachable`, `unauthenticated`, …).
class LedgerReadException implements Exception {
  const LedgerReadException(this.code);

  final String code;

  @override
  String toString() => 'LedgerReadException($code)';
}
