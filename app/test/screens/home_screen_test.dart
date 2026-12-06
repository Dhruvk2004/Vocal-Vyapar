// The two homes (R22) on sample data: the owner's bar (Today · Credit · Stock), tiles, shop code
// and Tap to Speak; the helper's single home with the Speak mic and only their own entries; the
// ⋮ menu (Language, Replay a recorded call, Sign out); loading, empty and failed states; and the
// list reloading after the counter.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/account/account_api.dart';
import 'package:vocal_vyapar/call/call_room.dart';
import 'package:vocal_vyapar/call/live_sitting.dart';
import 'package:vocal_vyapar/call/mic_permission.dart';
import 'package:vocal_vyapar/language/call_language.dart';
import 'package:vocal_vyapar/ledger/approvals.dart';
import 'package:vocal_vyapar/ledger/ledger_reads.dart';
import 'package:vocal_vyapar/ledger/sample_ledger.dart';
import 'package:vocal_vyapar/notify/approval_pushes.dart';
import 'package:vocal_vyapar/screens/approval/approval_screen.dart';
import 'package:vocal_vyapar/screens/bill/bill_screen.dart';
import 'package:vocal_vyapar/screens/counter/counter_screen.dart';
import 'package:vocal_vyapar/screens/entries/today_entries_page.dart';
import 'package:vocal_vyapar/screens/home/home_parts.dart';
import 'package:vocal_vyapar/screens/home/home_screen.dart';
import 'package:vocal_vyapar/screens/language/language_picker_screen.dart';
import 'package:vocal_vyapar/screens/replay/replay_screens.dart';
import 'package:vocal_vyapar/state/call_controller.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

import '../call/room_fakes.dart';

const owner = Me(
  userId: 'u-owner',
  role: ShopRole.owner,
  shopId: 'shop-demo',
  shopName: 'Sharma Kirana Store',
  shopCode: 'K7M2QX',
);
const helper = Me(
  userId: 'u-helper',
  role: ShopRole.helper,
  shopId: 'shop-demo',
  shopName: 'Sharma Kirana Store',
);

final today = DateTime(2026, 12, 3, 15);

/// Sample reads that count calls and can fail or come back empty.
class CountingReads implements LedgerReads {
  CountingReads(ShopRole role, {SampleApprovals? approvals})
    : _inner = SampleLedgerReads(
        role: role,
        now: () => today,
        approvals: approvals,
      );

  final SampleLedgerReads _inner;
  int entryCalls = 0;
  Object? error;
  bool empty = false;

  @override
  bool get isSample => true;

  @override
  Future<List<LedgerEntry>> todayEntries() async {
    entryCalls++;
    if (error != null) throw error!;
    return empty ? [] : _inner.todayEntries();
  }

  @override
  Future<TodaySummary> todaySummary() => _inner.todaySummary();

  int creditCalls = 0;

  @override
  Future<CreditList> creditList() {
    creditCalls++;
    return _inner.creditList();
  }

  int stockCalls = 0;

  @override
  Future<List<StockItem>> stockList() {
    stockCalls++;
    return _inner.stockList();
  }

  final billCalls = <String>[];

  @override
  Future<Bill> bill(String entryId) {
    billCalls.add(entryId);
    return _inner.bill(entryId);
  }

  @override
  Future<CustomerStatement> statement(String customerId) =>
      _inner.statement(customerId);
}

/// Pushes the test sends by hand.
class FakePushes implements ApprovalPushes {
  final openedTaps = StreamController<String>.broadcast();
  final arrivals = StreamController<ApprovalPush>.broadcast();
  int starts = 0;

  @override
  Stream<String> get opened => openedTaps.stream;

  @override
  Stream<ApprovalPush> get arrived => arrivals.stream;

  @override
  Future<void> start() async => starts++;
}

void main() {
  late FakeTokens tokens;
  late List<FakeLink> links;
  late LanguageController languages;
  late int signedOut;

  LiveSitting newSitting() => LiveSitting(
    tokens: tokens,
    language: () => CallLanguage.hi,
    room: CallRoom(
      newLink: () {
        final l = FakeLink();
        links.add(l);
        return l;
      },
      mic: FakeMic(MicAccess.granted),
    ),
    feedFor: (_) => FakeFeed([]),
    calls: CallController(),
  );

  setUp(() async {
    tokens = FakeTokens();
    links = [];
    signedOut = 0;
    languages = LanguageController(MemoryLanguageStore(CallLanguage.ta));
    await languages.load();
  });

  Future<CountingReads> pump(
    WidgetTester tester,
    Me me, {
    bool live = true,
    CountingReads? reads,
    Approvals? approvals,
    ApprovalPushes? pushes,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final r = reads ?? CountingReads(me.role);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSaafTheme(),
        home: HomeScreen(
          me: me,
          reads: r,
          languages: languages,
          onSignOut: () => signedOut++,
          newSitting: live ? newSitting : null,
          approvals: approvals,
          pushes: pushes,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return r;
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
  }

  group('owner (S04)', () {
    testWidgets(
      'bar Today · Credit · Stock; Today has tiles, code, counter, entries',
      (tester) async {
        await pump(tester, owner);

        expect(find.byType(NavigationBar), findsOneWidget);
        for (final t in ['Today', 'Credit', 'Stock']) {
          expect(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text(t),
            ),
            findsOneWidget,
          );
        }
        expect(find.text('Sharma Kirana Store'), findsOneWidget);
        expect(find.text('Owner'), findsOneWidget);
        expect(find.text(SampleDataNote.text), findsOneWidget);
        expect(find.text('Today’s summary'), findsOneWidget);
        expect(find.bySemanticsLabel('Sales today ₹524'), findsOneWidget);
        expect(find.bySemanticsLabel('Cash in drawer ₹514'), findsOneWidget);
        expect(find.bySemanticsLabel('Credit given ₹110'), findsOneWidget);
        expect(find.bySemanticsLabel('Credit repaid ₹100'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Total due ₹1,520, 5 customers'),
          findsOneWidget,
        );
        expect(find.text('K7M2QX'), findsOneWidget);
        expect(find.text('Tap to Speak'), findsOneWidget);
        expect(find.text('Today’s entries'), findsOneWidget);

        await tester.scrollUntilVisible(find.textContaining('Khan bhai'), 200);
        expect(find.text('Waiting for owner'), findsOneWidget);
        expect(find.text('Ramu'), findsWidgets);
        await tester.scrollUntilVisible(find.textContaining('Meena didi'), 200);
        expect(find.text('Sharma ji'), findsWidgets);
      },
    );

    testWidgets('the home shows the latest four; See all has every one', (
      tester,
    ) async {
      await pump(tester, owner, size: const Size(390, 2400));
      expect(find.byType(EntryRow), findsNWidgets(homeEntries));
      expect(find.text('Rejected'), findsOneWidget);
      expect(find.text('Waiting for owner'), findsOneWidget);
      expect(find.text('Undone'), findsOneWidget);
      expect(find.textContaining('Lakshmi garu'), findsNothing);

      await tester.tap(find.text('See all'));
      await tester.pumpAndSettle();
      expect(find.byType(TodayEntriesPage), findsOneWidget);
      expect(find.byType(FullEntryRow), findsNWidgets(7));
      expect(
        find.text('4 saved · 1 waiting · 1 rejected · 1 undone'),
        findsOneWidget,
      );
      expect(find.text('Cash sale'), findsOneWidget, reason: 'no customer');
      expect(find.text('₹114 cash'), findsOneWidget);
      expect(find.text('Water bottle × 2, Parle-G × 5'), findsOneWidget);
      expect(find.text('Lakshmi garu'), findsOneWidget);
      expect(find.text('Saved'), findsNWidgets(4));
      expect(
        find.text('am'),
        findsNWidgets(7),
        reason: 'small, under each time',
      );

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('pulling down on See all reloads the home’s list too', (
      tester,
    ) async {
      final reads = await pump(tester, owner);
      await tester.tap(find.text('See all'));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(FullEntryRow).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(reads.entryCalls, 2);
    });

    testWidgets('Credit and Stock tabs, and back to Today', (tester) async {
      await pump(tester, owner);
      await tester.tap(find.text('Credit'));
      await tester.pumpAndSettle();
      expect(find.text('Total credit due'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Stock'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Low stock'), findsOneWidget);

      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(find.text('Tap to Speak'), findsOneWidget);
    });

    testWidgets(
      'Tap to Speak opens the counter and joins; back reloads the list',
      (tester) async {
        final reads = await pump(tester, owner);
        expect(reads.entryCalls, 1);

        await tester.tap(find.text('Tap to Speak'));
        await tester.pumpAndSettle();
        expect(find.byType(CounterScreen), findsOneWidget);
        expect(tokens.asked, [CallLanguage.hi]);
        expect(links.single.calls, contains('mic true'));

        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(reads.entryCalls, 2, reason: 'what was saved shows (G7)');
        expect(reads.creditCalls, 2, reason: 'and the dues it changed');
        expect(reads.stockCalls, 2, reason: 'and the stock');
        expect(links.single.calls.last, 'disconnect');
      },
    );

    testWidgets('the Credit tab’s payment mic opens the counter', (
      tester,
    ) async {
      await pump(tester, owner);
      await tester.tap(find.text('Credit'));
      await tester.pumpAndSettle();
      expect(find.text('Pappu'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Speak, record a payment'));
      await tester.pumpAndSettle();
      expect(find.byType(CounterScreen), findsOneWidget);
    });

    testWidgets('the Stock tab’s mic opens the counter', (tester) async {
      await pump(tester, owner);
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Stock'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Speak, add new stock'));
      await tester.pumpAndSettle();
      expect(find.byType(CounterScreen), findsOneWidget);
    });

    testWidgets('Total due opens the Credit tab', (tester) async {
      await pump(tester, owner);
      await tester.tap(find.bySemanticsLabel('Total due ₹1,520, 5 customers'));
      await tester.pumpAndSettle();
      expect(find.text('Total credit due'), findsOneWidget);
    });

    testWidgets('the tiles the server doesn’t send are left out', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSaafTheme(),
          home: const Scaffold(
            body: SummaryTiles(
              summary: TodaySummary(
                salesToday: '524.00',
                totalDue: '1520.00',
                customersWithDues: 5,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Sales today'), findsOneWidget);
      expect(find.text('Cash in drawer'), findsNothing);
      expect(find.text('Credit given'), findsNothing);
    });

    testWidgets('no Tap to Speak without the token route', (tester) async {
      await pump(tester, owner, live: false);
      expect(find.text('Tap to Speak'), findsNothing);
      expect(find.text('Today’s entries'), findsOneWidget);
    });
  });

  group('helper (S03)', () {
    testWidgets('no bar; the Speak mic and only their own entries', (
      tester,
    ) async {
      final reads = await pump(tester, helper);

      expect(find.byType(NavigationBar), findsNothing);
      expect(reads.creditCalls, 0, reason: 'the credit list is the owner’s');
      expect(reads.stockCalls, 0, reason: 'so is the stock list');
      expect(find.text('Helper'), findsOneWidget);
      expect(find.text('Speak'), findsOneWidget);
      expect(find.text('My entries today'), findsOneWidget);
      expect(find.text('K7M2QX'), findsNothing);
      expect(find.byType(SummaryTiles), findsNothing);

      await tester.scrollUntilVisible(find.textContaining('Meena didi'), 200);
      expect(find.text('Ramu'), findsNothing, reason: 'all their own');
      expect(
        find.textContaining('Lakshmi garu'),
        findsNothing,
        reason: 'the owner’s entry',
      );
    });

    testWidgets('See all: only their own, no names', (tester) async {
      await pump(tester, helper, size: const Size(390, 1400));
      await tester.tap(find.text('See all'));
      await tester.pumpAndSettle();
      expect(find.text('My entries today'), findsOneWidget);
      expect(find.byType(FullEntryRow), findsNWidgets(4));
      expect(find.text('Ramu'), findsNothing);
      expect(find.text('Lakshmi garu'), findsNothing);
    });

    testWidgets('the Speak mic opens the counter', (tester) async {
      await pump(tester, helper);
      await tester.tap(find.bySemanticsLabel('Speak, start the counter'));
      await tester.pumpAndSettle();
      expect(find.byType(CounterScreen), findsOneWidget);
      expect(links, hasLength(1));
    });

    testWidgets('no mic without the token route', (tester) async {
      await pump(tester, helper, live: false);
      expect(find.text('Speak'), findsNothing);
    });
  });

  group('⋮ menu', () {
    testWidgets(
      'Language (with the current pick), Replay a recorded call, Sign out',
      (tester) async {
        await pump(tester, helper);
        await openMenu(tester);
        expect(find.text('Language'), findsOneWidget);
        expect(find.text('தமிழ்'), findsOneWidget);
        expect(find.text('Replay a recorded call'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);
      },
    );

    testWidgets('Language opens the picker', (tester) async {
      await pump(tester, owner);
      await openMenu(tester);
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(find.byType(LanguagePickerScreen), findsOneWidget);
    });

    testWidgets('Replay a recorded call opens the recordings', (tester) async {
      await pump(tester, owner);
      await openMenu(tester);
      await tester.tap(find.text('Replay a recorded call'));
      await tester.pumpAndSettle();
      expect(find.byType(ReplayPickerScreen), findsOneWidget);
    });

    testWidgets('Sign out signs out', (tester) async {
      await pump(tester, helper);
      await openMenu(tester);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(signedOut, 1);
    });
  });

  group('bills (S23)', () {
    Finder row(Type type, String customer) => find.ancestor(
      of: find.textContaining(customer),
      matching: find.byType(type),
    );

    testWidgets('a saved entry opens its bill; others open nothing', (
      tester,
    ) async {
      final reads = await pump(tester, owner, size: const Size(390, 2400));

      await tester.tap(row(EntryRow, 'Pappu'));
      await tester.pumpAndSettle();
      expect(find.byType(BillScreen), findsNothing, reason: 'rejected');
      await tester.tap(row(EntryRow, 'Khan bhai'));
      await tester.pumpAndSettle();
      expect(find.byType(BillScreen), findsNothing, reason: 'held');

      await tester.tap(row(EntryRow, 'Ravi anna'));
      await tester.pumpAndSettle();
      expect(find.byType(BillScreen), findsOneWidget);
      expect(find.text('Bill · Ravi anna'), findsOneWidget);
      expect(reads.billCalls, ['txn-0070']);

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('See all opens a saved entry’s bill too', (tester) async {
      final reads = await pump(tester, owner, size: const Size(390, 2400));
      await tester.tap(find.text('See all'));
      await tester.pumpAndSettle();

      await tester.tap(row(FullEntryRow, 'Meena didi').first);
      await tester.pumpAndSettle();
      expect(find.byType(BillScreen), findsNothing, reason: 'undone');

      await tester.tap(row(FullEntryRow, 'Lakshmi garu'));
      await tester.pumpAndSettle();
      expect(find.text('Bill · Lakshmi garu'), findsOneWidget);
      expect(reads.billCalls, ['txn-0031']);

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(TodayEntriesPage), findsOneWidget);
    });

    testWidgets('a helper opens the bill of their own sale', (tester) async {
      await pump(tester, helper, size: const Size(390, 2400));
      await tester.tap(row(EntryRow, 'Ravi anna'));
      await tester.pumpAndSettle();
      expect(find.text('Bill · Ravi anna'), findsOneWidget);
    });
  });

  group('approvals (S20)', () {
    late SampleApprovals approvals;

    setUp(
      () => approvals = SampleApprovals(
        now: () => today.subtract(const Duration(minutes: 1)),
      ),
    );

    testWidgets('the owner sees the held sale first; View opens it', (
      tester,
    ) async {
      final reads = await pump(
        tester,
        owner,
        reads: CountingReads(ShopRole.owner, approvals: approvals),
        approvals: approvals,
      );
      expect(find.text('Ramu is asking'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Ramu is asking: Khan bhai · ₹100 credit'),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(find.text('Ramu is asking')).dy,
        lessThan(tester.getTopLeft(find.text('Today’s summary')).dy),
      );

      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(find.byType(ApprovalScreen), findsOneWidget);
      expect(find.text('Over credit limit'), findsOneWidget);

      final before = reads.entryCalls;
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(find.byType(ApprovalScreen), findsNothing);
      expect(reads.entryCalls, before + 1, reason: 'back home, reloaded');
      expect(find.text('Ramu is asking'), findsNothing);
      expect(find.text('Waiting for owner'), findsNothing);
    });

    testWidgets('a helper sees no banner', (tester) async {
      await pump(
        tester,
        helper,
        reads: CountingReads(ShopRole.helper, approvals: approvals),
        approvals: approvals,
      );
      expect(find.text('Ramu is asking'), findsNothing);
      expect(find.text('Waiting for owner'), findsOneWidget);
    });

    testWidgets('no banner without approvals', (tester) async {
      await pump(tester, owner);
      expect(find.text('Ramu is asking'), findsNothing);
    });

    testWidgets('a tapped push opens its approval', (tester) async {
      final pushes = FakePushes();
      await pump(tester, owner, approvals: approvals, pushes: pushes);
      expect(pushes.starts, 1);

      pushes.openedTaps.add(SampleApprovals.khanBhai);
      await tester.pumpAndSettle();
      expect(find.byType(ApprovalScreen), findsOneWidget);
    });

    testWidgets('a push while open shows its text with View', (tester) async {
      final pushes = FakePushes();
      final reads = await pump(
        tester,
        owner,
        approvals: approvals,
        pushes: pushes,
      );
      final before = reads.entryCalls;

      pushes.arrivals.add(
        const ApprovalPush(
          id: SampleApprovals.khanBhai,
          body: 'Ramu: ₹100 credit to Khan bhai, over limit by ₹60',
        ),
      );
      await tester.pumpAndSettle();
      expect(reads.entryCalls, before + 1);
      expect(
        find.text('Ramu: ₹100 credit to Khan bhai, over limit by ₹60'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(SnackBarAction, 'View'));
      await tester.pumpAndSettle();
      expect(find.byType(ApprovalScreen), findsOneWidget);
    });

    testWidgets('a helper registers the phone but ignores approval taps', (
      tester,
    ) async {
      final pushes = FakePushes();
      await pump(tester, helper, approvals: approvals, pushes: pushes);
      expect(pushes.starts, 1);

      pushes.openedTaps.add(SampleApprovals.khanBhai);
      await tester.pumpAndSettle();
      expect(find.byType(ApprovalScreen), findsNothing);
    });
  });

  group('states', () {
    testWidgets('no entries yet', (tester) async {
      await pump(
        tester,
        helper,
        reads: CountingReads(ShopRole.helper)..empty = true,
      );
      expect(
        find.text('No entries yet today. Tap to Speak and say the sale.'),
        findsOneWidget,
      );
    });

    testWidgets('a failure says why; pulling down tries again', (tester) async {
      final reads = CountingReads(ShopRole.helper)
        ..error = const LedgerReadException('unreachable');
      await pump(tester, helper, reads: reads);
      expect(find.textContaining('Can’t reach the server'), findsOneWidget);

      reads.error = null;
      await tester.fling(
        find.text('My entries today'),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Can’t reach the server'), findsNothing);
      expect(find.byType(EntryRow), findsWidgets);
    });

    testWidgets('fits a small phone', (tester) async {
      await pump(tester, owner, size: const Size(360, 640));
      expect(tester.takeException(), isNull);
      await pump(tester, helper, size: const Size(360, 640));
      expect(tester.takeException(), isNull);
    });
  });
}
