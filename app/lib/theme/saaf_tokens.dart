// Saaf Card (UI canvas option A, picked 25 Nov): colours, type scale and shapes. Owner: Dhruv.
// Values come from the canvas palette board; widgets use these, never a raw colour or size.
import 'package:flutter/painting.dart';

abstract final class SaafColors {
  // Blue leads: agent at work, primary buttons, links.
  static const blue = Color(0xFF4285F4);
  static const blueTint = Color(0xFFEFF5FF);
  static const blueButton = Color(0xFF1A73E8);
  static const blueText = Color(0xFF174EA6);

  // Green: saved, done steps, approved.
  static const green = Color(0xFF34A853);
  static const greenTint = Color(0xFFEDF7F1);
  static const greenButton = Color(0xFF188038);
  static const greenText = Color(0xFF137333);

  // Amber: warnings (low stock, due chip). Dark text on the tint.
  static const amber = Color(0xFFF5A623);
  static const amberTint = Color(0xFFFFF8E7);
  static const amberText = Color(0xFF8A5300);
  static const amberTrack = Color(0xFFFBE7C0);

  // Red: rejected, errors, reject button.
  static const red = Color(0xFFEA4335);
  static const redTint = Color(0xFFFDECEA);
  static const redButton = Color(0xFFC5221F);
  static const redText = Color(0xFFC5221F);

  // Text.
  static const textStrong = Color(0xFF0F1016);
  static const textBody = Color(0xFF232D3C);
  static const textMuted = Color(0xFF5F6A7A);

  // Surfaces.
  static const screen = Color(0xFFFFFFFF);
  static const card = Color(0xFFF7F9FC);
  static const border = Color(0xFFE1E6EE);
  static const divider = Color(0xFFEDF1F6);
  static const frame = Color(0xFFD5DCE6);
}

/// Bundled fonts. Latin and ₹ come from Noto Sans; each Indian script falls back to its own
/// Noto family, so a line mixing English, Hindi, Tamil and Telugu never shows a missing glyph.
abstract final class SaafFonts {
  static const latin = 'NotoSans';
  static const devanagari = 'NotoSansDevanagari';
  static const tamil = 'NotoSansTamil';
  static const telugu = 'NotoSansTelugu';

  static const fallback = [devanagari, tamil, telugu];
  static const all = [latin, ...fallback];
}

/// The A type scale from the canvas (size / weight): Total 44/700, Title 24/700, Row 18/500,
/// Body 16/400, Meta 14/500. Money uses tabular figures so amounts line up.
abstract final class SaafType {
  static const _tabular = [FontFeature.tabularFigures()];

  static const _base = TextStyle(
    fontFamily: SaafFonts.latin,
    fontFamilyFallback: SaafFonts.fallback,
    color: SaafColors.textBody,
  );

  static final total = _base.copyWith(
    fontSize: 44,
    height: 48 / 44,
    fontWeight: FontWeight.w700,
    color: SaafColors.textStrong,
    fontFeatures: _tabular,
  );

  static final title = _base.copyWith(
    fontSize: 24,
    height: 30 / 24,
    fontWeight: FontWeight.w700,
    color: SaafColors.textStrong,
  );

  static final row = _base.copyWith(
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w500,
  );

  static final body = _base.copyWith(
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w400,
  );

  static final meta = _base.copyWith(
    fontSize: 14,
    height: 18 / 14,
    fontWeight: FontWeight.w500,
    color: SaafColors.textMuted,
    fontFeatures: _tabular,
  );

  /// Row-size amounts (line totals, the due chip).
  static final money = row.copyWith(
    fontWeight: FontWeight.w700,
    color: SaafColors.textStrong,
    fontFeatures: _tabular,
  );
}

abstract final class SaafShape {
  static const chipRadius = 999.0;
  static const rowRadius = 12.0;
  static const cardRadius = 16.0;
  static const panelRadius = 20.0;

  /// Smallest tap target on every button (canvas: 44 px or more).
  static const minTap = 48.0;
}
