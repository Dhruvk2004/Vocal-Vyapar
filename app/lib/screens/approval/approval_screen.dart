// The owner's approval (S20, owner: Dhruv), Saaf Card: who is asking and why, how long the sale has
// been on hold, the customer's limit with the due before and after this credit, the items, and
// Approve / Reject (contract 4). Opened from the push or the home's banner. Once answered (or
// already answered, or expired) it says what happened instead of offering the buttons. Amounts are
// shown as the Ledger API sent them (rule 3).
import 'dart:async';

import 'package:flutter/material.dart';

import '../../ledger/approvals.dart';
import '../../theme/saaf_tokens.dart';
import '../../ui/display_format.dart';
import '../credit/credit_tab.dart';
import '../home/home_parts.dart';

class ApprovalScreen extends StatefulWidget {
  const ApprovalScreen({
    super.key,
    required this.id,
    required this.approvals,
    this.now = DateTime.now,
  });

  final String id;
  final Approvals approvals;
  final DateTime Function() now;

  @override
  State<ApprovalScreen> createState() => _ApprovalScreenState();
}

class _ApprovalScreenState extends State<ApprovalScreen> {
  ApprovalDetail? _detail;
  String? _loadProblem;
  bool _loading = true;

  /// The answer to this owner's decision, or the status the approval already had.
  ApprovalStatus? _outcome;
  Decision? _sending;
  String? _sendProblem;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadProblem = null;
    });
    try {
      final d = await widget.approvals.fetch(widget.id);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _loading = false;
        if (d.status != ApprovalStatus.pending) _outcome = d.status;
      });
      // "On hold for 38 s" keeps counting while it waits.
      _tick?.cancel();
      if (_outcome == null) {
        _tick = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() {});
        });
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadProblem = switch (e) {
          ApprovalException(code: 'not_found') =>
            'This request isn’t there any more.',
          ApprovalException(code: 'unreachable') =>
            'Can’t reach the server. Check the internet and try again.',
          _ => 'Couldn’t load this request. Try again.',
        };
      });
    }
  }

  Future<void> _decide(Decision d) async {
    setState(() {
      _sending = d;
      _sendProblem = null;
    });
    try {
      final status = await widget.approvals.decide(widget.id, d);
      if (!mounted) return;
      _tick?.cancel();
      setState(() {
        _sending = null;
        _outcome = status;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = null;
        _sendProblem = e is ApprovalException && e.code == 'unreachable'
            ? 'Can’t reach the server. Your answer wasn’t sent; try again.'
            : 'Your answer wasn’t sent. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: SaafColors.screen,
        surfaceTintColor: SaafColors.screen,
        titleSpacing: 0,
        shape: const Border(bottom: BorderSide(color: SaafColors.divider)),
        title: Text(
          'Approval',
          style: SaafType.row.copyWith(
            fontWeight: FontWeight.w700,
            color: SaafColors.textStrong,
          ),
        ),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : d == null
            ? _LoadFailed(text: _loadProblem ?? '', onRetry: _load)
            : Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                      children: [
                        if (widget.approvals.isSample) ...[
                          const SampleDataNote(),
                          const SizedBox(height: 12),
                        ],
                        HoldBanner(
                          detail: d,
                          held: _outcome == null
                              ? widget.now().difference(d.heldSince)
                              : null,
                        ),
                        const SizedBox(height: 12),
                        CustomerCredit(detail: d),
                        if (d.items.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _Items(items: d.items),
                        ],
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: SaafColors.divider),
                      ),
                    ),
                    child: _outcome != null
                        ? Outcome(
                            status: _outcome!,
                            helper: d.helper,
                            onDone: () => Navigator.of(context).pop(_outcome),
                          )
                        : _Answer(
                            sending: _sending,
                            problem: _sendProblem,
                            onDecide: _decide,
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// "38 s", "2 min 5 s".
String formatHeld(Duration held) {
  final s = held.inSeconds < 0 ? 0 : held.inSeconds;
  if (s < 60) return '$s s';
  final rest = s % 60;
  return rest == 0 ? '${s ~/ 60} min' : '${s ~/ 60} min $rest s';
}

/// "Ramu is asking · Over credit limit · On hold for 38 s".
class HoldBanner extends StatelessWidget {
  const HoldBanner({super.key, required this.detail, this.held});

  final ApprovalDetail detail;

  /// How long it has waited; null once answered.
  final Duration? held;

  @override
  Widget build(BuildContext context) {
    final held = this.held;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: SaafColors.amberTint,
        borderRadius: BorderRadius.circular(SaafShape.cardRadius),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${detail.helper} is asking',
                  style: SaafType.body.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: SaafColors.textStrong,
                  ),
                ),
                Text(
                  detail.reason.label,
                  style: SaafType.body.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: SaafColors.amberText,
                  ),
                ),
              ],
            ),
          ),
          if (held != null)
            Text(
              'On hold\nfor ${formatHeld(held)}',
              textAlign: TextAlign.right,
              style: SaafType.meta.copyWith(
                fontWeight: FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

/// The customer, their limit, the due before and after this credit, and how far over it goes.
class CustomerCredit extends StatelessWidget {
  const CustomerCredit({super.key, required this.detail});

  final ApprovalDetail detail;

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final limit = d.limit;
    final newDue = d.newDue;
    final over = d.overBy;
    // A walk-in sale held for an unusual rate has no customer: named as the other screens do.
    final customer = d.customer ?? 'Cash sale';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: SaafColors.screen,
        borderRadius: BorderRadius.circular(SaafShape.panelRadius),
        border: Border.all(color: SaafColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            spacing: 12,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: SaafColors.blueTint,
                child: Text(
                  initials(customer),
                  style: SaafType.body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: SaafColors.blueText,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  customer,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SaafType.title.copyWith(fontSize: 20, height: 26 / 20),
                ),
              ),
              if (limit != null)
                Pill(
                  text: 'Limit ${formatRupees(limit)}',
                  icon: Icons.speed,
                  fg: SaafColors.textMuted,
                  bg: SaafColors.card,
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (d.previousDue case final v?)
            _Line(label: 'Previous due', value: formatRupees(v)),
          if (d.thisCredit case final v?)
            _Line(label: 'Credit on this entry', value: '+${formatRupees(v)}'),
          if (newDue != null) ...[
            const Divider(height: 8, color: SaafColors.border),
            Row(
              spacing: 8,
              children: [
                // The over-limit pill sits under the label, so a small phone keeps the amount whole.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        'New due',
                        style: SaafType.body.copyWith(
                          fontWeight: FontWeight.w500,
                          color: SaafColors.textMuted,
                        ),
                      ),
                      if (over != null)
                        Pill(
                          text: '${formatRupees(over)} over',
                          icon: Icons.warning_amber_rounded,
                          fg: SaafColors.amberText,
                          bg: SaafColors.amberTint,
                          iconColor: SaafColors.amber,
                        ),
                    ],
                  ),
                ),
                Text(
                  formatRupees(newDue),
                  style: SaafType.title.copyWith(
                    fontSize: 32,
                    height: 38 / 32,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            if (limit != null) LimitBar(due: newDue, limit: limit),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: SaafType.body)),
        Text(
          value,
          style: SaafType.body.copyWith(
            fontWeight: FontWeight.w600,
            color: SaafColors.textStrong,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// "In this entry": each item, its qty and price, and its line total.
class _Items extends StatelessWidget {
  const _Items({required this.items});

  final List<ApprovalItem> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: SaafColors.card,
        borderRadius: BorderRadius.circular(SaafShape.panelRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            'In this entry',
            style: SaafType.meta.copyWith(fontWeight: FontWeight.w600),
          ),
          for (final i in items)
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
                          text:
                              ' × ${i.qty}${i.unitPrice == null ? '' : ' @ ${formatRupees(i.unitPrice!)}'}',
                          style: const TextStyle(color: SaafColors.textMuted),
                        ),
                      ],
                    ),
                    style: SaafType.body,
                  ),
                ),
                if (i.lineTotal case final t?)
                  Text(
                    formatRupees(t),
                    style: SaafType.body.copyWith(
                      fontWeight: FontWeight.w700,
                      color: SaafColors.textStrong,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({
    required this.sending,
    required this.problem,
    required this.onDecide,
  });

  final Decision? sending;
  final String? problem;
  final ValueChanged<Decision> onDecide;

  @override
  Widget build(BuildContext context) {
    final busy = sending != null;
    Widget label(Decision d, IconData icon, String text, Color color) =>
        sending == d
        ? SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Icon(icon, size: 20),
              Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
            ],
          );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(SaafShape.cardRadius),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        if (problem case final p?) ProblemBanner(text: p),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: FilledButton(
                onPressed: busy ? null : () => onDecide(Decision.approve),
                style: FilledButton.styleFrom(
                  backgroundColor: SaafColors.greenButton,
                  minimumSize: const Size.fromHeight(56),
                  shape: shape,
                ),
                child: label(
                  Decision.approve,
                  Icons.check,
                  'Approve',
                  SaafColors.screen,
                ),
              ),
            ),
            Expanded(
              child: OutlinedButton(
                onPressed: busy ? null : () => onDecide(Decision.reject),
                style: OutlinedButton.styleFrom(
                  foregroundColor: SaafColors.redText,
                  side: const BorderSide(color: SaafColors.red, width: 1.5),
                  minimumSize: const Size.fromHeight(56),
                  shape: shape,
                ),
                child: label(
                  Decision.reject,
                  Icons.close,
                  'Reject',
                  SaafColors.redText,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// What happened, in place of the buttons.
class Outcome extends StatelessWidget {
  const Outcome({
    super.key,
    required this.status,
    required this.helper,
    required this.onDone,
  });

  final ApprovalStatus status;
  final String helper;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final (String text, IconData icon, Color fg, Color bg) = switch (status) {
      ApprovalStatus.approved => (
        'Approved. $helper’s sale is saved.',
        Icons.check_circle_outline,
        SaafColors.greenText,
        SaafColors.greenTint,
      ),
      ApprovalStatus.rejected => (
        'Rejected. $helper will hear it wasn’t saved.',
        Icons.cancel_outlined,
        SaafColors.redText,
        SaafColors.redTint,
      ),
      ApprovalStatus.expired => (
        'No answer in 2 minutes, so it wasn’t saved. $helper was told.',
        Icons.timer_off_outlined,
        SaafColors.textBody,
        SaafColors.card,
      ),
      // Not shown: a pending approval offers the buttons.
      ApprovalStatus.pending => (
        '',
        Icons.hourglass_empty,
        SaafColors.textBody,
        SaafColors.card,
      ),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(SaafShape.cardRadius),
          ),
          child: Row(
            spacing: 10,
            children: [
              Icon(icon, color: fg),
              Expanded(
                child: Text(
                  text,
                  style: SaafType.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
        FilledButton(
          onPressed: onDone,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 16,
        children: [
          ProblemBanner(text: text),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
