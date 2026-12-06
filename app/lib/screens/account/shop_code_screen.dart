// Joining a shop (S02, D24, contract 3), owner: Dhruv. A signed-in account with no shop enters the
// 6-character code the owner shares, once. The server checks it and decides the role.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../account/account_api.dart';
import '../../account/account_controller.dart';
import '../../theme/saaf_tokens.dart';
import 'account_parts.dart';

class ShopCodeScreen extends StatefulWidget {
  const ShopCodeScreen({super.key, required this.account, this.onBack});

  final AccountController account;

  /// Back to the role question, when reached from it.
  final VoidCallback? onBack;

  @override
  State<ShopCodeScreen> createState() => _ShopCodeScreenState();
}

class _ShopCodeScreenState extends State<ShopCodeScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.account.joinShop(_code.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.account.email;
    final onBack = widget.onBack;
    final page = AccountPage(
      appBar: onBack == null ? null : backBar(_busy ? null : onBack),
      children: [
        const BrandHeader(
          title: 'Join your shop',
          subtitle:
              'Ask the shop owner for the 6-character shop code. You enter it once.',
        ),
        const SizedBox(height: 28),
        TextField(
          controller: _code,
          enabled: !_busy,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textAlign: TextAlign.center,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
            LengthLimitingTextInputFormatter(ShopCode.length),
            const _UpperCase(),
          ],
          onSubmitted: (_) => _join(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          style: SaafType.title.copyWith(
            fontSize: 28,
            letterSpacing: 8,
            color: SaafColors.textStrong,
          ),
          decoration: InputDecoration(
            labelText: 'Shop code',
            hintText: 'ABC123',
            hintStyle: SaafType.title.copyWith(
              fontSize: 28,
              letterSpacing: 8,
              color: SaafColors.frame,
            ),
            errorText: _error,
          ),
        ),
        const SizedBox(height: 20),
        BusyButton(
          label: 'Join shop',
          busyLabel: 'Checking…',
          busy: _busy,
          onPressed: _join,
        ),
        const SizedBox(height: 24),
        if (email != null)
          Text(
            'Signed in as $email',
            textAlign: TextAlign.center,
            style: SaafType.meta,
          ),
        Center(
          child: TextButton(
            onPressed: _busy ? null : widget.account.signOut,
            child: const Text('Sign out'),
          ),
        ),
      ],
    );
    if (onBack == null) return page;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) onBack();
      },
      child: page,
    );
  }
}

class _UpperCase extends TextInputFormatter {
  const _UpperCase();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}
