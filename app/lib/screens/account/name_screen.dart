// "Your name" (contract 3, `PUT /me`), owner: Dhruv. Asked once, after sign-in and joining, when
// the server has no name for this person (email accounts carry none). The name is what the shop
// sees: "entered by" on Today's entries, the helper on an approval, the owner's push.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../account/account_api.dart';
import '../../account/account_controller.dart';
import '../../theme/saaf_tokens.dart';
import 'account_parts.dart';

class NameScreen extends StatefulWidget {
  const NameScreen({super.key, required this.account});

  final AccountController account;

  static const title = 'Your name';
  static const subtitle =
      'The shop sees this name on the entries you make. You enter it once.';

  @override
  State<NameScreen> createState() => _NameScreenState();
}

class _NameScreenState extends State<NameScreen> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.account.saveName(_name.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final shop = widget.account.me?.shopName;
    final email = widget.account.email;
    return AccountPage(
      children: [
        BrandHeader(
          title: NameScreen.title,
          subtitle: shop == null
              ? NameScreen.subtitle
              : '${NameScreen.subtitle}\n$shop',
        ),
        const SizedBox(height: 28),
        TextField(
          controller: _name,
          enabled: !_busy,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.name],
          // A little room past the limit so a pasted name is trimmed, not cut, before the check.
          inputFormatters: [
            LengthLimitingTextInputFormatter(PersonName.maxLength + 10),
          ],
          onSubmitted: (_) => _save(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          style: SaafType.title.copyWith(color: SaafColors.textStrong),
          decoration: InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. Ramu',
            errorText: _error,
            errorMaxLines: 3,
          ),
        ),
        const SizedBox(height: 20),
        BusyButton(
          label: 'Continue',
          busyLabel: 'Saving…',
          busy: _busy,
          onPressed: _save,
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
  }
}
