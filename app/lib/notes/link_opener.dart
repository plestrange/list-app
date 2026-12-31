import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a link outside the app. Overridden in tests.
final linkOpenerProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// The kinds of link a note may open: someone else may have written it, and other
/// kinds can call a number or start another app.
const _schemes = {'http', 'https', 'mailto'};

/// Opens [href] with [open] if it's a web or email address; otherwise, or if that
/// fails, does nothing.
Future<void> openLink(Future<bool> Function(Uri) open, String? href) async {
  // Uri has the scheme in lower case.
  final uri = href == null ? null : Uri.tryParse(href);
  if (uri == null || !_schemes.contains(uri.scheme)) return;
  try {
    await open(uri);
  } on Object catch (e) {
    debugPrint('Could not open the link: $e');
  }
}
