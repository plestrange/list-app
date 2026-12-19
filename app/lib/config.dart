import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Settings passed in at build time: `--dart-define-from-file=prod.json`
/// (made by tool/make_prod_config.sh). None of them is a secret, but they name
/// the Firebase project, so prod.json isn't committed.
abstract final class Config {
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const _authDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
  static const _webApiKey = String.fromEnvironment('FIREBASE_WEB_API_KEY');
  static const _webAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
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

  /// The web and Android apps are separate Firebase apps, each with its own
  /// restricted API key (../../infra/firebase.tf).
  static FirebaseOptions get firebaseOptions => kIsWeb
      ? const FirebaseOptions(
          apiKey: _webApiKey,
          appId: _webAppId,
          messagingSenderId: _senderId,
          projectId: _projectId,
          authDomain: _authDomain,
        )
      : const FirebaseOptions(
          apiKey: _androidApiKey,
          appId: _androidAppId,
          messagingSenderId: _senderId,
          projectId: _projectId,
        );
}
