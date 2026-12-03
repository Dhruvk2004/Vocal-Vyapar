// The owner's Credit tab (S26, owner: Dhruv), Saaf Card: total credit due on top with how many are
// over their limit, then every customer who owes, highest due first, each with a limit bar (over the
// limit in amber), and a mic to record a payment by voice. Amounts are shown as the Ledger API sent
// them (rule 3); the bar's length is the only thing read from them, for drawing.
import 'package:flutter/material.dart';

import '../../ledger/ledger_reads.dart';
import '../../ledger/read_loader.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';
import '../home/home_parts.dart';

class CreditTab extends StatelessWidget {
  const CreditTab({super.key, required this.credit, this.onSpeak});

  final ReadLoader<CreditList> credit;

  /// Opens the counter, to say a payment. Null without the token route.
  final VoidCallback? onSpeak;

  @override
  Widget build(BuildContext context) {
    final list = RefreshIndicator(
      onRefresh: credit.load,
      child: ListenableBuilder(
        listenable: credit,
        builder: (context, _) {
          final value = credit.value;
          final problem = credit.problem;
          final customers = value == null
              ? null
              : byHighestDue(value.customers);
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              if (credit.isSample) ...[
                const SampleDataNote(),
                const SizedBox(height: 14),
              ],
              if (problem != null) ...[
                ProblemBanner(text: problem),
                const SizedBox(height: 12),
              ],
              if (value == null && problem == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (value != null) ...[
                CreditTotal(credit: value),
                const SizedBox(height: 14),
                if (customers!.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No one owes anything right now.',
                      textAlign: TextAlign.center,
                      style: SaafType.body.copyWith(
                        color: SaafColors.textMuted,
                      ),
                    ),
                  )
                else ...[
                  Text(
                    'Highest due first',
                    style: SaafType.meta.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  for (final c in customers) ...[
                    CreditRow(customer: c),
                    const SizedBox(height: 2),
                  ],
                ],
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
          child: _PaymentHint(onSpeak: onSpeak),
        ),
      ],
    );
  }
}

/// Highest due first. Only orders the rows; nothing is added up (rule 3).
List<CreditCustomer> byHighestDue(List<CreditCustomer> customers) =>
    [...customers]..sort((a, b) => _amount(b.due).compareTo(_amount(a.due)));

double _amount(String decimal) => double.tryParse(decimal) ?? 0;

/// "Total credit due ₹1,520 · 5 customers · 1 over limit".
class CreditTotal extends StatelessWidget {
  const CreditTotal({super.key, required this.credit});

  final CreditList credit;

  @override
  Widget build(BuildContext context) {
    final n = credit.customersWithDues;
    final over = credit.overLimit;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: SaafColors.blueTint,
        borderRadius: BorderRadius.circular(SaafShape.panelRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            'Total credit due',
            style: SaafType.body.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: SaafColors.blueText,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(formatRupees(credit.totalDue), style: SaafType.total),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$n ${n == 1 ? 'customer' : 'customers'}',
                style: SaafType.body,
              ),
              if (over > 0)
                _Pill(
                  text: '$over over limit',
                  icon: Icons.warning_amber_rounded,
                  fg: SaafColors.amberText,
                  bg: SaafColors.amberTint,
                  iconColor: SaafColors.amber,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One customer: initials, name and due, the limit with what's over or paid today, and the bar.
class CreditRow extends StatelessWidget {
  const CreditRow({super.key, required this.customer});

  final CreditCustomer customer;

  @override
  Widget build(BuildContext context) {
    final c = customer;
    final over = c.overBy;
    final paid = c.receivedToday;
    final money = SaafType.row.copyWith(
      fontWeight: FontWeight.w700,
      color: SaafColors.textStrong,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: over == null ? SaafColors.screen : SaafColors.amberTint,
        borderRadius: BorderRadius.circular(SaafShape.cardRadius),
      ),
      child: Row(
        spacing: 12,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: over == null
                ? SaafColors.blueTint
                : SaafColors.amberTrack,
            child: Text(
              initials(c.name),
              style: SaafType.meta.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: over == null
                    ? SaafColors.blueText
                    : SaafColors.amberText,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SaafType.row.copyWith(
                          fontWeight: FontWeight.w600,
                          color: SaafColors.textStrong,
                        ),
                      ),
                    ),
                    Text(formatRupees(c.due), style: money),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'limit ${formatRupees(c.limit)}',
                      style: SaafType.meta.copyWith(
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (over != null)
                      _Pill(
                        text: '${formatRupees(over)} over',
                        icon: Icons.warning_amber_rounded,
                        fg: SaafColors.amberText,
                        bg: SaafColors.amberTrack,
                        iconColor: SaafColors.amber,
                      ),
                    if (paid != null)
                      _Pill(
                        text: '${formatRupees(paid)} received today',
                        icon: Icons.check,
                        fg: SaafColors.greenText,
                        bg: SaafColors.greenTint,
                        iconColor: SaafColors.green,
                      ),
                  ],
                ),
                LimitBar(due: c.due, limit: c.limit),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Lakshmi garu" → "LG"; one word → its first two letters.
String initials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return '?';
  if (words.length == 1) {
    final w = words.first;
    return w.substring(0, w.length < 2 ? w.length : 2).toUpperCase();
  }
  return words.take(2).map((w) => w[0]).join().toUpperCase();
}

/// Due against the limit: green up to the limit; past it the bar is the due, the part over the
/// limit amber, with a mark where the limit is.
class LimitBar extends StatelessWidget {
  const LimitBar({super.key, required this.due, required this.limit});

  final String due;
  final String limit;

  @override
  Widget build(BuildContext context) {
    final d = _amount(due);
    final l = _amount(limit);
    if (l <= 0 || d < 0) return const SizedBox.shrink();
    final over = d > l;
    final green = over ? l / d : d / l;
    return ExcludeSemantics(
      child: SizedBox(
        height: 14,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            return Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: over ? SaafColors.amber : SaafColors.divider,
                    borderRadius: BorderRadius.circular(SaafShape.chipRadius),
                  ),
                ),
                Container(
                  height: 6,
                  width: w * green.clamp(0, 1),
                  decoration: BoxDecoration(
                    color: SaafColors.green,
                    borderRadius: BorderRadius.circular(SaafShape.chipRadius),
                  ),
                ),
                if (over)
                  Positioned(
                    left: w * green - 1,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      width: 2,
                      decoration: BoxDecoration(
                        color: SaafColors.textStrong,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(SaafShape.chipRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Icon(icon, size: 16, color: iconColor),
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

/// S26: "Got a payment? Say: “Lakshmi garu ne 100 diye”" with the mic.
class _PaymentHint extends StatelessWidget {
  const _PaymentHint({required this.onSpeak});

  final VoidCallback onSpeak;

  static const example = '“Lakshmi garu ne 100 diye”';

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
                text: 'Got a payment? Say: ',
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
            label: 'Speak, record a payment',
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
