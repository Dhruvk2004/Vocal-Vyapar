// Pieces shared by the account screens (owner: Dhruv): the page frame, the app mark, a notice box
// and a full-width button that shows it is busy.
import 'package:flutter/material.dart';

import '../../theme/saaf_tokens.dart';

/// A centred, scrollable column no wider than a phone, so tablets don't stretch the fields.
class AccountPage extends StatelessWidget {
  const AccountPage({super.key, required this.children, this.appBar});

  final List<Widget> children;
  final PreferredSizeWidget? appBar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The app's mark and a line under it.
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 6,
      children: [
        Container(
          width: 64,
          height: 64,
          margin: const EdgeInsets.only(bottom: 10),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: SaafColors.blueButton,
          ),
          child: const Icon(Icons.mic, size: 32, color: SaafColors.screen),
        ),
        Text(
          title,
          textAlign: TextAlign.center,
          style: SaafType.title.copyWith(color: SaafColors.textStrong),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: SaafType.body.copyWith(color: SaafColors.textMuted),
          ),
      ],
    );
  }
}

enum NoticeTone { error, info }

class NoticeBox extends StatelessWidget {
  const NoticeBox({super.key, required this.message, required this.tone});

  final String message;
  final NoticeTone tone;

  @override
  Widget build(BuildContext context) {
    final (Color fg, Color bg, IconData icon) = switch (tone) {
      NoticeTone.error => (
        SaafColors.redText,
        SaafColors.redTint,
        Icons.error_outline,
      ),
      NoticeTone.info => (
        SaafColors.blueText,
        SaafColors.blueTint,
        Icons.info_outline,
      ),
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(SaafShape.rowRadius),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Icon(icon, size: 20, color: fg),
            Expanded(
              child: Text(
                message,
                style: SaafType.body.copyWith(fontSize: 15, color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A full-width filled button; while [busy] it shows a spinner and [busyLabel] and can't be tapped.
class BusyButton extends StatelessWidget {
  const BusyButton({
    super.key,
    required this.label,
    required this.busy,
    required this.onPressed,
    this.busyLabel,
  });

  final String label;
  final String? busyLabel;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      child: busy
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                Text(busyLabel ?? label),
              ],
            )
          : Text(label),
    );
  }
}
