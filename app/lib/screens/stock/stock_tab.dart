// The owner's Stock tab (S27, owner: Dhruv), Saaf Card: what needs a look first (out or oversold
// in red, below the reorder level in amber), then every other product, and a mic to add new stock
// by voice. Quantities and statuses are shown as the Ledger API sent them; the app only groups the
// rows by status.
import 'package:flutter/material.dart';

import '../../ledger/ledger_reads.dart';
import '../../ledger/read_loader.dart';
import '../../theme/saaf_tokens.dart';
import '../home/home_parts.dart';

class StockTab extends StatelessWidget {
  const StockTab({super.key, required this.stock, this.onSpeak});

  final ReadLoader<List<StockItem>> stock;

  /// Opens the counter, to say new stock. Null without the token route.
  final VoidCallback? onSpeak;

  @override
  Widget build(BuildContext context) {
    final list = RefreshIndicator(
      onRefresh: stock.load,
      child: ListenableBuilder(
        listenable: stock,
        builder: (context, _) {
          final items = stock.value;
          final problem = stock.problem;
          final out = [...?items?.where((i) => i.status == StockStatus.out)];
          final low = [...?items?.where((i) => i.status == StockStatus.low)];
          final ok = [...?items?.where((i) => i.status == StockStatus.ok)];
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              if (stock.isSample) ...[
                const SampleDataNote(),
                const SizedBox(height: 14),
              ],
              if (problem != null) ...[
                ProblemBanner(text: problem),
                const SizedBox(height: 12),
              ],
              if (items == null && problem == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (items != null) ...[
                StockHeading(out: out, low: low.length),
                const SizedBox(height: 10),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No products yet.',
                      textAlign: TextAlign.center,
                      style: SaafType.body.copyWith(
                        color: SaafColors.textMuted,
                      ),
                    ),
                  ),
                for (final i in [...out, ...low]) ...[
                  StockAlertCard(item: i),
                  const SizedBox(height: 10),
                ],
                if (ok.isNotEmpty)
                  _OkList(items: ok, all: out.isEmpty && low.isEmpty),
              ],
            ],
          );
        },
      ),
    );
    final onSpeak = this.onSpeak;
    if (onSpeak == null) return list;
    return Column(
      children: [
        Expanded(child: list),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: SayHint(
            lead: 'New stock? Say:',
            example: '“30 Maggi aaye”',
            label: 'Speak, add new stock',
            onSpeak: onSpeak,
          ),
        ),
      ],
    );
  }
}

/// "Low stock", with "1 to recount" / "1 out" / "2 low" on the right; just "Stock" when nothing
/// needs a look, so the heading never names a problem the list below says isn't there.
class StockHeading extends StatelessWidget {
  const StockHeading({super.key, required this.out, required this.low});

  final List<StockItem> out;
  final int low;

  @override
  Widget build(BuildContext context) {
    final recount = out.where((i) => i.oversold).length;
    final empty = out.length - recount;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 8,
      children: [
        Expanded(
          child: Text(
            out.isEmpty && low == 0 ? 'Stock' : 'Low stock',
            style: SaafType.title,
          ),
        ),
        if (recount > 0)
          Pill(
            text: '$recount to recount',
            fg: SaafColors.redText,
            bg: SaafColors.redTint,
          ),
        if (empty > 0)
          Pill(
            text: '$empty out',
            fg: SaafColors.redText,
            bg: SaafColors.redTint,
          ),
        if (low > 0)
          Pill(
            text: '$low low',
            fg: SaafColors.amberText,
            bg: SaafColors.amberTint,
          ),
      ],
    );
  }
}

/// A product that needs a look: out or oversold (red), or below its reorder level (amber).
class StockAlertCard extends StatelessWidget {
  const StockAlertCard({super.key, required this.item});

  final StockItem item;

  @override
  Widget build(BuildContext context) {
    final i = item;
    final red = i.status == StockStatus.out;
    final (String note, Color tone, Color text) = red
        ? (
            i.oversold ? 'Oversold · please recount' : 'Out of stock',
            SaafColors.red,
            SaafColors.redText,
          )
        : (
            'Low · reorder at ${i.reorderLevel}',
            SaafColors.amber,
            SaafColors.amberText,
          );
    return Semantics(
      container: true,
      label: '${i.name}, ${_count(i.left)} left, $note',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: red ? SaafColors.redTint : SaafColors.screen,
          borderRadius: BorderRadius.circular(SaafShape.panelRadius),
          border: Border.all(color: tone, width: 1.5),
        ),
        child: Row(
          spacing: 12,
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: tone,
              child: Icon(
                red ? Icons.warning_amber_rounded : Icons.inventory_2_outlined,
                size: 20,
                color: red ? SaafColors.screen : SaafColors.textStrong,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    i.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SaafType.row.copyWith(
                      fontWeight: FontWeight.w600,
                      color: SaafColors.textStrong,
                    ),
                  ),
                  Text(
                    note,
                    style: SaafType.meta.copyWith(
                      fontWeight: FontWeight.w600,
                      color: text,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              _count(i.left),
              style: SaafType.title.copyWith(
                fontSize: 32,
                height: 36 / 32,
                color: text,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A real minus sign, so "−1" reads as a count below zero.
String _count(String left) => left.trim().replaceFirst('-', '−');

/// "All others OK" (or "All stock OK"), one line per product.
class _OkList extends StatelessWidget {
  const _OkList({required this.items, required this.all});

  final List<StockItem> items;
  final bool all;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      decoration: BoxDecoration(
        color: SaafColors.card,
        borderRadius: BorderRadius.circular(SaafShape.panelRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: 8,
            children: [
              const Icon(Icons.check, size: 16, color: SaafColors.green),
              Text(
                all ? 'All stock OK' : 'All others OK',
                style: SaafType.meta.copyWith(
                  fontWeight: FontWeight.w600,
                  color: SaafColors.greenText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          for (final (n, i) in items.indexed)
            Container(
              constraints: const BoxConstraints(minHeight: 36),
              decoration: BoxDecoration(
                border: n == 0
                    ? null
                    : const Border(top: BorderSide(color: SaafColors.divider)),
              ),
              child: Row(
                spacing: 10,
                children: [
                  // The reorder level is shown, so "5 left" under "All stock OK" reads right:
                  // a product is low only at or below its own level (the Ledger API's rule).
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: i.name,
                        children: [
                          TextSpan(
                            text: '  · reorder at ${_count(i.reorderLevel)}',
                            style: SaafType.meta,
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SaafType.body,
                    ),
                  ),
                  Text(
                    _count(i.left),
                    style: SaafType.body.copyWith(
                      fontWeight: FontWeight.w700,
                      color: SaafColors.textStrong,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    child: Text('left', style: SaafType.meta),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
