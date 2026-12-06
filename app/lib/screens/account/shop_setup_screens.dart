// A signed-in account with no shop (owner: Dhruv): "Do you own the shop or work in one?" The owner
// creates the shop (`POST /shops`) and gets the code to share; a helper enters that code (S02).
// The server decides the role from what was done, never from the button pressed (D24).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../account/account_api.dart';
import '../../account/account_controller.dart';
import '../../theme/saaf_tokens.dart';
import 'account_parts.dart';
import 'shop_code_panel.dart';
import 'shop_code_screen.dart';

enum _Pick { none, owner, helper }

/// The role question, then the screen for the answer. Back returns to the question.
class NoShopScreen extends StatefulWidget {
  const NoShopScreen({super.key, required this.account});

  final AccountController account;

  @override
  State<NoShopScreen> createState() => _NoShopScreenState();
}

class _NoShopScreenState extends State<NoShopScreen> {
  _Pick _pick = _Pick.none;

  void _back() => setState(() => _pick = _Pick.none);

  @override
  Widget build(BuildContext context) => switch (_pick) {
    _Pick.none => ShopRoleScreen(
      account: widget.account,
      onOwner: () => setState(() => _pick = _Pick.owner),
      onHelper: () => setState(() => _pick = _Pick.helper),
    ),
    _Pick.owner => CreateShopScreen(account: widget.account, onBack: _back),
    _Pick.helper => ShopCodeScreen(account: widget.account, onBack: _back),
  };
}

class ShopRoleScreen extends StatelessWidget {
  const ShopRoleScreen({
    super.key,
    required this.account,
    required this.onOwner,
    required this.onHelper,
  });

  final AccountController account;
  final VoidCallback onOwner;
  final VoidCallback onHelper;

  static const title = 'Welcome to Vocal Vyapar';
  static const ownerLabel = 'I own a shop';
  static const helperLabel = 'I work in a shop';

  @override
  Widget build(BuildContext context) {
    final email = account.email;
    return AccountPage(
      children: [
        const BrandHeader(
          title: title,
          subtitle: 'Is this your shop, or do you help in one?',
        ),
        const SizedBox(height: 28),
        _RoleCard(
          icon: Icons.storefront_outlined,
          label: ownerLabel,
          detail:
              'Create your shop. You approve sales and give a code to your helpers.',
          onTap: onOwner,
        ),
        const SizedBox(height: 12),
        _RoleCard(
          icon: Icons.badge_outlined,
          label: helperLabel,
          detail: 'Join with the 6-character code the shop owner gives you.',
          onTap: onHelper,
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
            onPressed: account.signOut,
            child: const Text('Sign out'),
          ),
        ),
      ],
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: Material(
        color: SaafColors.screen,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SaafShape.cardRadius),
          side: const BorderSide(color: SaafColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
            child: Row(
              spacing: 14,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: SaafColors.blueTint,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: SaafColors.blueText),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        label,
                        style: SaafType.row.copyWith(
                          fontWeight: FontWeight.w600,
                          color: SaafColors.textStrong,
                        ),
                      ),
                      Text(
                        detail,
                        style: SaafType.body.copyWith(
                          fontSize: 14,
                          color: SaafColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: SaafColors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The owner names the shop; the server makes it and its code.
class CreateShopScreen extends StatefulWidget {
  const CreateShopScreen({
    super.key,
    required this.account,
    required this.onBack,
  });

  final AccountController account;
  final VoidCallback onBack;

  static const title = 'Create your shop';
  static const buttonLabel = 'Create shop';

  @override
  State<CreateShopScreen> createState() => _CreateShopScreenState();
}

class _CreateShopScreenState extends State<CreateShopScreen> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.account.createShop(_name.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) widget.onBack();
      },
      child: AccountPage(
        appBar: backBar(_busy ? null : widget.onBack),
        children: [
          const BrandHeader(
            title: CreateShopScreen.title,
            subtitle: 'The name your helpers and customers know it by.',
          ),
          const SizedBox(height: 28),
          TextField(
            controller: _name,
            enabled: !_busy,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            // A little room past the limit so a pasted name is trimmed, not cut, before the check.
            inputFormatters: [
              LengthLimitingTextInputFormatter(ShopName.maxLength + 10),
            ],
            onSubmitted: (_) => _create(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            style: SaafType.title.copyWith(color: SaafColors.textStrong),
            decoration: InputDecoration(
              labelText: 'Shop name',
              hintText: 'e.g. Gupta General Store',
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          const NoticeBox(
            tone: NoticeTone.info,
            message:
                'Your shop starts with sample products and customers, so you can try a sale by voice straight away.',
          ),
          const SizedBox(height: 20),
          BusyButton(
            label: CreateShopScreen.buttonLabel,
            busyLabel: 'Creating…',
            busy: _busy,
            onPressed: _create,
          ),
        ],
      ),
    );
  }
}

/// Shown once, right after the shop is made: the code to share, then into the app.
class ShopReadyScreen extends StatelessWidget {
  const ShopReadyScreen({super.key, required this.account});

  final AccountController account;

  static const title = 'Your shop is ready';
  static const buttonLabel = 'Open my shop';

  @override
  Widget build(BuildContext context) {
    final me = account.me!;
    return AccountPage(
      children: [
        BrandHeader(title: title, subtitle: me.shopName),
        const SizedBox(height: 28),
        if (me.shopCode != null) ShopCodePanel(code: me.shopCode!),
        const SizedBox(height: 12),
        Text(
          'Share this code with your helpers. Each one signs in, picks '
          '“${ShopRoleScreen.helperLabel}” and enters it once. You also find it '
          'on your home screen.',
          style: SaafType.body.copyWith(color: SaafColors.textMuted),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: account.openShop,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: const Text(buttonLabel),
        ),
      ],
    );
  }
}
