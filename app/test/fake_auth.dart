import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/auth/auth_service.dart';
import 'package:lists/main.dart';

/// An [AuthService] for tests: starts with [user] signed in (or no one), and
/// answers the next sign-in with [nextResult].
class FakeAuth implements AuthService {
  FakeAuth({this.user, this.nextResult = SignInResult.signedIn});

  static const signedInUser = AppUser(
    uid: 'u1',
    name: 'Pat',
    email: 'p@example.com',
  );

  AppUser? user;
  SignInResult nextResult;
  final _changes = StreamController<AppUser?>.broadcast();

  @override
  AppUser? get current => user;

  @override
  Stream<AppUser?> get changes => _changes.stream;

  @override
  Future<SignInResult> signIn() async {
    if (nextResult == SignInResult.signedIn) {
      user = signedInUser;
      _changes.add(user);
    }
    return nextResult;
  }

  @override
  Future<void> signOut() async {
    user = null;
    _changes.add(null);
  }
}

Future<void> pumpApp(WidgetTester tester, FakeAuth auth) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authServiceProvider.overrideWithValue(auth)],
      child: const ListsApp(),
    ),
  );
  await tester.pumpAndSettle();
}
