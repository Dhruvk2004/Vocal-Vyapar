// The app's front door (owner: Dhruv): shows the screen for where the account stands
// ([AccountController]): splash, sign-in, shop code, a problem page, or the app itself.
import 'package:flutter/material.dart';

import '../../account/account_api.dart';
import '../../account/account_controller.dart';
import '../../theme/saaf_tokens.dart';
import 'account_parts.dart';
import 'shop_code_screen.dart';
import 'sign_in_screen.dart';

class AccountGate extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: account,
      builder: (context, _) => switch (account.status) {
        AccountStatus.starting => const SplashScreen(),
        AccountStatus.loadingShop => const SplashScreen(
          message: 'Opening your shop…',
        ),
        AccountStatus.signedOut => SignInScreen(
          account: account,
          demoHint: demoHint,
        ),
        AccountStatus.needsShopCode => ShopCodeScreen(account: account),
        AccountStatus.ready => home(context, account.me!),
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

  final String? message;

  @override
  Widget build(BuildContext context) {
    return AccountPage(
      children: [
        BrandHeader(title: 'Vocal Vyapar', subtitle: message),
        const SizedBox(height: 24),
        const Center(child: CircularProgressIndicator()),
      ],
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
