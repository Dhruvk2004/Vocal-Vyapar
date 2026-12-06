// A saved sale's bill (S23, owner: Dhruv), Saaf Card: the shop, who it's for and when, each line
// with qty, price and line total, the bill total with cash or credit, then the customer's previous
// due, this credit and what they owe now (the biggest number). Opened from a saved entry on Today
// or See all, by the owner or the helper. "Show customer" puts the bill alone on the screen to turn
// round to the customer. Screen only: no payment, no sharing (D9). Contract 2's bill has no past
// entries, so the canvas's "Past entries" line is left out. Amounts are shown as sent (rule 3).
import 'dart:async';

import 'package:flutter/material.dart';

import '../../ledger/ledger_reads.dart';
import '../../ledger/read_loader.dart';
import '../../share/pdf_docs.dart';
import '../../share/share_pdf.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';
import '../home/home_parts.dart';

class BillScreen extends StatefulWidget {
  const BillScreen({
    super.key,
    required this.entryId,
    required this.reads,
    this.share = sharePdf,
  });

  final String entryId;
  final LedgerReads reads;

  /// Sends the bill's PDF to the share sheet (WhatsApp, Save to Files).
  final PdfSharer share;

  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen> {
  late final _bill = ReadLoader<Bill>(
    () => widget.reads.bill(widget.entryId),
    isSample: widget.reads.isSample,
    what: 'this bill',
  );

  @override
  void initState() {
    super.initState();
    unawaited(_bill.load());
  }

  @override
  void dispose() {
    _bill.dispose();
    super.dispose();
  }

  bool _sharing = false;

  /// The bill as a PDF, to send on WhatsApp or save. Numbers exactly as on screen.
  Future<void> _sharePdf(Bill bill) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sharing = true);
    try {
      final bytes = await billPdf(bill);
      await widget.share(bytes, pdfFileName('bill', bill.customer, bill.time));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Couldn’t make the PDF. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _showCustomer(Bill bill) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => CustomerBillView(bill: bill),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: SaafColors.screen,
        surfaceTintColor: SaafColors.screen,
        titleSpacing: 0,
        shape: const Border(bottom: BorderSide(color: SaafColors.divider)),
        actions: [
          ListenableBuilder(
            listenable: _bill,
            builder: (context, _) {
              final bill = _bill.value;
              return IconButton(
                onPressed: bill == null || _sharing
                    ? null
                    : () => _sharePdf(bill),
                tooltip: 'Share PDF',
                icon: const Icon(
                  Icons.picture_as_pdf_outlined,
                  color: SaafColors.blueText,
                ),
              );
            },
          ),
          const SizedBox(width: 8),
        ],
        title: Text(
          'Bill',
          style: SaafType.row.copyWith(
            fontWeight: FontWeight.w700,
            color: SaafColors.textStrong,
          ),
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _bill,
          builder: (context, _) {
            final bill = _bill.value;
            final problem = _bill.problem;
            return Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _bill.load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                      children: [
                        if (_bill.isSample) ...[
                          const SampleDataNote(),
                          const SizedBox(height: 12),
                        ],
                        if (problem != null) ...[
                          ProblemBanner(text: problem),
                          const SizedBox(height: 12),
                        ],
                        if (bill != null)
                          BillCard(bill: bill)
                        else if (problem == null)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: CircularProgressIndicator()),
                          ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: SaafColors.divider)),
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          onPressed: bill == null
                              ? null
                              : () => _showCustomer(bill),
                          style: _buttonStyle,
                          child: const _Label(
                            icon: Icons.person_outline,
                            text: 'Show customer',
                          ),
                        ),
                      ),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: SaafColors.blueText,
                            side: const BorderSide(
                              color: SaafColors.frame,
                              width: 1.5,
                            ),
                            minimumSize: const Size.fromHeight(56),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                SaafShape.cardRadius,
                              ),
                            ),
                          ),
                          child: const _Label(
                            icon: Icons.chevron_left,
                            text: 'Back',
                          ),
                        ),
                      ),
                    ],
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

final _buttonStyle = FilledButton.styleFrom(
  minimumSize: const Size.fromHeight(56),
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(SaafShape.cardRadius),
  ),
);

class _Label extends StatelessWidget {
  const _Label({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Icon(icon, size: 20),
        Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}

/// The bill alone, to turn the phone round to the customer.
class CustomerBillView extends StatelessWidget {
  const CustomerBillView({super.key, required this.bill});

  final Bill bill;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SaafColors.card,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: BillCard(bill: bill),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: _buttonStyle,
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The bill as the customer reads it.
class BillCard extends StatelessWidget {
  const BillCard({super.key, required this.bill});

  final Bill bill;

  @override
  Widget build(BuildContext context) {
    final b = bill;
    final totalDue = b.totalDue;
    final strong = SaafType.body.copyWith(
      fontWeight: FontWeight.w600,
      color: SaafColors.textStrong,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: SaafColors.screen,
        borderRadius: BorderRadius.circular(SaafShape.panelRadius),
        border: Border.all(color: SaafColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Column(
            spacing: 2,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 8,
                children: [
                  const Icon(
                    Icons.storefront_outlined,
                    size: 20,
                    color: SaafColors.blueButton,
                  ),
                  Flexible(
                    child: Text(
                      b.shopName,
                      textAlign: TextAlign.center,
                      style: SaafType.title.copyWith(
                        fontSize: 20,
                        height: 26 / 20,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'Bill · ${b.customer ?? 'Cash sale'}',
                textAlign: TextAlign.center,
                style: SaafType.row.copyWith(
                  fontWeight: FontWeight.w600,
                  color: SaafColors.blueText,
                ),
              ),
              Text(
                '${formatBillTime(b.time)} · by ${b.enteredBy}',
                textAlign: TextAlign.center,
                style: SaafType.meta.copyWith(
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const DashedLine(),
          for (final i in b.items)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: i.name,
                      children: [
                        TextSpan(
                          text: ' × ${i.qty} @ ${formatRupees(i.unitPrice)}',
                          style: const TextStyle(color: SaafColors.textMuted),
                        ),
                      ],
                    ),
                    style: SaafType.row,
                  ),
                ),
                Text(
                  formatRupees(i.lineTotal),
                  style: SaafType.row.copyWith(
                    fontWeight: FontWeight.w600,
                    color: SaafColors.textStrong,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: SaafColors.divider)),
            ),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(
                    'Bill total',
                    style: SaafType.body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: SaafColors.textBody,
                    ),
                  ),
                ),
                _PaymentPill(payment: b.payment),
                Text(
                  formatRupees(b.total),
                  style: SaafType.title.copyWith(
                    fontSize: 22,
                    height: 28 / 22,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          if (totalDue != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: SaafColors.card,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                spacing: 2,
                children: [
                  if (b.previousDue case final v?)
                    _DueLine(label: 'Previous due', value: v, style: strong),
                  if (b.thisCredit case final v?)
                    _DueLine(
                      label: '+ Credit on this bill',
                      value: v,
                      style: strong,
                    ),
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.only(top: 6),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: SaafColors.border)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      spacing: 8,
                      children: [
                        Text(
                          'Total due',
                          style: SaafType.row.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: SaafColors.textStrong,
                          ),
                        ),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              formatRupees(totalDue),
                              style: SaafType.title.copyWith(
                                fontSize: 48,
                                height: 52 / 48,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const DashedLine(),
          Text(
            'Thank you! · Made with Vocal Vyapar',
            textAlign: TextAlign.center,
            style: SaafType.meta.copyWith(fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

class _PaymentPill extends StatelessWidget {
  const _PaymentPill({required this.payment});

  final PaymentKind payment;

  @override
  Widget build(BuildContext context) {
    return switch (payment) {
      PaymentKind.credit => Pill(
        text: 'Credit',
        icon: Icons.menu_book_outlined,
        fg: SaafColors.amberText,
        bg: SaafColors.amberTint,
        iconColor: SaafColors.amber,
      ),
      PaymentKind.cash => Pill(
        text: 'Cash',
        icon: Icons.payments_outlined,
        fg: SaafColors.greenText,
        bg: SaafColors.greenTint,
        iconColor: SaafColors.green,
      ),
    };
  }
}

class _DueLine extends StatelessWidget {
  const _DueLine({
    required this.label,
    required this.value,
    required this.style,
  });

  final String label;
  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 26),
      child: Row(
        spacing: 8,
        children: [
          Expanded(child: Text(label, style: SaafType.body)),
          Text(formatRupees(value), style: style),
        ],
      ),
    );
  }
}

/// The torn-receipt line above and below the items.
class DashedLine extends StatelessWidget {
  const DashedLine({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 1.5,
      width: double.infinity,
      child: CustomPaint(painter: _DashPainter()),
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = SaafColors.frame
      ..strokeWidth = size.height;
    const dash = 5.0;
    const gap = 4.0;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += dash + gap) {
      final end = x + dash < size.width ? x + dash : size.width;
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => false;
}
