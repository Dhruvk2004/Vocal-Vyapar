// The two homes (owner: Dhruv), navigation as R22 settles it from the Saaf Card canvas.
// Owner (S04): bottom bar Today · Credit · Stock; Today has the summary tiles, Total due, the shop
// code and the latest entries (See all opens S29), with Tap to Speak pinned above the bar.
// Helper (S03): no bar, one home with the Speak mic and their latest entries. Both: a ⋮ menu with
// Language, Replay a recorded call and Sign out.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../account/account_api.dart';
import '../../brand/vocal_vyapar_logo.dart';
import '../../call/live_sitting.dart';
import '../../language/call_language.dart';
import '../../ledger/approvals.dart';
import '../../ledger/ledger_reads.dart';
import '../../ledger/read_loader.dart';
import '../../ledger/today_loader.dart';
import '../../notify/approval_pushes.dart';
import '../../share/pdf_docs.dart';
import '../../share/share_pdf.dart';
import '../../theme/saaf_tokens.dart';
import '../account/shop_code_panel.dart';
import '../approval/approval_screen.dart';
import '../bill/bill_screen.dart';
import '../counter/bill_card.dart';
import '../credit/credit_tab.dart';
import '../entries/today_entries_page.dart';
import '../language/language_picker_screen.dart';
import '../live/live_call_page.dart';
import '../replay/replay_screens.dart';
import '../stock/stock_tab.dart';
import 'home_parts.dart';

enum HomeTab { today, credit, stock }

/// How many of today's entries a home shows before "See all".
const homeEntries = 4;

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.me,
    required this.reads,
    required this.languages,
    required this.onSignOut,
    this.newSitting,
    this.approvals,
    this.pushes,
    this.share = sharePdf,
  });

  /// From `GET /me`: the shop, the role (the server's, D24) and, for owners, the shop code.
  final Me me;
  final LedgerReads reads;
  final LanguageController languages;
  final VoidCallback onSignOut;

  /// Set when the token route is configured: Start counter / Speak.
  final LiveSitting Function()? newSitting;

  /// The owner's approvals (contract 4): the Today banner and S20.
  final Approvals? approvals;

  /// Approval pushes (FCM), in the Firebase build.
  final ApprovalPushes? pushes;

  /// Sends a PDF to the share sheet (WhatsApp, Save to Files); swapped in tests.
  final PdfSharer share;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TodayLoader _today = TodayLoader(
    widget.reads,
    role: widget.me.role,
  );
  late final ReadLoader<CreditList> _credit = ReadLoader(
    widget.reads.creditList,
    isSample: widget.reads.isSample,
    what: 'the credit list',
  );
  late final ReadLoader<List<StockItem>> _stock = ReadLoader(
    widget.reads.stockList,
    isSample: widget.reads.isSample,
    what: 'the stock list',
  );
  HomeTab _tab = HomeTab.today;

  bool get _owner => widget.me.role == ShopRole.owner;

  final _pushSubs = <StreamSubscription<Object>>[];

  @override
  void initState() {
    super.initState();
    _reload();
    final pushes = widget.pushes;
    if (pushes != null) {
      if (_owner) {
        _pushSubs
          ..add(pushes.opened.listen(_openApproval))
          ..add(pushes.arrived.listen(_onPush));
      }
      // Every role registers its phone (contract 4); only owners get approval pushes.
      unawaited(pushes.start());
    }
  }

  @override
  void dispose() {
    for (final s in _pushSubs) {
      unawaited(s.cancel());
    }
    _today.dispose();
    _credit.dispose();
    _stock.dispose();
    super.dispose();
  }

  /// Today's list, and the owner's credit and stock (S26, S27 are owner only).
  void _reload() {
    unawaited(_today.load());
    if (_owner) {
      unawaited(_credit.load());
      unawaited(_stock.load());
    }
  }

  void _select(HomeTab tab) {
    setState(() => _tab = tab);
    // Opening Credit or Stock shows the latest.
    final loader = switch (tab) {
      HomeTab.today => null,
      HomeTab.credit => _credit,
      HomeTab.stock => _stock,
    };
    if (loader != null && !loader.loading) unawaited(loader.load());
  }

  /// [focus] says which tab's mic opened it, so the card fits a due, a payment or new stock.
  Future<void> _openCounter([CounterFocus focus = CounterFocus.sale]) async {
    final newSitting = widget.newSitting;
    if (newSitting == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LiveCallPage(
          newSitting: newSitting,
          shopName: widget.me.shopName,
          focus: focus,
          onShareBill: _shareBill,
        ),
      ),
    );
    // Back from the counter: what was saved there shows here (G7).
    if (mounted) _reload();
  }

  /// S20, from the Today banner or a tapped push. Back here, the lists show the answer.
  Future<void> _openApproval(String id) async {
    final approvals = widget.approvals;
    if (approvals == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ApprovalScreen(id: id, approvals: approvals),
      ),
    );
    if (mounted) _reload();
  }

  /// S28 as a PDF, from the Credit tab: every line that moved this customer's due, to send on
  /// WhatsApp or save. The Ledger API sends the lines and dues; the PDF only prints them.
  Future<void> _shareStatement(CreditCustomer customer) async {
    final id = customer.id;
    if (id == null) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Making ${customer.name}’s statement…'),
        duration: const Duration(seconds: 2),
      ),
    );
    try {
      final statement = await widget.reads.statement(id);
      final now = DateTime.now();
      final bytes = await statementPdf(
        statement,
        shopName: widget.me.shopName,
        printedAt: now,
      );
      await widget.share(bytes, pdfFileName('statement', statement.name, now));
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Couldn’t make ${customer.name}’s statement. Try again.',
          ),
        ),
      );
    }
  }

  /// A just-saved sale's bill as a PDF, from the counter's "Saved" card: the same bill as S23,
  /// read from the Ledger API by the saved entry's id.
  Future<void> _shareBill(String txnId) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Making the bill…'),
        duration: Duration(seconds: 2),
      ),
    );
    try {
      final bill = await widget.reads.bill(txnId);
      final bytes = await billPdf(bill);
      await widget.share(bytes, pdfFileName('bill', bill.customer, bill.time));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Couldn’t make the bill. Try again.')),
      );
    }
  }

  /// S23, from a saved entry on Today or See all.
  void _openBill(LedgerEntry entry) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BillScreen(entryId: entry.id, reads: widget.reads),
      ),
    ),
  );

  /// A push while the app is open: Android shows nothing, so say it here.
  void _onPush(ApprovalPush push) {
    if (!mounted) return;
    _reload();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          push.body ?? push.title ?? 'A helper is asking for approval.',
        ),
        duration: const Duration(seconds: 10),
        action: SnackBarAction(
          label: 'View',
          onPressed: () => unawaited(_openApproval(push.id)),
        ),
      ),
    );
  }

  void _onMenu(HomeMenuItem item) {
    final navigator = Navigator.of(context);
    switch (item) {
      case HomeMenuItem.language:
        unawaited(
          navigator.push(
            MaterialPageRoute<void>(
              builder: (_) => LanguagePickerScreen(
                languages: widget.languages,
                closeOnSave: true,
              ),
            ),
          ),
        );
      case HomeMenuItem.replays:
        unawaited(
          navigator.push(
            MaterialPageRoute<void>(
              builder: (_) => ReplayPickerScreen(shopName: widget.me.shopName),
            ),
          ),
        );
      case HomeMenuItem.signOut:
        widget.onSignOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.newSitting == null ? null : _openCounter;
    return Scaffold(
      appBar: _HomeBar(
        me: widget.me,
        languages: widget.languages,
        onMenu: _onMenu,
      ),
      body: SafeArea(
        child: _owner
            ? IndexedStack(
                index: _tab.index,
                children: [
                  _TodayList(
                    today: _today,
                    me: widget.me,
                    onStart: start,
                    onDues: () => _select(HomeTab.credit),
                    onApproval: widget.approvals == null
                        ? null
                        : (id) => unawaited(_openApproval(id)),
                    onOpenBill: _openBill,
                  ),
                  CreditTab(
                    credit: _credit,
                    onShareStatement: (c) => unawaited(_shareStatement(c)),
                    onSpeak: start == null
                        ? null
                        : () => unawaited(_openCounter(CounterFocus.credit)),
                  ),
                  StockTab(
                    stock: _stock,
                    onSpeak: start == null
                        ? null
                        : () => unawaited(_openCounter(CounterFocus.stock)),
                  ),
                ],
              )
            : _TodayList(
                today: _today,
                me: widget.me,
                onStart: start,
                onOpenBill: _openBill,
              ),
      ),
      bottomNavigationBar: _owner
          ? DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: SaafColors.divider)),
              ),
              child: NavigationBar(
                selectedIndex: _tab.index,
                onDestinationSelected: (i) => _select(HomeTab.values[i]),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    label: 'Today',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.menu_book_outlined),
                    label: 'Credit',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.inventory_2_outlined),
                    label: 'Stock',
                  ),
                ],
              ),
            )
          : null,
    );
  }
}

enum HomeMenuItem {
  language('Language', Icons.translate),
  replays('Replay a recorded call', Icons.play_circle_outline),
  signOut('Sign out', Icons.logout);

  const HomeMenuItem(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _HomeBar extends StatelessWidget implements PreferredSizeWidget {
  const _HomeBar({
    required this.me,
    required this.languages,
    required this.onMenu,
  });

  final Me me;

  /// The agent's starting language, shown next to Language in the menu.
  final LanguageController languages;
  final ValueChanged<HomeMenuItem> onMenu;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      toolbarHeight: 64,
      backgroundColor: SaafColors.screen,
      surfaceTintColor: SaafColors.screen,
      titleSpacing: 16,
      title: Row(
        spacing: 12,
        children: [
          const VocalVyaparLogo(size: 36),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  me.shopName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SaafType.row.copyWith(
                    fontWeight: FontWeight.w700,
                    color: SaafColors.textStrong,
                  ),
                ),
                Text(me.role.label, style: SaafType.meta),
              ],
            ),
          ),
        ],
      ),
      actions: [
        PopupMenuButton<HomeMenuItem>(
          tooltip: 'More',
          icon: const Icon(Icons.more_vert, color: SaafColors.textBody),
          constraints: const BoxConstraints(minWidth: 112, maxWidth: 320),
          color: SaafColors.screen,
          surfaceTintColor: SaafColors.screen,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SaafShape.rowRadius),
            side: const BorderSide(color: SaafColors.border),
          ),
          onSelected: onMenu,
          itemBuilder: (_) => [
            for (final item in HomeMenuItem.values)
              PopupMenuItem(
                value: item,
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(item.icon, color: SaafColors.textBody),
                    Flexible(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SaafType.body,
                      ),
                    ),
                    if (item == HomeMenuItem.language &&
                        languages.language != null)
                      Text(
                        languages.language!.nativeName,
                        style: SaafType.meta.copyWith(
                          color: SaafColors.blueText,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// The owner's Today tab and the helper's home: same list, different top.
class _TodayList extends StatelessWidget {
  const _TodayList({
    required this.today,
    required this.me,
    this.onStart,
    this.onDues,
    this.onApproval,
    this.onOpenBill,
  });

  final TodayLoader today;
  final Me me;
  final VoidCallback? onStart;

  /// The owner's Total due row opens the Credit tab.
  final VoidCallback? onDues;

  /// Opens a held sale (S20); null without approvals.
  final ValueChanged<String>? onApproval;

  /// Opens a saved entry's bill (S23).
  final ValueChanged<LedgerEntry>? onOpenBill;

  void _seeAll(BuildContext context) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TodayEntriesPage(
          today: today,
          showEnteredBy: me.role == ShopRole.owner,
          onOpenBill: onOpenBill,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final owner = me.role == ShopRole.owner;
    final code = me.shopCode;
    final onStart = this.onStart;
    final heading = SaafType.row.copyWith(
      fontWeight: FontWeight.w700,
      color: SaafColors.textStrong,
    );
    final list = RefreshIndicator(
      onRefresh: today.load,
      child: ListenableBuilder(
        listenable: today,
        builder: (context, _) {
          final entries = today.entries;
          final summary = today.summary;
          final problem = today.problem;
          final onApproval = this.onApproval;
          // S04: approvals first, when there are any.
          final waiting = owner && onApproval != null
              ? [
                  ...?entries?.where(
                    (e) =>
                        e.status == EntryStatus.pending && e.approvalId != null,
                  ),
                ]
              : const <LedgerEntry>[];
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              if (today.isSample) ...[
                const SampleDataNote(),
                const SizedBox(height: 14),
              ],
              for (final e in waiting) ...[
                ApprovalBanner(
                  entry: e,
                  onView: () => onApproval!(e.approvalId!),
                ),
                const SizedBox(height: 14),
              ],
              if (owner && summary != null) ...[
                Text('Today’s summary', style: SaafType.title),
                const SizedBox(height: 10),
                SummaryTiles(summary: summary),
                const SizedBox(height: 10),
                TotalDueRow(summary: summary, onTap: onDues),
                const SizedBox(height: 16),
              ],
              if (owner && code != null) ...[
                ShopCodePanel(code: code),
                const SizedBox(height: 16),
              ],
              if (!owner && onStart != null) ...[
                const SizedBox(height: 8),
                SpeakOrb(onTap: onStart),
                const SizedBox(height: 28),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      owner ? 'Today’s entries' : 'My entries today',
                      style: heading,
                    ),
                  ),
                  if (entries != null && entries.isNotEmpty)
                    TextButton(
                      onPressed: () => _seeAll(context),
                      style: TextButton.styleFrom(
                        foregroundColor: SaafColors.blueText,
                        textStyle: SaafType.body.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('See all'),
                    ),
                ],
              ),
              if (problem != null) ...[
                ProblemBanner(text: problem),
                const SizedBox(height: 8),
              ],
              if (entries == null && problem == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (entries != null && entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    onStart == null
                        ? 'No entries yet today.'
                        : 'No entries yet today. Tap to Speak and say the sale.',
                    textAlign: TextAlign.center,
                    style: SaafType.body.copyWith(color: SaafColors.textMuted),
                  ),
                )
              else if (entries != null)
                // The latest few; "See all" has the rest (S29).
                for (final (i, e) in entries.take(homeEntries).indexed)
                  EntryRow(
                    entry: e,
                    showEnteredBy: owner,
                    first: i == 0,
                    onTap: hasBill(e) && onOpenBill != null
                        ? () => onOpenBill!(e)
                        : null,
                  ),
            ],
          );
        },
      ),
    );
    if (!owner || onStart == null) return list;
    // S04: Speak stays in reach under the list, above the bar.
    return Column(
      children: [
        Expanded(child: list),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: FilledButton.icon(
            onPressed: onStart,
            icon: const Icon(Icons.mic_none),
            label: const Text('Tap to Speak'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(SaafShape.cardRadius),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
