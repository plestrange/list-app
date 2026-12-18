import 'package:firebase_core/firebase_core.dart';

/// Settings passed in at build time: `--dart-define-from-file=prod.json`
/// (made by tool/make_prod_config.sh). None of them is a secret, but they name
/// the Firebase project, so prod.json isn't committed.
abstract final class Config {
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const _androidApiKey = String.fromEnvironment(
    'FIREBASE_ANDROID_API_KEY',
  );
  static const _androidAppId = String.fromEnvironment(
    'FIREBASE_ANDROID_APP_ID',
  );

  /// The web OAuth client Android's Google sign-in addresses its token to.
  static const googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
  );

  static const firebaseOptions = FirebaseOptions(
    apiKey: _androidApiKey,
    appId: _androidAppId,
    messagingSenderId: _senderId,
    projectId: _projectId,
  );
}
