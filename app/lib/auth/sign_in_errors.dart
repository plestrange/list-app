import 'auth_service.dart';

/// How a failed web sign-in (Firebase's Google popup) is reported: closing the
/// popup is a change of mind, not an error; a blocked popup needs the browser's
/// permission, which retrying alone never gets; anything else gets a message.
SignInResult resultForFirebaseError(String code) => switch (code) {
  'popup-closed-by-user' ||
  'cancelled-popup-request' ||
  'user-cancelled' => SignInResult.cancelled,
  'popup-blocked' => SignInResult.popupBlocked,
  _ => SignInResult.failed,
};
