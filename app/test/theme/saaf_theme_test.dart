// The Saaf Card theme: built from the tokens, every text style falls back through all three
// Indian scripts, text colours pass contrast, and every bundled font and licence is present.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocal_vyapar/theme/font_licenses.dart';
import 'package:vocal_vyapar/theme/saaf_theme.dart';
import 'package:vocal_vyapar/theme/saaf_tokens.dart';

/// WCAG 2 contrast ratio between two opaque colours.
double contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final la = lum(a), lb = lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final styles = {
    'total': SaafType.total,
    'title': SaafType.title,
    'row': SaafType.row,
    'body': SaafType.body,
    'meta': SaafType.meta,
    'money': SaafType.money,
  };

  group('type', () {
    test('every style is Noto Sans, then Devanagari, Tamil, Telugu', () {
      for (final MapEntry(:key, :value) in styles.entries) {
        expect(value.fontFamily, SaafFonts.latin, reason: key);
        expect(value.fontFamilyFallback, [
          SaafFonts.devanagari,
          SaafFonts.tamil,
          SaafFonts.telugu,
        ], reason: key);
      }
    });

    test('the canvas A scale: sizes and weights', () {
      expect(
        (SaafType.total.fontSize, SaafType.total.fontWeight),
        (44.0, FontWeight.w700),
      );
      expect(
        (SaafType.title.fontSize, SaafType.title.fontWeight),
        (24.0, FontWeight.w700),
      );
      expect(
        (SaafType.row.fontSize, SaafType.row.fontWeight),
        (18.0, FontWeight.w500),
      );
      expect(
        (SaafType.body.fontSize, SaafType.body.fontWeight),
        (16.0, FontWeight.w400),
      );
      expect(
        (SaafType.meta.fontSize, SaafType.meta.fontWeight),
        (14.0, FontWeight.w500),
      );
    });

    test('amounts and reply times use tabular figures', () {
      for (final s in [SaafType.total, SaafType.money, SaafType.meta]) {
        expect(s.fontFeatures, contains(const FontFeature.tabularFigures()));
      }
    });
  });

  group('theme', () {
    final theme = buildSaafTheme();

    test('colours come from the tokens', () {
      expect(theme.colorScheme.primary, SaafColors.blueButton);
      expect(theme.colorScheme.error, SaafColors.redButton);
      expect(theme.scaffoldBackgroundColor, SaafColors.screen);
      expect(theme.cardTheme.color, SaafColors.card);
    });

    test('the theme text keeps the script fallback', () {
      for (final s in [
        theme.textTheme.bodyLarge!,
        theme.textTheme.displaySmall!,
        theme.textTheme.labelLarge!,
      ]) {
        expect(s.fontFamilyFallback, SaafFonts.fallback);
      }
    });

    test('buttons are at least 48 px to tap', () {
      final size = theme.filledButtonTheme.style!.minimumSize!.resolve({});
      expect(size, const Size(48, 48));
    });
  });

  test('every text and background pair passes 4.5:1', () {
    final pairs = {
      'body on screen': (SaafColors.textBody, SaafColors.screen),
      'muted on screen': (SaafColors.textMuted, SaafColors.screen),
      'muted on card': (SaafColors.textMuted, SaafColors.card),
      'blue text on blue tint': (SaafColors.blueText, SaafColors.blueTint),
      'green text on green tint': (SaafColors.greenText, SaafColors.greenTint),
      'amber text on amber tint': (SaafColors.amberText, SaafColors.amberTint),
      'red text on red tint': (SaafColors.redText, SaafColors.redTint),
      'white on blue button': (SaafColors.screen, SaafColors.blueButton),
      'white on green button': (SaafColors.screen, SaafColors.greenButton),
      'white on red button': (SaafColors.screen, SaafColors.redButton),
    };
    for (final MapEntry(:key, value: (fg, bg)) in pairs.entries) {
      expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: key);
    }
  });

  group('bundled fonts', () {
    test('each family has Regular, Medium and Bold', () async {
      final manifest =
          (jsonDecode(await rootBundle.loadString('FontManifest.json')) as List)
              .cast<Map<String, dynamic>>();
      final byFamily = {
        for (final f in manifest.where(
          (f) => SaafFonts.all.contains(f['family']),
        ))
          f['family'] as String: [
            for (final font
                in (f['fonts'] as List).cast<Map<String, dynamic>>())
              font['weight'] as int,
          ],
      };
      for (final family in SaafFonts.all) {
        expect(
          byFamily[family],
          unorderedEquals([400, 500, 700]),
          reason: family,
        );
      }
    });

    test('the OFL licence of each family is on the licence page', () async {
      registerFontLicenses();
      final entries = await LicenseRegistry.licenses.toList();
      final families = entries.expand((e) => e.packages).toSet();
      expect(families, containsAll(SaafFonts.all));
      final notoTexts = entries
          .where((e) => e.packages.any(SaafFonts.all.contains))
          .map((e) => e.paragraphs.map((p) => p.text).join('\n'));
      for (final text in notoTexts) {
        expect(text, contains('SIL Open Font License, Version 1.1'));
      }
    });
  });
}
