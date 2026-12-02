// The mic panel: a plain "no" asks again; a remembered "no" sends the user to Settings and
// checks again on return. Goldens with the real fonts, made on macOS.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/screens/counter/mic_access_panel.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

import '../support/saaf_fonts.dart';

void main() {
  setUpAll(loadSaafFonts);

  Future<void> pump(WidgetTester tester, Widget panel) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSaafTheme(),
        debugShowCheckedModeBanner: false,
        home: Scaffold(body: SafeArea(child: panel)),
      ),
    );
  }

  testWidgets('denied: one button that asks again', (tester) async {
    var allowed = 0;
    await pump(tester, MicAccessPanel.denied(onAllow: () => allowed++));

    expect(find.text(MicAccessPanel.title), findsOneWidget);
    expect(find.text(MicAccessPanel.deniedBody), findsOneWidget);
    expect(find.text('I’ve turned it on'), findsNothing);
    await tester.tap(find.text('Allow the mic'));
    expect(allowed, 1);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/mic_denied.png'),
    );
  });

  testWidgets('blocked: Settings, then check again', (tester) async {
    var settings = 0;
    var again = 0;
    await pump(
      tester,
      MicAccessPanel.blocked(
        onOpenSettings: () => settings++,
        onCheckAgain: () => again++,
      ),
    );

    expect(find.text(MicAccessPanel.blockedBody), findsOneWidget);
    await tester.tap(find.text('Open settings'));
    await tester.tap(find.text('I’ve turned it on'));
    expect((settings, again), (1, 1));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/mic_blocked.png'),
    );
  });

  testWidgets('the title is a heading for screen readers', (tester) async {
    await pump(tester, MicAccessPanel.denied(onAllow: () {}));
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.text(MicAccessPanel.title)),
      matchesSemantics(label: MicAccessPanel.title, isHeader: true),
    );
    handle.dispose();
  });
}
