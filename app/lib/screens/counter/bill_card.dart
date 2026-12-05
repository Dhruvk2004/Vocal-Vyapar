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

/// Where the mic was opened: Home (a sale), Credit (a customer's due or a payment) or Stock (new
/// stock or what's left). It only shapes the card while the draft hasn't said its own `intent`;
/// once it has, the draft wins.
enum CounterFocus { sale, credit, stock }

class BillCard extends StatelessWidget {
  const BillCard({
    super.key,
    required this.draft,
    this.mode = BillCardMode.normal,
    this.approval,
    this.focus = CounterFocus.sale,
  });

  final DraftSnapshot? draft;
  final BillCardMode mode;

  /// Where the mic was opened; see [CounterFocus].
  final CounterFocus focus;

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
      child: d == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: _empty(),
            )
          : LayoutBuilder(builder: (context, box) => _laidOut(d, box)),
    );
  }

  /// With a height limit (the counter gives one), the total stays in sight at the bottom and
  /// everything above it (heading, customer, items) scrolls, however long the bill gets. On hold
  /// the whole card scrolls, since the reason matters more than the total. Without a limit the
  /// card is one plain column.
  Widget _laidOut(DraftSnapshot d, BoxConstraints box) {
    final (:top, :items, :bottom) = _filled(d);
    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: children,
    );
    final above = [...top, if (items.isNotEmpty) _itemList(items)];
    if (!box.hasBoundedHeight) return column([...above, ...bottom]);
    if (mode == BillCardMode.waiting) {
      return SingleChildScrollView(child: column([...above, ...bottom]));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Flexible(child: SingleChildScrollView(child: column(above))),
        ...bottom,
      ],
    );
  }

  /// Item lines sit close together, so a long bill takes less room.
  static Widget _itemList(List<Widget> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: items,
  );

  static String _heading(String? intent) => switch (intent) {
    'payment' => 'Payment',
    'restock' => 'Restock',
    _ => 'Current bill',
  };

  /// The card's heading while the draft hasn't said what it is.
  String get _focusHeading => switch (focus) {
    CounterFocus.sale => 'Current bill',
    CounterFocus.credit => 'Credit',
    CounterFocus.stock => 'Stock',
  };

  List<Widget> _empty() => switch (focus) {
    // Small until there is something to show; it grows as the customer and items come in.
    CounterFocus.sale => [
      Text('Current bill', style: SaafType.meta),
      Text(
        'Say the items, the customer, and cash or credit.',
        style: SaafType.body.copyWith(color: SaafColors.textMuted),
      ),
    ],
    CounterFocus.credit => [
      Text('Credit', style: SaafType.meta),
      Text(
        'Ask about a customer’s due, or say a payment received.',
        style: SaafType.body.copyWith(color: SaafColors.textMuted),
      ),
    ],
    CounterFocus.stock => [
      Text('Stock', style: SaafType.meta),
      Text(
        'Say the new stock that came in, or ask what’s left.',
        style: SaafType.body.copyWith(color: SaafColors.textMuted),
      ),
    ],
  };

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
    BillCardMode.normal => Text(
      d.intent == null ? _focusHeading : _heading(d.intent),
      style: SaafType.meta,
    ),
  };

  ({List<Widget> top, List<Widget> items, List<Widget> bottom}) _filled(
    DraftSnapshot d,
  ) {
    // Opened from Credit or Stock and the draft hasn't said what it is yet: show only what is
    // known (no "Customer: ?" or "Items: ?" asking for a sale nobody started).
    final byFocus = d.intent == null && focus != CounterFocus.sale;
    final isRestock =
        d.intent == 'restock' || (byFocus && focus == CounterFocus.stock);
    final isPayment =
        d.intent == 'payment' || (byFocus && focus == CounterFocus.credit);
    // On hold the reason matters most, so it goes under the customer and the items shrink to
    // one line; the notice already carries the due and the limit.
    final onHold = mode == BillCardMode.waiting && approval != null;
    final top = [
      _headingRow(d),
      if (d.customerName != null)
        CustomerRow(
          name: d.customerName!,
          due: d.customerDue,
          isNew: d.customerIsNew,
        )
      else if (!isRestock && !byFocus)
        const CustomerRow.unknown(),
      if (onHold)
        ApprovalNotice(approval: approval!, draft: d)
      else if (d.customerCreditLimit != null)
        Text(
          'Limit ${formatRupees(d.customerCreditLimit!)}',
          style: SaafType.meta,
        ),
    ];
    final items = [
      if (onHold && d.items.isNotEmpty)
        ItemsSummary(items: d.items)
      else
        for (final item in d.items) BillItemRow(item: item),
    ];
    final bottom = [
      if (d.items.isEmpty && !isPayment && !byFocus)
        const DashedBox(child: Text('Items: ?')),
      if (!byFocus || d.total != null)
        TotalRow(
          payment: d.payment != null
              ? PaymentChip(payment: d.payment!)
              : isRestock || byFocus
              ? null
              : const PaymentChip.unknown(),
          label: isPayment ? 'Amount' : 'Total',
          total: d.total,
          size: mode == BillCardMode.readback ? 52 : 44,
        ),
    ];
    return (top: top, items: items, bottom: bottom);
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
