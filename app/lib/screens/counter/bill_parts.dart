// Pieces the bill card and the outcome card share (Saaf Card). Owner: Dhruv.
// They show the strings the worker sent; nothing here adds or parses money.
import 'package:flutter/material.dart';

import '../../contracts/agent_event.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';

class CustomerRow extends StatelessWidget {
  const CustomerRow({
    super.key,
    required this.name,
    this.due,
    this.isNew = false,
  });

  const CustomerRow.unknown({super.key})
    : name = null,
      due = null,
      isNew = false;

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
                BillTag(
                  text: '${formatRupees(due!)} due',
                  fg: SaafColors.amberText,
                  bg: SaafColors.amberTint,
                ),
              if (isNew)
                const BillTag(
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

/// The items on one line ("Water bottle × 2 · Parle-G × 5"), for the cards that need the room
/// for something else: on hold, and after the sale.
class ItemsSummary extends StatelessWidget {
  const ItemsSummary({super.key, required this.items});

  final List<DraftItem> items;

  @override
  Widget build(BuildContext context) {
    final text = items
        .map((i) => '${i.name} × ${i.qty?.toString() ?? '?'}')
        .join(' · ');
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: SaafType.body.copyWith(color: SaafColors.textBody),
    );
  }
}

class BillItemRow extends StatelessWidget {
  const BillItemRow({super.key, required this.item});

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
                      child: MissingMark(),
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

class TotalRow extends StatelessWidget {
  const TotalRow({
    super.key,
    required this.payment,
    required this.label,
    required this.total,
    this.size = 44,
  });

  final Widget? payment;
  final String label;
  final String? total;

  /// 44 on the bill card, 52 while it is read back (canvas S16), smaller on a finished sale.
  final double size;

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
                      fontSize: size,
                      height: 1.1,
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

class PaymentChip extends StatelessWidget {
  const PaymentChip({super.key, required String this.payment});

  const PaymentChip.unknown({super.key}) : payment = null;

  final String? payment;

  @override
  Widget build(BuildContext context) {
    return switch (payment) {
      'credit' => const BillTag(
        text: 'Credit',
        fg: SaafColors.amberText,
        bg: SaafColors.amberTint,
        large: true,
      ),
      'cash' => const BillTag(
        text: 'Cash',
        fg: SaafColors.greenText,
        bg: SaafColors.greenTint,
        large: true,
      ),
      _ => const DashedBox(
        radius: SaafShape.chipRadius,
        large: true,
        child: Text('Cash or credit?'),
      ),
    };
  }
}

class BillTag extends StatelessWidget {
  const BillTag({
    super.key,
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
class DashedBox extends StatelessWidget {
  const DashedBox({
    super.key,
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
class MissingMark extends StatelessWidget {
  const MissingMark({super.key});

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
