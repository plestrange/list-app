import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../config.dart';
import 'auth_service.dart';
import 'sign_in_errors.dart';

/// Signing in with Google through Firebase. On the web, Firebase's own Google
/// popup signs you in. On Android, the system's Google account picker gives a
/// Google ID token, which is exchanged for Firebase's.
class FirebaseAuthService implements AuthService {
  FirebaseAuthService._();

  /// Sets up Firebase and Google sign-in, and waits until Firebase knows
  /// whether someone is already signed in, so the first screen is the right one.
  static Future<FirebaseAuthService> start() async {
    await Firebase.initializeApp(options: Config.firebaseOptions);
    if (!kIsWeb) {
      await GoogleSignIn.instance.initialize(
        serverClientId: Config.googleServerClientId,
      );
    }
    await FirebaseAuth.instance.authStateChanges().first;
    return FirebaseAuthService._();
  }

  static AppUser? _toAppUser(User? user) => user == null
      ? null
      : AppUser(
          uid: user.uid,
          name: user.displayName ?? user.email ?? 'Signed in',
          email: user.email ?? '',
        );

  @override
  AppUser? get current => _toAppUser(FirebaseAuth.instance.currentUser);

  @override
  Stream<AppUser?> get changes =>
      FirebaseAuth.instance.authStateChanges().map(_toAppUser);

  @override
  Future<SignInResult> signIn() async {
    if (kIsWeb) return _signInWithPopup();
    try {
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) return SignInResult.failed;
      await FirebaseAuth.instance.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
      return SignInResult.signedIn;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return SignInResult.cancelled;
      }
      debugPrint('Google sign-in failed: ${e.code.name} ${e.description}');
      return SignInResult.failed;
    } catch (e) {
      debugPrint('Sign-in failed: $e');
      return SignInResult.failed;
    }
  }

  Future<SignInResult> _signInWithPopup() async {
    try {
      await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
      return SignInResult.signedIn;
    } on FirebaseAuthException catch (e) {
      final result = resultForFirebaseError(e.code);
      if (result != SignInResult.cancelled) {
        debugPrint('Web sign-in failed: ${e.code} ${e.message}');
      }
      return result;
    } catch (e) {
      debugPrint('Web sign-in failed: $e');
      return SignInResult.failed;
    }
  }

  @override
  Future<void> signOut() async {
    await FirebaseAuth.instance.signOut();
    if (!kIsWeb) await GoogleSignIn.instance.signOut();
  }
}
