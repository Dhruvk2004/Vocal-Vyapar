// The Vocal Vyapar logo (owner: Dhruv): a blue speech bubble with four white sound bars, drawn from
// option 1 of the UI canvas (a 48 × 48 grid). The Android launcher icon and launch screen use the same
// shapes in res/drawable/ic_launcher_foreground.xml and res/drawable/ic_logo.xml; keep them in step.
import 'package:flutter/material.dart';

import '../theme/saaf_tokens.dart';

/// The logo, [size] wide and tall. Decorative unless [semanticLabel] is given.
class VocalVyaparLogo extends StatelessWidget {
  const VocalVyaparLogo({
    super.key,
    this.size = 48,
    this.bubble = SaafColors.blueButton,
    this.bars = SaafColors.screen,
    this.semanticLabel,
  });

  final double size;
  final Color bubble;
  final Color bars;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final paint = CustomPaint(
      size: Size.square(size),
      painter: LogoPainter(bubble: bubble, bars: bars),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: paint);
    return Semantics(label: semanticLabel, image: true, child: paint);
  }
}

/// Paints the logo scaled from its 48 × 48 grid to the canvas size.
class LogoPainter extends CustomPainter {
  const LogoPainter({required this.bubble, required this.bars});

  final Color bubble;
  final Color bars;

  /// The bubble: a 40 × 34 rounded box with its tail at the bottom left.
  static Path bubblePath() => Path()
    ..moveTo(14, 4)
    ..lineTo(34, 4)
    ..arcToPoint(const Offset(44, 14), radius: const Radius.circular(10))
    ..lineTo(44, 28)
    ..arcToPoint(const Offset(34, 38), radius: const Radius.circular(10))
    ..lineTo(22, 38)
    ..lineTo(13, 45)
    ..lineTo(13, 37.6)
    ..arcToPoint(const Offset(4, 28), radius: const Radius.circular(10))
    ..lineTo(4, 14)
    ..arcToPoint(const Offset(14, 4), radius: const Radius.circular(10))
    ..close();

  /// The four sound bars as (left, top, height); each is 3.5 wide with round ends.
  static const barRects = [
    (12.5, 16.0, 10.0),
    (19.0, 12.0, 18.0),
    (25.5, 14.5, 13.0),
    (32.0, 17.5, 7.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);
    canvas.drawPath(bubblePath(), Paint()..color = bubble);
    final barPaint = Paint()..color = bars;
    for (final (left, top, height) in barRects) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          top,
          left + 3.5,
          top + height,
          const Radius.circular(1.75),
        ),
        barPaint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LogoPainter old) =>
      old.bubble != bubble || old.bars != bars;
}

/// "Vocal Vyapar" with "Vocal" in blue, as on the canvas splash.
class VocalVyaparWordmark extends StatelessWidget {
  const VocalVyaparWordmark({super.key, this.fontSize = 32});

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final style = SaafType.title.copyWith(
      fontSize: fontSize,
      height: 1.2,
      fontWeight: FontWeight.w700,
      color: SaafColors.textBody,
    );
    return Text.rich(
      TextSpan(
        style: style,
        children: const [
          TextSpan(
            text: 'Vocal',
            style: TextStyle(color: SaafColors.blueButton),
          ),
          TextSpan(text: ' Vyapar'),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
