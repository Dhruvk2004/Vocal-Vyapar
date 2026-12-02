// The bill card (canvas S05–S10, Saaf Card): the latest `draft` snapshot, shown as sent.
// Owner: Dhruv. No total is ever worked out here; "—" until the Ledger API priced it (R8).
import 'package:flutter/material.dart';

import '../../contracts/agent_event.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';

class BillCard extends StatelessWidget {
  const BillCard({super.key, required this.draft});

  final DraftSnapshot? draft;

  @override
  Widget build(BuildContext context) {
    final d = draft;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SaafColors.screen,
        borderRadius: BorderRadius.circular(SaafShape.panelRadius),
        border: Border.all(color: SaafColors.border),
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
    const _CustomerRow.unknown(),
    const _DashedBox(child: Text('Items: ?')),
    const _TotalRow(
      payment: _PaymentChip.unknown(),
      label: 'Total',
      total: null,
    ),
  ];

  List<Widget> _filled(DraftSnapshot d) {
    final isRestock = d.intent == 'restock';
    final isPayment = d.intent == 'payment';
    return [
      Text(_heading(d.intent), style: SaafType.meta),
      if (d.customerName != null)
        _CustomerRow(
          name: d.customerName!,
          due: d.customerDue,
          isNew: d.customerIsNew,
        )
      else if (!isRestock)
        const _CustomerRow.unknown(),
      if (d.customerCreditLimit != null)
        Text(
          'Limit ${formatRupees(d.customerCreditLimit!)}',
          style: SaafType.meta,
        ),
      for (final item in d.items) _ItemRow(item: item),
      if (d.items.isEmpty && !isPayment)
        const _DashedBox(child: Text('Items: ?')),
      _TotalRow(
        payment: d.payment != null
            ? _PaymentChip(payment: d.payment!)
            : isRestock
            ? null
            : const _PaymentChip.unknown(),
        label: isPayment ? 'Amount' : 'Total',
        total: d.total,
      ),
    ];
  }
}

class _CustomerRow extends StatelessWidget {
  const _CustomerRow({required this.name, this.due, this.isNew = false});

  const _CustomerRow.unknown() : name = null, due = null, isNew = false;

  final String? name;
  final String? due;
  final bool isNew;

  static String initials(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return words.take(2).map((w) => w.characters.first.toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    final known = name != null;
    return Row(
      spacing: 12,
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: known ? SaafColors.blueTint : SaafColors.screen,
            border: known
                ? null
                : Border.all(color: SaafColors.frame, width: 1.5),
          ),
          child: Text(
            known ? initials(name!) : '?',
            style: SaafType.body.copyWith(
              fontWeight: FontWeight.w700,
              color: known ? SaafColors.blueText : SaafColors.textMuted,
            ),
          ),
        ),
        // Tags wrap under the name rather than squeezing it on a narrow phone.
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                known ? name! : 'Customer: ?',
                style: SaafType.title.copyWith(
                  fontSize: 20,
                  fontWeight: known ? FontWeight.w700 : FontWeight.w500,
                  color: known ? SaafColors.textStrong : SaafColors.textMuted,
                ),
              ),
              if (due != null)
                _Tag(
                  text: '${formatRupees(due!)} due',
                  fg: SaafColors.amberText,
                  bg: SaafColors.amberTint,
                ),
              if (isNew)
                const _Tag(
                  text: 'New customer',
                  fg: SaafColors.greenText,
                  bg: SaafColors.greenTint,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});

  final DraftItem item;

  @override
  Widget build(BuildContext context) {
    final muted = SaafType.row.copyWith(
      fontWeight: FontWeight.w400,
      color: SaafColors.textMuted,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: item.name,
                style: SaafType.row,
                children: [
                  TextSpan(text: ' × ', style: muted),
                  if (item.qty != null)
                    TextSpan(text: '${item.qty}', style: muted)
                  else
                    const WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: _MissingMark(),
                    ),
                  if (item.unitPrice != null)
                    TextSpan(
                      text: ' @ ${formatRupees(item.unitPrice!)}',
                      style: muted,
                    ),
                ],
              ),
            ),
          ),
          Text(
            item.lineTotal != null ? formatRupees(item.lineTotal!) : '—',
            style: SaafType.money,
          ),
        ],
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.payment,
    required this.label,
    required this.total,
  });

  final Widget? payment;
  final String label;
  final String? total;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 10,
      children: [
        // A loose Flexible would still keep half the row; a max width lets the total use the rest.
        if (payment != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 170),
            child: payment!,
          ),
        // The total never wraps or clips: it scales down on a narrow phone or large text.
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: 10,
                children: [
                  Text(
                    label,
                    style: SaafType.body.copyWith(
                      fontWeight: FontWeight.w500,
                      color: SaafColors.textMuted,
                    ),
                  ),
                  Text(
                    total != null ? formatRupees(total!) : '—',
                    style: SaafType.total.copyWith(
                      color: total != null
                          ? SaafColors.textStrong
                          : SaafColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PaymentChip extends StatelessWidget {
  const _PaymentChip({required String this.payment});

  const _PaymentChip.unknown() : payment = null;

  final String? payment;

  @override
  Widget build(BuildContext context) {
    return switch (payment) {
      'credit' => const _Tag(
        text: 'Credit',
        fg: SaafColors.amberText,
        bg: SaafColors.amberTint,
        large: true,
      ),
      'cash' => const _Tag(
        text: 'Cash',
        fg: SaafColors.greenText,
        bg: SaafColors.greenTint,
        large: true,
      ),
      _ => const _DashedBox(
        radius: SaafShape.chipRadius,
        large: true,
        child: Text('Cash or credit?'),
      ),
    };
  }
}

class _Tag extends StatelessWidget {
  const _Tag({
    required this.text,
    required this.fg,
    required this.bg,
    this.large = false,
  });

  final String text;
  final Color fg;
  final Color bg;

  /// The 32 px payment chip rather than a small tag.
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      // Sized by padding: a Container given a height or alignment would fill the whole row.
      padding: EdgeInsets.symmetric(
        horizontal: large ? 12 : 10,
        vertical: large ? 7 : 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(SaafShape.chipRadius),
      ),
      child: Text(
        text,
        style: SaafType.meta.copyWith(color: fg, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Something the agent still has to ask for (canvas: a dashed outline).
class _DashedBox extends StatelessWidget {
  const _DashedBox({
    required this.child,
    this.radius = SaafShape.rowRadius,
    this.large = false,
  });

  final Widget child;
  final double radius;

  /// The 32 px payment chip rather than a small tag.
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: large ? 5.5 : 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: SaafColors.frame, width: 1.5),
      ),
      child: DefaultTextStyle.merge(
        style: SaafType.meta.copyWith(fontSize: 15),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: child,
      ),
    );
  }
}

/// The "?" in "Parle-G × ?" while the quantity is missing.
class _MissingMark extends StatelessWidget {
  const _MissingMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: SaafColors.frame),
      ),
      child: Text(
        '?',
        style: SaafType.row.copyWith(
          fontWeight: FontWeight.w700,
          color: SaafColors.textMuted,
        ),
      ),
    );
  }
}
