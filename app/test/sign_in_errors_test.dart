import 'package:flutter_test/flutter_test.dart';
import 'package:lists/auth/auth_service.dart';
import 'package:lists/auth/sign_in_errors.dart';

void main() {
  test('closing the Google popup counts as cancelling', () {
    expect(
      resultForFirebaseError('popup-closed-by-user'),
      SignInResult.cancelled,
    );
    expect(
      resultForFirebaseError('cancelled-popup-request'),
      SignInResult.cancelled,
    );
    expect(resultForFirebaseError('user-cancelled'), SignInResult.cancelled);
  });

  test('a blocked popup says so, since retrying alone never helps', () {
    expect(resultForFirebaseError('popup-blocked'), SignInResult.popupBlocked);
  });

  test('anything else is a failure', () {
    expect(
      resultForFirebaseError('network-request-failed'),
      SignInResult.failed,
    );
    expect(resultForFirebaseError('unauthorized-domain'), SignInResult.failed);
  });
}
