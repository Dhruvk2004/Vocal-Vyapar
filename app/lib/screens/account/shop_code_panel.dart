// The shop code the owner shares with helpers (owner: Dhruv), on the owner's home (S04). It comes
// in `GET /me` for owners only (contract 3); a helper enters it once on the shop-code screen.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/saaf_tokens.dart';

class ShopCodePanel extends StatelessWidget {
  const ShopCodePanel({super.key, required this.code});

  final String code;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: code));
    messenger.showSnackBar(const SnackBar(content: Text('Shop code copied')));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: SaafColors.screen,
        borderRadius: BorderRadius.circular(SaafShape.rowRadius),
        border: Border.all(color: SaafColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text('Shop code for helpers', style: SaafType.meta),
                Text(
                  code,
                  style: SaafType.title.copyWith(
                    letterSpacing: 4,
                    color: SaafColors.textStrong,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy shop code',
            icon: const Icon(Icons.copy, color: SaafColors.blueText),
            onPressed: () => _copy(context),
          ),
        ],
      ),
    );
  }
}
