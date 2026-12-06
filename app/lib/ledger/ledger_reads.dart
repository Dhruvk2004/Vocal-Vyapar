// The Ledger API's read side for the homes (owner: Dhruv): "Today's entries" (S03, S04, S29),
// "Today summary" (S04), "Credit list" (S26), "Stock list" (S27) and "Bill" (S23). The JSON is
// contract 2's (backend/app/schemas/reads.py), read by the `fromJson` constructors here;
// [HttpLedgerReads] sends the calls. Money stays the decimal string the server sent: the app shows
// it and adds nothing up (rule 3). Times arrive with their offset and are shown in phone time.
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

  /// Owner only: one customer's statement (S28), every line that moved their due, oldest first.
  Future<CustomerStatement> statement(String customerId);
}

enum PaymentKind {
  cash,
  credit;

  /// Null stays null: a restock has no payment.
  static PaymentKind? parse(Object? value) => switch (value) {
    null => null,
    'cash' => cash,
    'credit' => credit,
    _ => throw FormatException('Unknown payment: $value'),
  };

  String get label => switch (this) {
    PaymentKind.cash => 'Cash',
    PaymentKind.credit => 'Credit',
  };
}

/// What an entry is (contract 2): a sale, a customer paying back, or stock coming in.
enum EntryKind {
  sale,
  payment,
  restock;

  static EntryKind parse(Object? value) => switch (value) {
    'sale' => sale,
    'payment' => payment,
    'restock' => restock,
    _ => throw FormatException('Unknown entry kind: $value'),
  };
}

enum EntryStatus {
  saved,

  /// Held for the owner's approval (contract 4).
  pending,
  rejected,

  /// Held, and the owner didn't answer in 2 minutes (R10): not saved.
  expired,
  undone;

  static EntryStatus parse(Object? value) => switch (value) {
    'saved' => saved,
    'pending' => pending,
    'rejected' => rejected,
    'expired' => expired,
    'undone' => undone,
    _ => throw FormatException('Unknown entry status: $value'),
  };
}

@immutable
class EntryItem {
  const EntryItem(this.name, this.qty);

  factory EntryItem.fromJson(Map<String, Object?> json) =>
      EntryItem(_text(json, 'name'), _count(json, 'qty'));

  final String name;

  /// Shown as text; a whole number in contract 2.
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
    this.kind = EntryKind.sale,
    this.customer,
    this.approvalId,
  });

  factory LedgerEntry.fromJson(Map<String, Object?> json) => LedgerEntry(
    id: _text(json, 'id'),
    kind: EntryKind.parse(json['kind']),
    time: _time(json, 'time'),
    customer: json['customer'] as String?,
    items: _list(json, 'items', EntryItem.fromJson),
    amount: _money(json, 'amount'),
    payment: PaymentKind.parse(json['payment']),
    enteredBy: _text(json, 'entered_by'),
    status: EntryStatus.parse(json['status']),
    approvalId: json['approval_id'] as String?,
  );

  /// The entry's txn id, or the approval id while it is held, rejected or expired.
  final String id;
  final EntryKind kind;
  final DateTime time;

  /// Null for a walk-in cash sale.
  final String? customer;
  final List<EntryItem> items;

  /// Decimal string, e.g. "90.00": the sale total or the payment received; "0.00" for a restock.
  final String amount;

  /// Cash or credit for a sale, cash for a payment, null for a restock.
  final PaymentKind? payment;

  /// The name of whoever spoke the entry ("Owner" or "Helper" until they give one).
  final String enteredBy;
  final EntryStatus status;

  /// A pending entry's approval (contract 4), so the owner can open it from the list.
  final String? approvalId;

  /// Only a saved sale has a bill (S23).
  bool get hasBill => kind == EntryKind.sale && status == EntryStatus.saved;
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

  factory TodaySummary.fromJson(Map<String, Object?> json) => TodaySummary(
    salesToday: _money(json, 'sales_today'),
    totalDue: _money(json, 'total_due'),
    customersWithDues: _int(json, 'customers_with_dues'),
    cashInDrawer: _money(json, 'cash_in_drawer'),
    creditGiven: _money(json, 'credit_given'),
    creditRepaid: _money(json, 'credit_repaid'),
  );

  /// Decimal strings.
  final String salesToday;
  final String totalDue;
  final int customersWithDues;

  /// The S04 canvas's other tiles: shown only when the server sends them, never worked out here
  /// (rule 3). Contract 2 always sends them; the sample may not.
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

  factory CreditList.fromJson(Map<String, Object?> json) => CreditList(
    totalDue: _money(json, 'total_due'),
    customersWithDues: _int(json, 'customers_with_dues'),
    overLimit: _int(json, 'over_limit'),
    customers: _list(json, 'customers', CreditCustomer.fromJson),
  );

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
    this.id,
    required this.name,
    required this.due,
    required this.limit,
    this.overBy,
    this.receivedToday,
  });

  factory CreditCustomer.fromJson(Map<String, Object?> json) => CreditCustomer(
    id: json['id'] as String?,
    name: _text(json, 'name'),
    due: _money(json, 'due'),
    limit: _money(json, 'limit'),
    overBy: _maybeMoney(json, 'over_by'),
    receivedToday: _maybeMoney(json, 'received_today'),
  );

  /// For the customer's statement (S28). Null only in old sample data.
  final String? id;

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
enum StockStatus {
  ok,
  low,
  out;

  static StockStatus parse(Object? value) => switch (value) {
    'ok' => ok,
    'low' => low,
    'out' => out,
    _ => throw FormatException('Unknown stock status: $value'),
  };
}

/// S27: one product.
@immutable
class StockItem {
  const StockItem({
    required this.name,
    required this.left,
    required this.reorderLevel,
    required this.status,
  });

  factory StockItem.fromJson(Map<String, Object?> json) => StockItem(
    name: _text(json, 'name'),
    left: _count(json, 'left', allowNegative: true),
    reorderLevel: _count(json, 'reorder_level', allowNegative: true),
    status: StockStatus.parse(json['status']),
  );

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

  factory BillItem.fromJson(Map<String, Object?> json) => BillItem(
    name: _text(json, 'name'),
    qty: _count(json, 'qty'),
    unitPrice: _money(json, 'unit_price'),
    lineTotal: _money(json, 'line_total'),
  );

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

  factory Bill.fromJson(Map<String, Object?> json) => Bill(
    shopName: _text(json, 'shop_name'),
    time: _time(json, 'time'),
    enteredBy: _text(json, 'entered_by'),
    items: _list(json, 'items', BillItem.fromJson),
    total: _money(json, 'total'),
    payment:
        PaymentKind.parse(json['payment']) ??
        (throw const FormatException('Missing payment')),
    customer: json['customer'] as String?,
    previousDue: _maybeMoney(json, 'previous_due'),
    thisCredit: _maybeMoney(json, 'this_credit'),
    totalDue: _maybeMoney(json, 'total_due'),
  );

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

/// S28: one line of a customer's statement. Money as decimal strings from the server.
@immutable
class StatementLine {
  const StatementLine({
    required this.time,
    required this.kind,
    required this.amount,
    required this.items,
    required this.enteredBy,
    required this.runningDue,
    this.approvedBy,
  });

  factory StatementLine.fromJson(Map<String, Object?> json) => StatementLine(
    time: _time(json, 'time'),
    kind: _text(json, 'kind'),
    amount: _money(json, 'amount'),
    items: _list(
      json,
      'items',
      (i) => EntryItem(_text(i, 'name'), _count(i, 'qty')),
    ),
    enteredBy: _text(json, 'entered_by'),
    approvedBy: json['approved_by'] as String?,
    runningDue: _money(json, 'running_due'),
  );

  final DateTime time;

  /// `opening`, `sale`, `payment` or `undo`, as the server sent it.
  final String kind;
  final String amount;
  final List<EntryItem> items;
  final String enteredBy;
  final String? approvedBy;

  /// What the customer owed after this line.
  final String runningDue;
}

/// S28: a customer's statement, every line that moved their due, oldest first.
@immutable
class CustomerStatement {
  const CustomerStatement({
    required this.name,
    required this.due,
    required this.limit,
    required this.lines,
  });

  factory CustomerStatement.fromJson(Map<String, Object?> json) =>
      CustomerStatement(
        name: _text(json, 'name'),
        due: _money(json, 'due'),
        limit: _money(json, 'limit'),
        lines: _list(json, 'lines', StatementLine.fromJson),
      );

  final String name;
  final String due;
  final String limit;
  final List<StatementLine> lines;
}

/// Thrown when a read fails; [code] as in contract 3 (`unreachable`, `unauthenticated`, …).
class LedgerReadException implements Exception {
  const LedgerReadException(this.code);

  final String code;

  @override
  String toString() => 'LedgerReadException($code)';
}

// Reading contract 2's JSON. Anything missing or of the wrong type is a FormatException, which
// [HttpLedgerReads] reports as `bad_response`; the screens never crash on a bad answer.

String _text(Map<String, Object?> json, String key) => switch (json[key]) {
  final String s when s.isNotEmpty => s,
  _ => throw FormatException('Missing $key'),
};

final _decimal = RegExp(r'^-?\d+\.\d{2}$');

/// Money is a decimal string with two places ("90.00"), shown as sent (rule 3).
String _money(Map<String, Object?> json, String key) {
  final value = _text(json, key);
  if (!_decimal.hasMatch(value)) throw FormatException('Not money: $key');
  return value;
}

String? _maybeMoney(Map<String, Object?> json, String key) =>
    json[key] == null ? null : _money(json, key);

int _int(Map<String, Object?> json, String key) => switch (json[key]) {
  final int n => n,
  _ => throw FormatException('Missing $key'),
};

/// A whole-number count as the text the screens show. Quantities are 1 or more; stock can be
/// below zero when more was sold than was on record.
String _count(
  Map<String, Object?> json,
  String key, {
  bool allowNegative = false,
}) {
  final n = _int(json, key);
  if (!allowNegative && n < 1) throw FormatException('Bad $key: $n');
  return '$n';
}

/// An ISO time with its offset, shown in the phone's time (the shop's, in India).
DateTime _time(Map<String, Object?> json, String key) =>
    DateTime.parse(_text(json, key)).toLocal();

List<T> _list<T>(
  Map<String, Object?> json,
  String key,
  T Function(Map<String, Object?>) item,
) => switch (json[key]) {
  final List<Object?> list => [
    for (final e in list)
      e is Map<String, Object?> ? item(e) : throw FormatException('Bad $key'),
  ],
  _ => throw FormatException('Missing $key'),
};
