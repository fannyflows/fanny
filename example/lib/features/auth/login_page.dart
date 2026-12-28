import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';

import '../../design/design.dart';
import '../../l10n/app_strings.dart';
import '../demo/demo_start.dart';

const demoEmail = 'ada@field.test';
const demoPassword = 'field-note';

/// Sign-in screen. Keys (`emailField`, `passwordField`, `signInButton`,
/// `loginError`) are the ones the `sign_in`, `login_missing` and
/// `login_wrong` flows rely on.
class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.onSignedIn,
  });

  final VoidCallback onSignedIn;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter your email and password.');
      return;
    }
    if (password != demoPassword) {
      setState(() => _error = 'Wrong password.');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onSignedIn();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ValueListenableBuilder<bool>(
          valueListenable: DemoStartSession.available,
          builder: (context, demoAvailable, _) {
            // Extra bottom inset while the demo starter card is up so
            // email / password / Sign in stay scrollable clear of it.
            final showDemoCard = demoAvailable &&
                UiFlowConfig.pace.value != UiFlowPace.fast;
            final bottomInset =
                showDemoCard ? DemoStartBanner.clearance : 24.0;
            return Align(
              alignment: Alignment.topCenter,
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(24, 28, 24, bottomInset),
                    child: _form(context, showBrand: true),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _form(BuildContext context, {required bool showBrand}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showBrand) ...[
          Text(t('app.title'), style: theme.textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(
            t('login.fannyLine'),
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 28),
        ],
        Text(t('action.signIn'), style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          t('login.signInHint'),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        AppField(
          fieldKey: 'emailField',
          label: t('field.email'),
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: AppTokens.gapSmall),
        AppField(
          fieldKey: 'passwordField',
          label: t('field.password'),
          controller: _passwordController,
          obscureText: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _signIn(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            key: const ValueKey('loginError'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.error,
            ),
          ),
        ],
        const SizedBox(height: 16),
        AppButton(
          key: const ValueKey('signInButton'),
          label: t('action.signIn'),
          variant: AppButtonVariant.secondary,
          expand: true,
          loading: _busy,
          onPressed: _signIn,
        ),
        const SizedBox(height: 14),
        Text(
          '$demoEmail / $demoPassword',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: 'monospace',
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}
