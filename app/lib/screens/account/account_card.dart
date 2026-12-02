// Who is signed in, in which shop and as what (owner: Dhruv). Everything here is from `GET /me`
// (contract 3); the role is the server's, never the phone's (D24). The owner also sees the shop
// code to share with helpers (S04).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../account/account_api.dart';
import '../../theme/saaf_tokens.dart';

class AccountCard extends StatelessWidget {
  const AccountCard({super.key, required this.me});

  final Me me;

  @override
  Widget build(BuildContext context) {
    final code = me.shopCode;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SaafColors.card,
        borderRadius: BorderRadius.circular(SaafShape.cardRadius),
        border: Border.all(color: SaafColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 12,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: SaafColors.blueTint,
                ),
                child: const Icon(Icons.storefront, color: SaafColors.blueText),
              ),
              Expanded(
                child: Text(
                  me.shopName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: SaafType.row.copyWith(
                    fontWeight: FontWeight.w700,
                    color: SaafColors.textStrong,
                  ),
                ),
              ),
              _RoleTag(role: me.role),
            ],
          ),
          if (code != null) _ShopCodePanel(code: code),
        ],
      ),
    );
  }
}

class _RoleTag extends StatelessWidget {
  const _RoleTag({required this.role});

  final ShopRole role;

  @override
  Widget build(BuildContext context) {
    final (Color fg, Color bg) = switch (role) {
      ShopRole.owner => (SaafColors.greenText, SaafColors.greenTint),
      ShopRole.helper => (SaafColors.blueText, SaafColors.blueTint),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(SaafShape.chipRadius),
      ),
      child: Text(
        role.label,
        style: SaafType.meta.copyWith(color: fg, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _ShopCodePanel extends StatelessWidget {
  const _ShopCodePanel({required this.code});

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
