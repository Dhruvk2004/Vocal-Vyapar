// The bill card (canvas S05–S10, S16, S18, Saaf Card): the latest `draft` snapshot, shown as
// sent. Owner: Dhruv. No total is ever worked out here; "—" until the Ledger API priced it (R8).
// While the agent reads the total back it asks for a spoken yes or no (no buttons, R7, R18);
// while the owner decides, it shows the sale on hold with the due and limit from the draft.
import 'package:flutter/material.dart';

import '../../contracts/agent_event.dart';
import '../../state/call_state.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';
import 'bill_parts.dart';

enum BillCardMode { normal, readback, waiting }

class BillCard extends StatelessWidget {
  const BillCard({
    super.key,
    required this.draft,
    this.mode = BillCardMode.normal,
    this.approval,
  });

  final DraftSnapshot? draft;
  final BillCardMode mode;

  /// The pending approval, shown in [BillCardMode.waiting].
  final ApprovalInfo? approval;

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final (Color border, double width) = switch (mode) {
      BillCardMode.readback => (SaafColors.blueButton, 1.5),
      BillCardMode.waiting => (SaafColors.amber, 1.5),
      BillCardMode.normal => (SaafColors.border, 1.0),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SaafColors.screen,
        borderRadius: BorderRadius.circular(SaafShape.panelRadius),
        border: Border.all(color: border, width: width),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: d == null ? _empty() : _filled(d),
      ),
    );
  }

  static String _heading(String? intent) => switch (intent) {
    'payment' => 'Payment',
    'restock' => 'Restock',
    _ => 'Current bill',
  };

  List<Widget> _empty() => [
    Text('Current bill', style: SaafType.meta),
    const CustomerRow.unknown(),
    const DashedBox(child: Text('Items: ?')),
    const TotalRow(payment: PaymentChip.unknown(), label: 'Total', total: null),
  ];

  Widget _headingRow(DraftSnapshot d) => switch (mode) {
    BillCardMode.readback => Row(
      spacing: 8,
      children: [
        const Icon(
          Icons.record_voice_over,
          size: 20,
          color: SaafColors.blueText,
        ),
        Expanded(
          child: Text(
            'Say “haan” to save, “nahi” to change',
            style: SaafType.meta.copyWith(
              color: SaafColors.blueText,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
    BillCardMode.waiting => Row(
      spacing: 8,
      children: [
        Expanded(
          child: Text(
            'Waiting for owner',
            style: SaafType.meta.copyWith(
              color: SaafColors.amberText,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const BillTag(
          text: 'On hold',
          fg: SaafColors.amberText,
          bg: SaafColors.amberTint,
        ),
      ],
    ),
    BillCardMode.normal => Text(_heading(d.intent), style: SaafType.meta),
  };

  List<Widget> _filled(DraftSnapshot d) {
    final isRestock = d.intent == 'restock';
    final isPayment = d.intent == 'payment';
    // On hold the reason matters most, so it goes under the customer and the items shrink to
    // one line; the notice already carries the due and the limit.
    final onHold = mode == BillCardMode.waiting && approval != null;
    return [
      _headingRow(d),
      if (d.customerName != null)
        CustomerRow(
          name: d.customerName!,
          due: d.customerDue,
          isNew: d.customerIsNew,
        )
      else if (!isRestock)
        const CustomerRow.unknown(),
      if (onHold)
        ApprovalNotice(approval: approval!, draft: d)
      else if (d.customerCreditLimit != null)
        Text(
          'Limit ${formatRupees(d.customerCreditLimit!)}',
          style: SaafType.meta,
        ),
      if (onHold && d.items.isNotEmpty)
        ItemsSummary(items: d.items)
      else
        for (final item in d.items) BillItemRow(item: item),
      if (d.items.isEmpty && !isPayment)
        const DashedBox(child: Text('Items: ?')),
      TotalRow(
        payment: d.payment != null
            ? PaymentChip(payment: d.payment!)
            : isRestock
            ? null
            : const PaymentChip.unknown(),
        label: isPayment ? 'Amount' : 'Total',
        total: d.total,
        size: mode == BillCardMode.readback ? 52 : 44,
      ),
    ];
  }
}

/// Why the sale is on hold (canvas S18). Due and limit come from the draft (R8); the app never
/// works out how far over the limit it is.
class ApprovalNotice extends StatelessWidget {
  const ApprovalNotice({
    super.key,
    required this.approval,
    required this.draft,
  });

  final ApprovalInfo approval;
  final DraftSnapshot draft;

  static String reasonText(String reason) => switch (reason) {
    'credit_over_limit' => 'Over the credit limit',
    'unusual_rate' => 'Unusual price',
    'unknown_customer' => 'Credit to a new customer',
    _ => 'Needs the owner’s OK',
  };

  @override
  Widget build(BuildContext context) {
    final due = draft.customerDue;
    final limit = draft.customerCreditLimit;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SaafColors.amberTint,
        borderRadius: BorderRadius.circular(SaafShape.cardRadius),
        border: Border.all(color: SaafColors.amber),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: SaafColors.amber,
            ),
            child: const Icon(
              Icons.hourglass_top,
              size: 18,
              color: SaafColors.textStrong,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  reasonText(approval.reason),
                  style: SaafType.body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: SaafColors.textStrong,
                  ),
                ),
                Text(
                  // The heading already says it is waiting; the numbers say why.
                  due != null && limit != null
                      ? '${formatRupees(due)} already due · limit ${formatRupees(limit)}'
                      : 'Sent to the owner. Waiting for their answer…',
                  style: SaafType.body.copyWith(fontSize: 15),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
