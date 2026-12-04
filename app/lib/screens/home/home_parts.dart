// Pieces of the two homes (owner: Dhruv), Saaf Card: the summary tiles and Total due row (S04),
// an entry row (S03, S04), the sample-data note and the helper's Speak orb (S03). Amounts are shown as the
// Ledger API sent them (rule 3).
import 'package:flutter/material.dart';

import '../../ledger/ledger_reads.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';

/// Says the homes show built-in sample data, until the Ledger API exists.
class SampleDataNote extends StatelessWidget {
  const SampleDataNote({super.key});

  static const text =
      'Sample entries: the shop’s real ledger shows here once the Ledger API is ready.';

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: SaafColors.amberTint,
        borderRadius: BorderRadius.circular(SaafShape.rowRadius),
      ),
      child: Row(
        spacing: 8,
        children: [
          const Icon(Icons.info_outline, size: 18, color: SaafColors.amberText),
          Expanded(
            child: Text(
              text,
              style: SaafType.meta.copyWith(color: SaafColors.amberText),
            ),
          ),
        ],
      ),
    );
  }
}

/// Why a read failed, while nothing older is on screen.
class ProblemBanner extends StatelessWidget {
  const ProblemBanner({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: SaafColors.redTint,
        borderRadius: BorderRadius.circular(SaafShape.rowRadius),
      ),
      child: Text(
        text,
        style: SaafType.body.copyWith(color: SaafColors.redText),
      ),
    );
  }
}

/// S04 "Today’s summary": Sales today, Cash in drawer, Credit given and Credit repaid, two to a
/// row. The last three show only when the server sends them (rule 3).
class SummaryTiles extends StatelessWidget {
  const SummaryTiles({super.key, required this.summary});

  final TodaySummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final tiles = [
      _Tile(
        label: 'Sales today',
        value: s.salesToday,
        icon: Icons.receipt_long_outlined,
        tint: SaafColors.blue,
      ),
      if (s.cashInDrawer case final v?)
        _Tile(
          label: 'Cash in drawer',
          value: v,
          icon: Icons.payments_outlined,
          tint: SaafColors.green,
        ),
      if (s.creditGiven case final v?)
        _Tile(
          label: 'Credit given',
          value: v,
          icon: Icons.menu_book_outlined,
          tint: SaafColors.amber,
        ),
      if (s.creditRepaid case final v?)
        _Tile(
          label: 'Credit repaid',
          value: v,
          icon: Icons.undo,
          tint: SaafColors.green,
        ),
    ];
    return Column(
      spacing: 10,
      children: [
        for (var i = 0; i < tiles.length; i += 2)
          Row(
            spacing: 10,
            children: [
              Expanded(child: tiles[i]),
              Expanded(
                child: i + 1 < tiles.length
                    ? tiles[i + 1]
                    : const SizedBox.shrink(),
              ),
            ],
          ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.icon,
    required this.tint,
  });

  final String label;

  /// A decimal string from the Ledger API.
  final String value;
  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final rupees = formatRupees(value);
    return Semantics(
      container: true,
      label: '$label $rupees',
      excludeSemantics: true,
      child: Container(
        height: 88,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: SaafColors.card,
          borderRadius: BorderRadius.circular(SaafShape.panelRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 4,
          children: [
            Row(
              spacing: 6,
              children: [
                Icon(icon, size: 16, color: tint),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SaafType.meta.copyWith(fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                rupees,
                style: SaafType.title.copyWith(
                  fontSize: 30,
                  height: 36 / 30,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// S04: "Total due ₹1,520 · 5 customers"; opens the Credit tab.
class TotalDueRow extends StatelessWidget {
  const TotalDueRow({super.key, required this.summary, this.onTap});

  final TodaySummary summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final n = summary.customersWithDues;
    final due = formatRupees(summary.totalDue);
    final who = '$n ${n == 1 ? 'customer' : 'customers'}';
    return Semantics(
      container: true,
      button: onTap != null,
      label: 'Total due $due, $who',
      excludeSemantics: true,
      child: Material(
        color: SaafColors.screen,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SaafShape.cardRadius),
          side: const BorderSide(color: SaafColors.border),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SaafShape.cardRadius),
          ),
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                spacing: 10,
                children: [
                  const Icon(
                    Icons.menu_book_outlined,
                    size: 20,
                    color: SaafColors.amber,
                  ),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: 'Total due ',
                        children: [
                          TextSpan(
                            text: due,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: SaafColors.textStrong,
                            ),
                          ),
                          TextSpan(text: ' · $who'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SaafType.body.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (onTap != null)
                    const Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: SaafColors.textMuted,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One entry, as the S04 canvas lists them: the time (small am/pm under it), "Customer · ₹amount
/// credit", then chips for who spoke it and its status when not plainly saved. Rows are split by
/// a thin line, not boxed.
class EntryRow extends StatelessWidget {
  const EntryRow({
    super.key,
    required this.entry,
    this.showEnteredBy = true,
    this.first = false,
    this.onTap,
  });

  final LedgerEntry entry;

  /// Opens the entry's bill; null when it has none.
  final VoidCallback? onTap;

  /// The owner sees who spoke each entry; a helper's list is only their own.
  final bool showEnteredBy;

  /// The first row has no line above it.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final row = _row(context);
    // A saved sale opens its bill (S23).
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }

  Widget _row(BuildContext context) {
    final e = entry;
    final undone = e.status == EntryStatus.undone;
    final (time, period) = clockParts(e.time);
    final status = _status(e.status);
    final word = entryMoneyWord(e);
    final strong = undone ? SaafColors.textMuted : SaafColors.textStrong;
    return Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: first
            ? null
            : const Border(top: BorderSide(color: SaafColors.divider)),
      ),
      child: Row(
        spacing: 12,
        children: [
          SizedBox(
            width: 44,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  time,
                  style: SaafType.meta.copyWith(
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  period,
                  style: SaafType.meta.copyWith(fontSize: 11, height: 14 / 11),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text.rich(
                  TextSpan(
                    text: entryWho(e),
                    children: [
                      // A restock shows what came in instead of money.
                      if (word == null)
                        TextSpan(text: ' · ${entryItems(e)}')
                      else ...[
                        const TextSpan(text: ' · '),
                        TextSpan(
                          text: formatRupees(e.amount),
                          style: TextStyle(
                            decoration: undone
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        TextSpan(text: ' $word'),
                      ],
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: SaafType.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: strong,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (showEnteredBy || status != null)
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (showEnteredBy)
                        _Chip(
                          text: e.enteredBy,
                          icon: Icons.person_outline,
                          fg: SaafColors.blueText,
                          bg: SaafColors.blueTint,
                          iconColor: SaafColors.blue,
                        ),
                      ?status,
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static _Chip? _status(EntryStatus s) => switch (s) {
    EntryStatus.saved => null,
    EntryStatus.pending => const _Chip(
      text: 'Waiting for owner',
      icon: Icons.hourglass_empty,
      fg: SaafColors.amberText,
      bg: SaafColors.amberTint,
      iconColor: SaafColors.amber,
    ),
    EntryStatus.rejected => const _Chip(
      text: 'Rejected',
      icon: Icons.close,
      fg: SaafColors.redText,
      bg: SaafColors.redTint,
      iconColor: SaafColors.red,
    ),
    EntryStatus.expired => const _Chip(
      text: 'No answer',
      icon: Icons.timer_off_outlined,
      fg: SaafColors.redText,
      bg: SaafColors.redTint,
      iconColor: SaafColors.red,
    ),
    EntryStatus.undone => const _Chip(
      text: 'Undone',
      icon: Icons.undo,
      fg: SaafColors.textMuted,
      bg: SaafColors.card,
      iconColor: SaafColors.textMuted,
    ),
  };
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.text,
    required this.icon,
    required this.fg,
    required this.bg,
    required this.iconColor,
  });

  final String text;
  final IconData icon;
  final Color fg;
  final Color bg;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(SaafShape.chipRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Icon(icon, size: 14, color: iconColor),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SaafType.meta.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// S03: the helper's big mic. Opens the live counter.
class SpeakOrb extends StatelessWidget {
  const SpeakOrb({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 10,
      children: [
        Semantics(
          container: true,
          button: true,
          label: 'Speak, start the counter',
          excludeSemantics: true,
          child: Material(
            color: SaafColors.blueButton,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: const SizedBox(
                width: 112,
                height: 112,
                child: Icon(Icons.mic, size: 48, color: SaafColors.screen),
              ),
            ),
          ),
        ),
        Text('Speak', style: SaafType.title),
        Text(
          'Sales, credit, payments: just say it',
          textAlign: TextAlign.center,
          style: SaafType.body.copyWith(color: SaafColors.textMuted),
        ),
      ],
    );
  }
}

/// A small rounded label, with an icon when given.
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.text,
    required this.fg,
    required this.bg,
    this.icon,
    this.iconColor,
  });

  final String text;
  final Color fg;
  final Color bg;
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: icon == null ? 10 : 8,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(SaafShape.chipRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          if (icon != null) Icon(icon, size: 16, color: iconColor ?? fg),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SaafType.meta.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// S26, S27: what to say for this tab ("Got a payment? Say: …"), with a mic that opens the counter.
class SayHint extends StatelessWidget {
  const SayHint({
    super.key,
    required this.lead,
    required this.example,
    required this.label,
    required this.onSpeak,
  });

  final String lead;
  final String example;

  /// The mic's name for screen readers.
  final String label;
  final VoidCallback onSpeak;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: SaafColors.screen,
        borderRadius: BorderRadius.circular(SaafShape.cardRadius),
        border: Border.all(color: SaafColors.border),
      ),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: '$lead ',
                children: [
                  TextSpan(
                    text: example,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: SaafColors.blueText,
                    ),
                  ),
                ],
              ),
              style: SaafType.body.copyWith(fontSize: 15),
            ),
          ),
          Semantics(
            container: true,
            button: true,
            label: label,
            excludeSemantics: true,
            child: Material(
              color: SaafColors.blueButton,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onSpeak,
                child: const SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(Icons.mic_none, color: SaafColors.screen),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// S04: a helper's sale waiting for the owner, first on the Today tab. "View" opens S20.
class ApprovalBanner extends StatelessWidget {
  const ApprovalBanner({super.key, required this.entry, required this.onView});

  final LedgerEntry entry;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final sale = [entryWho(e), ?entryMoney(e)].join(' · ');
    return Semantics(
      container: true,
      label: '${e.enteredBy} is asking: $sale',
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: SaafColors.amberTint,
          borderRadius: BorderRadius.circular(SaafShape.panelRadius),
          border: Border.all(color: SaafColors.amber),
        ),
        child: Row(
          spacing: 12,
          children: [
            const CircleAvatar(
              radius: 18,
              backgroundColor: SaafColors.amber,
              child: Icon(
                Icons.hourglass_empty,
                size: 20,
                color: SaafColors.textStrong,
              ),
            ),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${e.enteredBy} is asking',
                      style: SaafType.body.copyWith(
                        fontWeight: FontWeight.w700,
                        color: SaafColors.textStrong,
                      ),
                    ),
                    Text(
                      sale,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: SaafType.meta.copyWith(
                        fontWeight: FontWeight.w500,
                        color: SaafColors.amberText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            FilledButton(
              onPressed: onView,
              style: FilledButton.styleFrom(
                backgroundColor: SaafColors.textStrong,
                minimumSize: const Size(72, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SaafShape.rowRadius),
                ),
              ),
              child: const Text('View'),
            ),
          ],
        ),
      ),
    );
  }
}
