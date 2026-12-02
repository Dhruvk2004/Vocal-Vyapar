// Golden of the language picker (S31) with the real fonts, Tamil picked: every name in its own
// script. Made on macOS; on another OS run `flutter test --update-goldens` before comparing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/language/call_language.dart';
import 'package:vocal_vyapar/screens/language/language_picker_screen.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';

import '../support/saaf_fonts.dart';

void main() {
  setUpAll(loadSaafFonts);

  testWidgets('language picker, Tamil picked', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final languages = LanguageController(MemoryLanguageStore());
    await languages.load();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildSaafTheme(),
        home: LanguagePickerScreen(languages: languages),
      ),
    );
    await tester.tap(find.text('தமிழ்'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/language_picker.png'),
    );
  });
}
