import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Who is signed in.
class AppUser {
  const AppUser({required this.uid, required this.name, required this.email});

  /// Firebase's id for the account: the owner of everything they make.
  final String uid;
  final String name;
  final String email;
}

/// How a sign-in attempt ended. [cancelled] is the person closing the account
/// picker, which isn't an error; [popupBlocked] is a browser refusing the web
/// version's Google popup; [failed] is anything else (no signal, a
/// misconfigured build).
enum SignInResult { signedIn, cancelled, popupBlocked, failed }

/// Signing in and out. The app uses [FirebaseAuthService]; tests use a fake.
abstract interface class AuthService {
  /// Who is signed in now, or null.
  AppUser? get current;

  /// Each change of who is signed in (null when no one is).
  Stream<AppUser?> get changes;

  Future<SignInResult> signIn();

  Future<void> signOut();
}

/// Overridden in main() with the Firebase service, and in tests with a fake.
final authServiceProvider = Provider<AuthService>(
  (ref) => throw UnimplementedError('Override authServiceProvider'),
);

/// Who is signed in, kept up to date.
final currentUserProvider = StreamProvider<AppUser?>((ref) async* {
  final auth = ref.watch(authServiceProvider);
  yield auth.current;
  yield* auth.changes;
});
