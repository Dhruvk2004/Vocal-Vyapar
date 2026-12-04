// The web build on a laptop (owner: Dhruv): the app is a phone app, so in a wide browser window
// it stays a phone-wide column in the middle instead of stretching every card across the screen.
// On a phone, and in a narrow window, it changes nothing.
import 'package:flutter/material.dart';

import '../theme/saaf_tokens.dart';

class PhoneWidth extends StatelessWidget {
  const PhoneWidth({super.key, required this.child});

  /// About a large phone held upright.
  static const maxWidth = 480.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width <= maxWidth) return child;
    return ColoredBox(
      color: SaafColors.card,
      child: Center(
        child: Container(
          // The 1-px side borders sit outside the column, so the app gets exactly [maxWidth].
          width: maxWidth + 2,
          decoration: const BoxDecoration(
            color: SaafColors.screen,
            border: Border.symmetric(
              vertical: BorderSide(color: SaafColors.border),
            ),
          ),
          // Dialogs, sheets and snack bars measure the column, not the window.
          child: MediaQuery(
            data: media.copyWith(size: Size(maxWidth, media.size.height)),
            child: child,
          ),
        ),
      ),
    );
  }
}
