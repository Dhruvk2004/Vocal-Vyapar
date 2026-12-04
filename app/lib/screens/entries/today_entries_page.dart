// Every entry today (S29, owner: Dhruv), Saaf Card: a back-arrow page from "See all" on either home.
// Newest first; the owner sees the whole shop with who spoke each entry, a helper only their own.
// Each row: time, customer and amount, then the items and its status; a saved one opens its bill
// (S23). It shares the home's loader, so a refresh here shows on the home too. The canvas's "What
// the agent did" sheet needs per-turn data that contract 2 doesn't carry, so it isn't here.
import 'package:flutter/material.dart';

import '../../ledger/ledger_reads.dart';
import '../../ledger/today_loader.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';
import '../home/home_parts.dart';

class TodayEntriesPage extends StatelessWidget {
  const TodayEntriesPage({
    super.key,
    required this.today,
    required this.showEnteredBy,
    this.onOpenBill,
  });

  final TodayLoader today;

  /// Opens a saved entry's bill (S23).
  final ValueChanged<LedgerEntry>? onOpenBill;

  /// The owner's view: who spoke each entry.
  final bool showEnteredBy;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: SaafColors.screen,
        surfaceTintColor: SaafColors.screen,
        titleSpacing: 0,
        shape: const Border(bottom: BorderSide(color: SaafColors.divider)),
        title: ListenableBuilder(
          listenable: today,
          builder: (context, _) {
            final counts = entryCounts(today.entries ?? const []);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  showEnteredBy ? 'Today’s entries' : 'My entries today',
                  style: SaafType.row.copyWith(
                    fontWeight: FontWeight.w700,
                    color: SaafColors.textStrong,
                  ),
                ),
                if (counts.isNotEmpty) Text(counts, style: SaafType.meta),
              ],
            );
          },
        ),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: today.load,
          child: ListenableBuilder(
            listenable: today,
            builder: (context, _) {
              final entries = today.entries;
              final problem = today.problem;
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (today.isSample)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
                      child: SampleDataNote(),
                    ),
                  if (problem != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                      child: ProblemBanner(text: problem),
                    ),
                  if (entries == null && problem == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (entries != null && entries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No entries yet today.',
                        textAlign: TextAlign.center,
                        style: SaafType.body.copyWith(
                          color: SaafColors.textMuted,
                        ),
                      ),
                    )
                  else if (entries != null)
                    for (final e in entries)
                      FullEntryRow(
                        entry: e,
                        showEnteredBy: showEnteredBy,
                        onTap: hasBill(e) && onOpenBill != null
                            ? () => onOpenBill!(e)
                            : null,
                      ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Only a saved sale has a bill: a held one isn't recorded yet, a rejected or undone one never was.
bool hasBill(LedgerEntry e) => e.hasBill;

/// "6 saved · 1 waiting · 1 rejected · 1 undone": how many rows have each status (no money).
String entryCounts(List<LedgerEntry> entries) {
  int count(EntryStatus s) => entries.where((e) => e.status == s).length;
  return [
    for (final (s, word) in const [
      (EntryStatus.saved, 'saved'),
      (EntryStatus.pending, 'waiting'),
      (EntryStatus.rejected, 'rejected'),
      (EntryStatus.expired, 'no answer'),
      (EntryStatus.undone, 'undone'),
    ])
      if (count(s) > 0) '${count(s)} $word',
  ].join(' · ');
}

/// One S29 row: time, customer, amount and cash/credit; then the items, who spoke it (owner) and
/// its status. An undone entry is struck through.
class FullEntryRow extends StatelessWidget {
  const FullEntryRow({
    super.key,
    required this.entry,
    this.showEnteredBy = true,
    this.onTap,
  });

  final LedgerEntry entry;
  final bool showEnteredBy;

  /// Opens the entry's bill; null when it has none.
  final VoidCallback? onTap;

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
    final strike = undone ? TextDecoration.lineThrough : null;
    final strong = undone ? SaafColors.textMuted : SaafColors.textStrong;
    final items = entryItems(e);
    final money = entryMoney(e);
    final (
      String status,
      IconData icon,
      Color fg,
      Color bg,
    ) = switch (e.status) {
      EntryStatus.saved => (
        'Saved',
        Icons.check,
        SaafColors.greenText,
        SaafColors.greenTint,
      ),
      EntryStatus.pending => (
        'Waiting for owner',
        Icons.hourglass_empty,
        SaafColors.amberText,
        SaafColors.amberTint,
      ),
      EntryStatus.rejected => (
        'Rejected',
        Icons.close,
        SaafColors.redText,
        SaafColors.redTint,
      ),
      EntryStatus.expired => (
        'No answer',
        Icons.timer_off_outlined,
        SaafColors.redText,
        SaafColors.redTint,
      ),
      EntryStatus.undone => (
        'Undone',
        Icons.undo,
        SaafColors.textMuted,
        SaafColors.card,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: SaafColors.divider)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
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
              spacing: 4,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        entryWho(e),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SaafType.body.copyWith(
                          fontWeight: FontWeight.w600,
                          color: strong,
                          decoration: strike,
                        ),
                      ),
                    ),
                    if (money != null)
                      Text(
                        money,
                        style: SaafType.body.copyWith(
                          fontWeight: FontWeight.w700,
                          color: strong,
                          decoration: strike,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
                Text(items, style: SaafType.meta.copyWith(decoration: strike)),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pill(text: status, icon: icon, fg: fg, bg: bg),
                    if (showEnteredBy)
                      Pill(
                        text: e.enteredBy,
                        icon: Icons.person_outline,
                        fg: SaafColors.blueText,
                        bg: SaafColors.blueTint,
                        iconColor: SaafColors.blue,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
