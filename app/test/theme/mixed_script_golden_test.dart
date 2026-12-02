// Golden: the lines the counter screen will show in all four demo languages, plus one line that
// mixes them, rendered with the bundled fonts. A missing glyph shows up as a box in the image.
// Goldens are made on macOS; on another OS run `flutter test --update-goldens` before comparing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';
import 'package:vocal_vyapar/theme/saaf_tokens.dart';

import '../support/saaf_fonts.dart';

const lines = [
  ('Hinglish', 'Meena didi, 2 water bottle aur Parle-G, udhaar mein'),
  ('Hindi', 'अरे गलत हो गया, हटा दो'),
  ('Tamil', 'ரவி அண்ணா, ரெண்டு Parle-G, கடன்'),
  ('Telugu', 'లక్ష్మి గారు 200 కట్టారు'),
  ('Mixed', 'Meena didi ₹90 · ठीक है · சரியா · సరేనా?'),
];

void main() {
  setUpAll(loadSaafFonts);

  testWidgets('every demo language renders with the Saaf Card fonts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildSaafTheme(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('₹640.00', style: SaafType.total),
                const SizedBox(height: 8),
                for (final (label, text) in lines) ...[
                  Text(label, style: SaafType.meta),
                  Text(text, style: SaafType.row),
                  Text(
                    text,
                    style: SaafType.body.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/mixed_script.png'),
    );
  });
}
