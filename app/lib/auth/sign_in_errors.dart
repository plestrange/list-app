import 'auth_service.dart';

/// How a failed web sign-in (Firebase's Google popup) is reported: closing the
/// popup is a change of mind, not an error; anything else gets a message.
SignInResult resultForFirebaseError(String code) => switch (code) {
  'popup-closed-by-user' ||
  'cancelled-popup-request' ||
  'user-cancelled' => SignInResult.cancelled,
  _ => SignInResult.failed,
};
