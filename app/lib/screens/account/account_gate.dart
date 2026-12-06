// The app's front door (owner: Dhruv): shows the screen for where the account stands
// ([AccountController]): splash, sign-in, own or work in a shop (create it, or its code), the new shop's code, your name, a problem page, or the app itself.
import 'package:flutter/material.dart';

import '../../account/account_api.dart';
import '../../account/account_controller.dart';
import '../../brand/vocal_vyapar_logo.dart';
import '../../theme/saaf_tokens.dart';
import 'account_parts.dart';
import 'name_screen.dart';
import 'shop_setup_screens.dart';
import 'sign_in_screen.dart';

class AccountGate extends StatefulWidget {
  const AccountGate({
    super.key,
    required this.account,
    required this.home,
    this.demoHint,
  });

  final AccountController account;

  /// The app once the account is in a shop. Shop and role come from the server's [Me].
  final Widget Function(BuildContext context, Me me) home;
  final String? demoHint;

  @override
  State<AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<AccountGate> {
  late bool _wasInShop;

  @override
  void initState() {
    super.initState();
    _wasInShop = widget.account.status == AccountStatus.ready;
    widget.account.addListener(_onAccount);
  }

  @override
  void didUpdateWidget(AccountGate old) {
    super.didUpdateWidget(old);
    if (old.account != widget.account) {
      old.account.removeListener(_onAccount);
      widget.account.addListener(_onAccount);
    }
  }

  @override
  void dispose() {
    widget.account.removeListener(_onAccount);
    super.dispose();
  }

  /// Leaving the app (signed out by the server, or no longer in a shop) closes every page opened
  /// on top of it, the counter and an approval included, so the account screen is what shows.
  void _onAccount() {
    final inShop = widget.account.status == AccountStatus.ready;
    if (_wasInShop && !inShop && mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    _wasInShop = inShop;
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    return ListenableBuilder(
      listenable: account,
      builder: (context, _) => switch (account.status) {
        AccountStatus.starting => const SplashScreen(),
        AccountStatus.loadingShop => const SplashScreen(
          message: 'Opening your shop…',
        ),
        AccountStatus.signedOut => SignInScreen(
          account: account,
          demoHint: widget.demoHint,
        ),
        AccountStatus.needsShopCode => NoShopScreen(account: account),
        AccountStatus.shopCreated => ShopReadyScreen(account: account),
        AccountStatus.needsName => NameScreen(account: account),
        AccountStatus.ready => widget.home(context, account.me!),
        AccountStatus.failed => AccountProblemScreen(
          title: 'Can’t open your shop',
          message: account.notice ?? AccountController.unreachableMessage,
          onRetry: account.retry,
          onSignOut: account.signOut,
        ),
        AccountStatus.refused => AccountProblemScreen(
          title: 'Can’t use this account here',
          message: account.notice ?? '',
          onSignOut: account.signOut,
        ),
      },
    );
  }
}

/// S01: the mark and a spinner while the account loads.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.message});

  /// The tagline under the name (S01).
  static const tagline = 'Speak, and your ledger writes itself';

  final String? message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 20,
                  children: [
                    Container(
                      width: 136,
                      height: 136,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: SaafColors.blueTint,
                        borderRadius: BorderRadius.circular(40),
                      ),
                      child: const VocalVyaparLogo(
                        size: 96,
                        semanticLabel: 'Vocal Vyapar logo',
                      ),
                    ),
                    Column(
                      spacing: 8,
                      children: [
                        const VocalVyaparWordmark(fontSize: 36),
                        Text(
                          tagline,
                          textAlign: TextAlign.center,
                          style: SaafType.row.copyWith(
                            fontWeight: FontWeight.w400,
                            color: SaafColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const LinearProgressIndicator(
                minHeight: 4,
                borderRadius: BorderRadius.all(Radius.circular(999)),
                color: SaafColors.blue,
                backgroundColor: SaafColors.blueTint,
              ),
              if (message != null && message!.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: SaafType.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: SaafColors.blueText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class AccountProblemScreen extends StatelessWidget {
  const AccountProblemScreen({
    super.key,
    required this.title,
    required this.message,
    required this.onSignOut,
    this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onSignOut;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return AccountPage(
      children: [
        BrandHeader(title: title),
        const SizedBox(height: 20),
        NoticeBox(message: message, tone: NoticeTone.error),
        const SizedBox(height: 24),
        if (onRetry != null) ...[
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
          const SizedBox(height: 8),
        ],
        TextButton(
          onPressed: onSignOut,
          style: TextButton.styleFrom(foregroundColor: SaafColors.blueText),
          child: const Text('Sign out'),
        ),
      ],
    );
  }
}
