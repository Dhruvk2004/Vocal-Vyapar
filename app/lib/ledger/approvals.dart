// The owner's side of the approval loop (contract 4, owner: Dhruv): load a held sale and approve or
// reject it. Routes are settled (`GET /approvals/{id}`, `POST /approvals/{id}/decision`); the detail
// fields are the ones AGENTS.md contract 2 lists for S20, and their JSON names are Khushbu's call,
// so the HTTP side comes with contract 2. Money stays the decimal strings the server sent (rule 3).
import 'package:flutter/foundation.dart';

abstract interface class Approvals {
  /// True for the built-in sample (no Ledger API yet): the screen says so.
  bool get isSample;

  /// Owner only. The held sale, why, and who asked.
  Future<ApprovalDetail> fetch(String id);

  /// Owner only, no reason (R11). Answers the approval's status after the decision: `approved` or
  /// `rejected`, or `expired` when the 2 minutes ran out first (R10).
  Future<ApprovalStatus> decide(String id, Decision decision);
}

enum Decision { approve, reject }

enum ApprovalStatus { pending, approved, rejected, expired }

/// Why `check_rules` held a helper's sale (contract 4).
enum HoldReason {
  creditOverLimit('Over credit limit'),
  unusualRate('Price looks unusual'),
  unknownCustomer('New customer');

  const HoldReason(this.label);

  final String label;
}

@immutable
class ApprovalItem {
  const ApprovalItem({
    required this.name,
    required this.qty,
    this.unitPrice,
    this.lineTotal,
  });

  final String name;
  final String qty;

  /// Decimal strings.
  final String? unitPrice;
  final String? lineTotal;
}

/// S20: everything the owner needs to say yes or no.
@immutable
class ApprovalDetail {
  const ApprovalDetail({
    required this.id,
    required this.helper,
    required this.reason,
    required this.heldSince,
    required this.customer,
    required this.items,
    required this.status,
    this.limit,
    this.previousDue,
    this.thisCredit,
    this.newDue,
    this.overBy,
  });

  final String id;

  /// Who asked: the helper's name.
  final String helper;
  final HoldReason reason;
  final DateTime heldSince;
  final String customer;
  final List<ApprovalItem> items;
  final ApprovalStatus status;

  /// Decimal strings, for a credit sale.
  final String? limit;
  final String? previousDue;
  final String? thisCredit;
  final String? newDue;
  final String? overBy;
}

/// A decision or load that failed; [code] as in contract 3 (`unreachable`, `not_found`, …).
class ApprovalException implements Exception {
  const ApprovalException(this.code);

  final String code;

  @override
  String toString() => 'ApprovalException($code)';
}

/// Sample approvals until the Ledger API exists: Ramu's ₹100 credit to Khan bhai, ₹60 over his
/// limit, held a few seconds ago. Deciding changes it in memory; the homes label it as a sample.
class SampleApprovals implements Approvals {
  SampleApprovals({this._now = DateTime.now, this.latency = Duration.zero});

  final DateTime Function() _now;
  final Duration latency;

  static const khanBhai = 'apr-khan-bhai';

  @override
  bool get isSample => true;

  late final _held = {khanBhai: _now().subtract(const Duration(seconds: 38))};
  final _status = <String, ApprovalStatus>{};

  /// What the owner decided here, so the sample entries can follow it.
  ApprovalStatus statusOf(String id) => _status[id] ?? ApprovalStatus.pending;

  @override
  Future<ApprovalDetail> fetch(String id) async {
    await _wait();
    final held = _held[id];
    if (held == null) throw const ApprovalException('not_found');
    return ApprovalDetail(
      id: id,
      helper: 'Ramu',
      reason: HoldReason.creditOverLimit,
      heldSince: held,
      customer: 'Khan bhai',
      items: const [
        ApprovalItem(
          name: 'Sugar 1 kg',
          qty: '2',
          unitPrice: '50.00',
          lineTotal: '100.00',
        ),
      ],
      status: _status[id] ?? ApprovalStatus.pending,
      limit: '250.00',
      previousDue: '210.00',
      thisCredit: '100.00',
      newDue: '310.00',
      overBy: '60.00',
    );
  }

  @override
  Future<ApprovalStatus> decide(String id, Decision decision) async {
    await _wait();
    if (!_held.containsKey(id)) throw const ApprovalException('not_found');
    return _status[id] ??= switch (decision) {
      Decision.approve => ApprovalStatus.approved,
      Decision.reject => ApprovalStatus.rejected,
    };
  }

  Future<void> _wait() =>
      latency == Duration.zero ? Future.value() : Future.delayed(latency);
}
