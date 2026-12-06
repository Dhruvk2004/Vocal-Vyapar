// Sample answers for the Ledger API's reads (owner: Dhruv), until contract 2 and the seed exist.
// The same shop and people as the bundled recordings (Sharma Kirana Store, Meena didi, Ravi anna…).
// The amounts are fixed strings, never worked out here (rule 3); the homes label this data as a sample.
import 'dart:async';

import '../account/account_api.dart';
import 'approvals.dart';
import 'ledger_reads.dart';

class SampleLedgerReads implements LedgerReads {
  SampleLedgerReads({
    required this.role,
    this._now = DateTime.now,
    this.latency = Duration.zero,
    this.approvals,
  });

  final ShopRole role;

  /// The sample approvals: a held entry shows the owner's answer once given.
  final SampleApprovals? approvals;
  final DateTime Function() _now;
  final Duration latency;

  static const owner = 'Sharma ji';
  static const helper = 'Ramu';

  @override
  bool get isSample => true;

  @override
  Future<List<LedgerEntry>> todayEntries() async {
    await _wait();
    final all = [for (final e in entries(_now())) _answered(e)];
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
      cashInDrawer: '514.00',
      creditGiven: '110.00',
      creditRepaid: '100.00',
    );
  }

  LedgerEntry _answered(LedgerEntry e) {
    final id = e.approvalId;
    final approvals = this.approvals;
    if (id == null || approvals == null) return e;
    final status = switch (approvals.statusOf(id)) {
      ApprovalStatus.pending => EntryStatus.pending,
      ApprovalStatus.approved => EntryStatus.saved,
      ApprovalStatus.rejected => EntryStatus.rejected,
      ApprovalStatus.expired => EntryStatus.expired,
    };
    return LedgerEntry(
      id: e.id,
      kind: e.kind,
      time: e.time,
      customer: e.customer,
      items: e.items,
      amount: e.amount,
      payment: e.payment,
      enteredBy: e.enteredBy,
      status: status,
      approvalId: status == EntryStatus.pending ? id : null,
    );
  }

  @override
  Future<CreditList> creditList() async {
    await _wait();
    if (role != ShopRole.owner) {
      throw const LedgerReadException('forbidden');
    }
    return credit;
  }

  /// Pappu is over his limit (his credit sale today was rejected); Khan bhai paid ₹100 back.
  static const credit = CreditList(
    totalDue: '1520.00',
    customersWithDues: 5,
    overLimit: 1,
    customers: [
      CreditCustomer(
        name: 'Pappu',
        due: '650.00',
        limit: '500.00',
        overBy: '150.00',
      ),
      CreditCustomer(name: 'Lakshmi garu', due: '340.00', limit: '600.00'),
      CreditCustomer(name: 'Meena didi', due: '240.00', limit: '1000.00'),
      CreditCustomer(
        name: 'Khan bhai',
        due: '210.00',
        limit: '250.00',
        receivedToday: '100.00',
      ),
      CreditCustomer(name: 'Ravi anna', due: '80.00', limit: '300.00'),
    ],
  );

  @override
  Future<List<StockItem>> stockList() async {
    await _wait();
    if (role != ShopRole.owner) {
      throw const LedgerReadException('forbidden');
    }
    return stock;
  }

  /// Amul Taaza oversold by one; water bottles and Maggi below their reorder level.
  static const stock = [
    StockItem(
      name: 'Parle-G',
      left: '25',
      reorderLevel: '10',
      status: StockStatus.ok,
    ),
    StockItem(
      name: 'Water bottle 1L',
      left: '4',
      reorderLevel: '6',
      status: StockStatus.low,
    ),
    StockItem(
      name: 'Rice 5 kg',
      left: '12',
      reorderLevel: '4',
      status: StockStatus.ok,
    ),
    StockItem(
      name: 'Amul Taaza 500ml',
      left: '-1',
      reorderLevel: '6',
      status: StockStatus.out,
    ),
    StockItem(
      name: 'Tata Namak 1kg',
      left: '9',
      reorderLevel: '4',
      status: StockStatus.ok,
    ),
    StockItem(
      name: 'Maggi',
      left: '5',
      reorderLevel: '6',
      status: StockStatus.low,
    ),
    StockItem(
      name: 'Sugar 1 kg',
      left: '15',
      reorderLevel: '5',
      status: StockStatus.ok,
    ),
    StockItem(
      name: 'Lays',
      left: '20',
      reorderLevel: '8',
      status: StockStatus.ok,
    ),
  ];

  @override
  Future<Bill> bill(String entryId) async {
    await _wait();
    final now = _now();
    final entry = entries(now).where((e) => e.id == entryId).firstOrNull;
    final bill = bills(now)[entryId];
    // A helper sees only their own sales, as on their home.
    if (entry == null ||
        bill == null ||
        _answered(entry).status != EntryStatus.saved ||
        (role != ShopRole.owner && entry.enteredBy != helper)) {
      throw const LedgerReadException('not_found');
    }
    return bill;
  }

  @override
  Future<CustomerStatement> statement(String customerId) async {
    await _wait();
    final now = _now();
    StatementLine line(
      int daysAgo,
      String kind,
      String amount,
      String due, [
      List<EntryItem> items = const [],
    ]) => StatementLine(
      time: now.subtract(Duration(days: daysAgo)),
      kind: kind,
      amount: amount,
      items: items,
      enteredBy: 'Pannalal',
      runningDue: due,
    );
    return CustomerStatement(
      name: 'Meena didi',
      due: '640.00',
      limit: '600.00',
      lines: [
        line(10, 'opening', '550.00', '550.00'),
        line(2, 'sale', '90.00', '640.00', const [
          EntryItem('Water bottle 1 L', '2'),
          EntryItem('Parle-G', '5'),
        ]),
      ],
    );
  }

  static const shopName = 'Sharma Kirana Store';

  /// The bills of today's sample sales that can be saved, by entry id. Dues match the credit list.
  static Map<String, Bill> bills(DateTime now) {
    final byId = {for (final e in entries(now)) e.id: e};
    Bill of(
      String id,
      List<BillItem> items, {
      String? previousDue,
      String? thisCredit,
      String? totalDue,
    }) {
      final e = byId[id]!;
      return Bill(
        shopName: shopName,
        time: e.time,
        enteredBy: e.enteredBy,
        customer: e.customer,
        items: items,
        total: e.amount,
        payment: e.payment!, // the sample's bills are all sales
        previousDue: previousDue,
        thisCredit: thisCredit,
        totalDue: totalDue,
      );
    }

    return {
      'txn-0078': of(
        'txn-0078',
        const [
          BillItem(
            name: 'Sugar 1 kg',
            qty: '2',
            unitPrice: '50.00',
            lineTotal: '100.00',
          ),
        ],
        previousDue: '210.00',
        thisCredit: '100.00',
        totalDue: '310.00',
      ),
      'txn-0070': of(
        'txn-0070',
        const [
          BillItem(
            name: 'Parle-G',
            qty: '2',
            unitPrice: '10.00',
            lineTotal: '20.00',
          ),
        ],
        previousDue: '60.00',
        thisCredit: '20.00',
        totalDue: '80.00',
      ),
      'txn-0061': of('txn-0061', const [
        BillItem(
          name: 'Maggi',
          qty: '4',
          unitPrice: '14.00',
          lineTotal: '56.00',
        ),
        BillItem(
          name: 'Amul butter',
          qty: '1',
          unitPrice: '58.00',
          lineTotal: '58.00',
        ),
      ]),
      'txn-0042': of(
        'txn-0042',
        const [
          BillItem(
            name: 'Water bottle',
            qty: '2',
            unitPrice: '20.00',
            lineTotal: '40.00',
          ),
          BillItem(
            name: 'Parle-G',
            qty: '5',
            unitPrice: '10.00',
            lineTotal: '50.00',
          ),
        ],
        previousDue: '150.00',
        thisCredit: '90.00',
        totalDue: '240.00',
      ),
      'txn-0031': of(
        'txn-0031',
        const [
          BillItem(
            name: 'Toor dal 1 kg',
            qty: '2',
            unitPrice: '110.00',
            lineTotal: '220.00',
          ),
          BillItem(
            name: 'Oil 1 L',
            qty: '1',
            unitPrice: '80.00',
            lineTotal: '80.00',
          ),
        ],
        previousDue: '340.00',
        totalDue: '340.00',
      ),
    };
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
        approvalId: SampleApprovals.khanBhai,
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
