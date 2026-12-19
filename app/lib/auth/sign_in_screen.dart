import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_service.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  var _busy = false;

  Future<void> _signIn() async {
    setState(() => _busy = true);
    final result = await ref.read(authServiceProvider).signIn();
    if (!mounted) return;
    setState(() => _busy = false);
    final message = switch (result) {
      SignInResult.signedIn || SignInResult.cancelled => null,
      SignInResult.popupBlocked =>
        'Your browser blocked the sign-in window. '
            'Allow pop-ups for this site and try again.',
      SignInResult.failed =>
        "Couldn't sign in. Check your connection and try again.",
    };
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Lists', style: theme.textTheme.displaySmall),
                  const SizedBox(height: 8),
                  Text(
                    'Notes and shopping lists for the two of you.',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),
                  FilledButton(
                    onPressed: _busy ? null : _signIn,
                    child: const Text('Sign in with Google'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
