// Sample answers for the Ledger API's reads (owner: Dhruv), until contract 2 and the seed exist.
// The same shop and people as the bundled recordings (Sharma Kirana Store, Meena didi, Ravi anna…).
// The amounts are fixed strings, never worked out here (rule 3); the homes label this data as a sample.
import 'dart:async';

import '../account/account_api.dart';
import 'ledger_reads.dart';

class SampleLedgerReads implements LedgerReads {
  SampleLedgerReads({
    required this.role,
    this._now = DateTime.now,
    this.latency = Duration.zero,
  });

  final ShopRole role;
  final DateTime Function() _now;
  final Duration latency;

  static const owner = 'Sharma ji';
  static const helper = 'Ramu';

  @override
  bool get isSample => true;

  @override
  Future<List<LedgerEntry>> todayEntries() async {
    await _wait();
    final all = entries(_now());
    return role == ShopRole.owner
        ? all
        : all.where((e) => e.enteredBy == helper).toList();
  }

  @override
  Future<TodaySummary> todaySummary() async {
    await _wait();
    if (role != ShopRole.owner) {
      throw const LedgerReadException('forbidden');
    }
    return const TodaySummary(
      salesToday: '524.00',
      totalDue: '1520.00',
      customersWithDues: 5,
      cashInDrawer: '414.00',
      creditGiven: '110.00',
      creditRepaid: '0.00',
    );
  }

  Future<void> _wait() =>
      latency == Duration.zero ? Future.value() : Future.delayed(latency);

  /// Today's sample entries, newest first.
  static List<LedgerEntry> entries(DateTime now) {
    DateTime at(int h, int m) => DateTime(now.year, now.month, now.day, h, m);
    return [
      LedgerEntry(
        id: 'txn-0080',
        time: at(11, 40),
        customer: 'Pappu',
        items: const [EntryItem('Rice 5 kg', '1')],
        amount: '350.00',
        payment: PaymentKind.credit,
        enteredBy: helper,
        status: EntryStatus.rejected,
      ),
      LedgerEntry(
        id: 'txn-0078',
        time: at(11, 15),
        customer: 'Khan bhai',
        items: const [EntryItem('Sugar 1 kg', '2')],
        amount: '100.00',
        payment: PaymentKind.credit,
        enteredBy: helper,
        status: EntryStatus.pending,
      ),
      LedgerEntry(
        id: 'txn-0075',
        time: at(10, 58),
        customer: 'Meena didi',
        items: const [EntryItem('Maggi', '2')],
        amount: '28.00',
        payment: PaymentKind.cash,
        enteredBy: owner,
        status: EntryStatus.undone,
      ),
      LedgerEntry(
        id: 'txn-0070',
        time: at(10, 40),
        customer: 'Ravi anna',
        items: const [EntryItem('Parle-G', '2')],
        amount: '20.00',
        payment: PaymentKind.credit,
        enteredBy: helper,
        status: EntryStatus.saved,
      ),
      LedgerEntry(
        id: 'txn-0061',
        time: at(10, 22),
        items: const [EntryItem('Maggi', '4'), EntryItem('Amul butter', '1')],
        amount: '114.00',
        payment: PaymentKind.cash,
        enteredBy: owner,
        status: EntryStatus.saved,
      ),
      LedgerEntry(
        id: 'txn-0042',
        time: at(10, 5),
        customer: 'Meena didi',
        items: const [
          EntryItem('Water bottle', '2'),
          EntryItem('Parle-G', '5'),
        ],
        amount: '90.00',
        payment: PaymentKind.credit,
        enteredBy: helper,
        status: EntryStatus.saved,
      ),
      LedgerEntry(
        id: 'txn-0031',
        time: at(9, 30),
        customer: 'Lakshmi garu',
        items: const [
          EntryItem('Toor dal 1 kg', '2'),
          EntryItem('Oil 1 L', '1'),
        ],
        amount: '300.00',
        payment: PaymentKind.cash,
        enteredBy: owner,
        status: EntryStatus.saved,
      ),
    ];
  }
}
