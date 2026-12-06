// The card once a sale is over (canvas S17, S21, S22, S24, Saaf Card): saved, not saved because
// the owner said no or didn't answer, or removed by undo. Owner: Dhruv.
// Every amount is one the worker sent: the saved total and `customer_balance` (R8).
import 'package:flutter/material.dart';

import '../../contracts/agent_event.dart';
import '../../state/call_state.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';
import 'bill_parts.dart';

class OutcomeCard extends StatelessWidget {
  const OutcomeCard({super.key, required this.outcome, this.onShareBill});

  final CardOutcome outcome;

  /// "Share bill (PDF)" on a saved sale, with the saved entry's id. No button when null.
  final Future<void> Function(String txnId)? onShareBill;

  @override
  Widget build(BuildContext context) {
    final o = outcome;
    final (Color border, Widget header) = switch (o) {
      SavedOutcome() => (
        SaafColors.green,
        _Header(
          icon: Icons.check,
          iconFg: SaafColors.screen,
          iconBg: SaafColors.green,
          text: o.approvedByOwner ? 'Owner approved · Saved' : 'Saved',
          color: SaafColors.greenText,
        ),
      ),
      NotSavedOutcome(expired: true) => (
        SaafColors.amber,
        const _Header(
          icon: Icons.timer_off_outlined,
          iconFg: SaafColors.textStrong,
          iconBg: SaafColors.amber,
          text: 'No answer from owner · Not saved',
          color: SaafColors.amberText,
        ),
      ),
      NotSavedOutcome() => (
        SaafColors.redButton,
        const _Header(
          icon: Icons.close,
          iconFg: SaafColors.screen,
          iconBg: SaafColors.redButton,
          text: 'Owner said no · Not saved',
          color: SaafColors.redText,
        ),
      ),
      UndoneOutcome() => (
        SaafColors.frame,
        const _Header(
          icon: Icons.undo,
          iconFg: SaafColors.textBody,
          iconBg: SaafColors.border,
          text: 'Removed · entry undone',
          color: SaafColors.textBody,
        ),
      ),
    };

    final bill = o.bill;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SaafColors.screen,
        borderRadius: BorderRadius.circular(SaafShape.panelRadius),
        border: Border.all(color: border, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          header,
          if (bill?.customerName != null)
            CustomerRow(name: bill!.customerName!, isNew: bill.customerIsNew),
          if (bill != null && bill.items.isNotEmpty)
            ItemsSummary(items: bill.items),
          ..._totals(o, bill),
          if (o case SavedOutcome(:final saved)
              when onShareBill != null &&
                  bill?.intent != 'payment' &&
                  bill?.intent != 'restock')
            OutlinedButton.icon(
              onPressed: () => onShareBill!(saved.txnId),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Share bill (PDF)'),
              style: OutlinedButton.styleFrom(
                foregroundColor: SaafColors.blueText,
                minimumSize: const Size.fromHeight(SaafShape.minTap),
                side: const BorderSide(color: SaafColors.frame, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SaafShape.cardRadius),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _totals(CardOutcome o, DraftSnapshot? bill) {
    switch (o) {
      case SavedOutcome(:final saved):
        return [
          TotalRow(
            payment: PaymentChip(payment: saved.payment),
            label: bill?.intent == 'payment' ? 'Received' : 'Total',
            total: saved.total,
            size: 36,
          ),
          if (saved.customerBalance != null)
            _Panel(
              color: SaafColors.greenTint,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Total due now',
                      style: SaafType.body.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    formatRupees(saved.customerBalance!),
                    style: SaafType.title.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          for (final warning in saved.warnings) _Warning(text: warning),
        ];
      case NotSavedOutcome():
        return [
          TotalRow(
            payment: bill?.payment == null
                ? null
                : PaymentChip(payment: bill!.payment!),
            label: 'Not saved',
            total: bill?.total,
            size: 36,
          ),
        ];
      case UndoneOutcome(:final undone):
        return [
          TotalRow(
            payment: null,
            label: 'Removed',
            total: undone.total,
            size: 36,
          ),
        ];
    }
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.icon,
    required this.iconFg,
    required this.iconBg,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final Color iconFg;
  final Color iconBg;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 10,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(shape: BoxShape.circle, color: iconBg),
          child: Icon(icon, size: 18, color: iconFg),
        ),
        Expanded(
          child: Text(
            text,
            style: SaafType.body.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }
}

/// A warning the Ledger API sent with the save, such as low stock.
class _Warning extends StatelessWidget {
  const _Warning({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      color: SaafColors.amberTint,
      child: Row(
        spacing: 10,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 20,
            color: SaafColors.amberText,
          ),
          Expanded(
            child: Text(
              text,
              style: SaafType.body.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: SaafColors.amberText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
