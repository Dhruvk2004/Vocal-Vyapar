// Sign-in and sign-up (S02, D24), owner: Dhruv: email + password, or Continue with Google, and a
// reset link for a forgotten password. No role is picked here: the server says it after sign-in.
import 'package:flutter/material.dart';

import '../../account/account_controller.dart';
import '../../theme/saaf_tokens.dart';
import 'account_parts.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.account, this.demoHint});

  final AccountController account;

  /// Shown while the app runs on demo accounts (P1).
  final String? demoHint;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _signUp = false;
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  static final _emailShape = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String? _checkEmail(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter your email.';
    if (!_emailShape.hasMatch(v)) return 'That email doesn’t look right.';
    return null;
  }

  String? _checkPassword(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Enter your password.';
    if (_signUp && v.length < 6) return 'Use at least 6 characters.';
    return null;
  }

  Future<void> _run(Future<String?> Function() call) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await call();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final email = _email.text.trim();
    final password = _password.text;
    _run(
      () => _signUp
          ? widget.account.signUp(email, password)
          : widget.account.signIn(email, password),
    );
  }

  Future<void> _forgotPassword() async {
    final problem = _checkEmail(_email.text);
    if (problem != null) {
      setState(
        () => _error = 'Enter your email above, then tap “Forgot password?”.',
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final message = await widget.account.sendPasswordReset(_email.text);
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  void _switchMode() => setState(() {
    _signUp = !_signUp;
    _error = null;
    _form.currentState?.reset();
  });

  @override
  Widget build(BuildContext context) {
    final notice = widget.account.notice;
    return AccountPage(
      children: [
        BrandHeader(
          title: 'Vocal Vyapar',
          subtitle: _signUp ? 'Create your account' : 'Sign in to your shop',
        ),
        const SizedBox(height: 28),
        if (notice != null && _error == null) ...[
          NoticeBox(message: notice, tone: NoticeTone.info),
          const SizedBox(height: 16),
        ],
        if (_error != null) ...[
          NoticeBox(message: _error!, tone: NoticeTone.error),
          const SizedBox(height: 16),
        ],
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                TextFormField(
                  controller: _email,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(labelText: 'Email'),
                  validator: _checkEmail,
                ),
                TextFormField(
                  controller: _password,
                  enabled: !_busy,
                  obscureText: !_showPassword,
                  textInputAction: TextInputAction.done,
                  autofillHints: [
                    _signUp
                        ? AutofillHints.newPassword
                        : AutofillHints.password,
                  ],
                  onFieldSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    labelText: 'Password',
                    helperText: _signUp ? 'At least 6 characters' : null,
                    suffixIcon: IconButton(
                      tooltip: _showPassword
                          ? 'Hide password'
                          : 'Show password',
                      icon: Icon(
                        _showPassword ? Icons.visibility_off : Icons.visibility,
                      ),
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                  validator: _checkPassword,
                ),
              ],
            ),
          ),
        ),
        if (!_signUp)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _busy ? null : _forgotPassword,
              child: const Text('Forgot password?'),
            ),
          )
        else
          const SizedBox(height: 16),
        const SizedBox(height: 4),
        BusyButton(
          label: _signUp ? 'Create account' : 'Sign in',
          busyLabel: _signUp ? 'Creating…' : 'Signing in…',
          busy: _busy,
          onPressed: _submit,
        ),
        const SizedBox(height: 16),
        Row(
          spacing: 12,
          children: [
            const Expanded(child: Divider()),
            Text('or', style: SaafType.meta),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _busy ? null : () => _run(widget.account.signInWithGoogle),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ),
          child: const Text('Continue with Google'),
        ),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _signUp ? 'Have an account?' : 'New here?',
              style: SaafType.body.copyWith(color: SaafColors.textMuted),
            ),
            TextButton(
              onPressed: _busy ? null : _switchMode,
              child: Text(_signUp ? 'Sign in' : 'Create an account'),
            ),
          ],
        ),
        if (widget.demoHint != null) ...[
          const SizedBox(height: 12),
          Text(
            widget.demoHint!,
            textAlign: TextAlign.center,
            style: SaafType.meta,
          ),
        ],
      ],
    );
  }
}
