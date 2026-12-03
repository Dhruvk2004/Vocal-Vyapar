// The two homes (owner: Dhruv), navigation as R22 settles it from the Saaf Card canvas.
// Owner (S04): bottom bar Today · Credit · Stock; Today has the summary tiles, Total due, the shop
// code and today's entries, with Tap to Speak pinned above the bar. Helper (S03): no bar, one home
// with the Speak mic and their own entries. Both: a ⋮ menu with Language, Replay a recorded call
// and Sign out.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../account/account_api.dart';
import '../../brand/vocal_vyapar_logo.dart';
import '../../call/live_sitting.dart';
import '../../language/call_language.dart';
import '../../ledger/ledger_reads.dart';
import '../../ledger/today_loader.dart';
import '../../theme/saaf_tokens.dart';
import '../account/shop_code_panel.dart';
import '../language/language_picker_screen.dart';
import '../live/live_call_page.dart';
import '../replay/replay_screens.dart';
import 'home_parts.dart';

enum HomeTab { today, credit, stock }

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.me,
    required this.reads,
    required this.languages,
    required this.onSignOut,
    this.newSitting,
  });

  /// From `GET /me`: the shop, the role (the server's, D24) and, for owners, the shop code.
  final Me me;
  final LedgerReads reads;
  final LanguageController languages;
  final VoidCallback onSignOut;

  /// Set when the token route is configured: Start counter / Speak.
  final LiveSitting Function()? newSitting;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TodayLoader _today = TodayLoader(
    widget.reads,
    role: widget.me.role,
  );
  HomeTab _tab = HomeTab.today;

  bool get _owner => widget.me.role == ShopRole.owner;

  @override
  void initState() {
    super.initState();
    unawaited(_today.load());
  }

  @override
  void dispose() {
    _today.dispose();
    super.dispose();
  }

  Future<void> _openCounter() async {
    final newSitting = widget.newSitting;
    if (newSitting == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            LiveCallPage(newSitting: newSitting, shopName: widget.me.shopName),
      ),
    );
    // Back from the counter: what was saved there shows here (G7).
    if (mounted) unawaited(_today.load());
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
                    onDues: () => setState(() => _tab = HomeTab.credit),
                  ),
                  const _ComingTab(
                    icon: Icons.menu_book_outlined,
                    title: 'Customer dues',
                    body:
                        'Who owes what, and how close each customer is to their limit, will show here.',
                  ),
                  const _ComingTab(
                    icon: Icons.inventory_2_outlined,
                    title: 'Stock',
                    body: 'What’s running low or out will show here.',
                  ),
                ],
              )
            : _TodayList(today: _today, me: widget.me, onStart: start),
      ),
      bottomNavigationBar: _owner
          ? DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: SaafColors.divider)),
              ),
              child: NavigationBar(
                selectedIndex: _tab.index,
                onDestinationSelected: (i) =>
                    setState(() => _tab = HomeTab.values[i]),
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
  });

  final TodayLoader today;
  final Me me;
  final VoidCallback? onStart;

  /// The owner's Total due row opens the Credit tab.
  final VoidCallback? onDues;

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
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              if (today.isSample) ...[
                const SampleDataNote(),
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
              Text(
                owner ? 'Today’s entries' : 'My entries today',
                style: heading,
              ),
              const SizedBox(height: 4),
              if (problem != null) ...[
                _Problem(text: problem),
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
                for (final (i, e) in entries.indexed)
                  EntryRow(entry: e, showEnteredBy: owner, first: i == 0),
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

class _Problem extends StatelessWidget {
  const _Problem({required this.text});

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

/// Credit and Stock until their screens (S26, S27) come in the next PRs.
class _ComingTab extends StatelessWidget {
  const _ComingTab({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Icon(icon, size: 48, color: SaafColors.textMuted),
            Text(title, style: SaafType.title),
            Text(
              body,
              textAlign: TextAlign.center,
              style: SaafType.body.copyWith(color: SaafColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
