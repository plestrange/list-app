import 'package:flutter/material.dart';

/// The home screen. Folders and cards arrive in stage 2; for now it shows the
/// empty state.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Lists')),
      body: Center(
        child: Text(
          'Nothing here yet',
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
