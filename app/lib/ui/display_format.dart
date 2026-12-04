// Display-only formatting (owner: Dhruv). Works on the strings the worker sent: it moves commas
// and drops ".00", it never parses or adds money (AGENTS.md rule 3).
import '../ledger/ledger_reads.dart';

/// Who an entry is about: the customer, "Cash sale" for a walk-in, "Stock in" for a restock.
String entryWho(LedgerEntry e) => switch (e.kind) {
  EntryKind.sale => e.customer ?? 'Cash sale',
  EntryKind.payment => e.customer ?? 'Payment',
  EntryKind.restock => 'Stock in',
};

/// The word after the amount: "cash" or "credit" for a sale, "paid" for a payment. Null for a
/// restock, which shows no money.
String? entryMoneyWord(LedgerEntry e) => switch (e.kind) {
  EntryKind.sale => e.payment?.label.toLowerCase(),
  EntryKind.payment => 'paid',
  EntryKind.restock => null,
};

/// "₹90 credit", "₹200 paid"; null for a restock.
String? entryMoney(LedgerEntry e) {
  final word = entryMoneyWord(e);
  if (word == null) return null;
  return '${formatRupees(e.amount)} $word';
}

/// "Parle-G × 24, Maggi × 2".
String entryItems(LedgerEntry e) =>
    e.items.map((i) => '${i.name} × ${i.qty}').join(', ');

/// "125000.00" → "₹1,25,000", "90.50" → "₹90.50", "-20.00" → "-₹20". Indian digit grouping.
String formatRupees(String amount) {
  var s = amount.trim();
  final negative = s.startsWith('-');
  if (negative) s = s.substring(1);
  final dot = s.indexOf('.');
  var whole = dot == -1 ? s : s.substring(0, dot);
  final fraction = dot == -1 ? '' : s.substring(dot + 1);

  if (whole.length > 3) {
    final lastThree = whole.substring(whole.length - 3);
    var rest = whole.substring(0, whole.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    whole = '${groups.join(',')},$lastThree';
  }
  final tail = fraction.isEmpty || fraction == '00' ? '' : '.$fraction';
  return '${negative ? '-' : ''}₹$whole$tail';
}

/// A reply or tool time: 182 → "0.2 s", 1240 → "1.2 s", 40 → "<0.1 s".
String formatSeconds(int ms) =>
    ms < 50 ? '<0.1 s' : '${(ms / 1000).toStringAsFixed(1)} s';

/// The words the action log uses for each Ledger API tool (contract 2). Unknown tools still show.
String toolLabel(String name) => switch (name) {
  'lookup_customer' => 'Finding customer',
  'lookup_product' => 'Checking items',
  'add_customer' => 'Adding new customer',
  'calculate_total' => 'Adding up the bill',
  'check_rules' => 'Checking rules',
  'commit' => 'Saving',
  'undo_last' => 'Undoing last entry',
  _ =>
    name.isEmpty
        ? 'Working'
        : '${name[0].toUpperCase()}${name.substring(1).replaceAll('_', ' ')}',
};

/// An entry's time on the phone's clock: 09:05 → "9:05 am", 13:40 → "1:40 pm".
String formatClock(DateTime t) {
  final (time, period) = clockParts(t);
  return '${time.startsWith('0') ? time.substring(1) : time} $period';
}

/// The entry rows' time column: "09:40" over a small "am".
(String, String) clockParts(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return ('${h.toString().padLeft(2, '0')}:$m', t.hour < 12 ? 'am' : 'pm');
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// A bill's date and time: "3 Dec 2026, 10:22 am".
String formatBillTime(DateTime t) =>
    '${t.day} ${_months[t.month - 1]} ${t.year}, ${formatClock(t)}';
