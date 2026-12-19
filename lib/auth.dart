import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:flutter/foundation.dart';

abstract interface class AccountService {
  Stream<String?> get emails;
  Future<void> resend(String email);
  Future<void> login(String email, String password);
  Future<bool> register(String email, String password, String restaurant);
  Future<void> logout();
}

class SupabaseAccounts implements AccountService {
  SupabaseAccounts(this.auth);
  final GoTrueClient auth;

  String? get emailRedirect => kIsWeb ? Uri.base.resolve('/').toString() : null;

  @override
  Future<void> resend(String email) async {
    await auth.resend(
      type: OtpType.signup,
      email: email,
      emailRedirectTo: emailRedirect,
    );
  }

  @override
  Stream<String?> get emails async* {
    yield auth.currentSession?.user.email;
    yield* auth.onAuthStateChange.map((event) => event.session?.user.email);
  }

  @override
  Future<void> login(String email, String password) async {
    await auth.signInWithPassword(email: email, password: password);
  }

  @override
  Future<bool> register(
    String email,
    String password,
    String restaurant,
  ) async {
    final response = await auth.signUp(
      email: email,
      password: password,
      emailRedirectTo: emailRedirect,
      data: {'restaurant_name': restaurant},
    );
    return response.session == null;
  }

  @override
  Future<void> logout() => auth.signOut(scope: SignOutScope.local);
}

final accountsProvider = Provider<AccountService?>((ref) => null);
final emailProvider = StreamProvider<String?>(
  (ref) => ref.watch(accountsProvider)?.emails ?? Stream<String?>.value(null),
);

final actionProvider = NotifierProvider<AccountAction, AsyncValue<void>>(
  AccountAction.new,
);

class AccountAction extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  void clear() => state = const AsyncData(null);

  Future<bool> run(Future<bool> Function(AccountService) action) async {
    if (state.isLoading) return false;
    state = const AsyncLoading();
    final service = ref.read(accountsProvider);
    if (service == null) {
      state = AsyncError(
        'Supabase is unavailable. Check the project URL and public key, then restart the app.',
        StackTrace.current,
      );
      return false;
    }
    try {
      final result = await action(service);
      clear();
      return result;
    } catch (e, stack) {
      final message = switch (e) {
        AuthException(code: 'invalid_credentials') =>
          'Incorrect email or password.',
        AuthException(code: 'email_not_confirmed') => const PendingEmail(),
        AuthException(statusCode: '429') =>
          'Too many attempts. Please try again later.',
        AuthRetryableFetchException() =>
          'Could not connect. Check your network and try again.',
        AuthException() => e.message,
        _ => 'Unable to complete the request. Please try again.',
      };
      state = AsyncError(message, stack);
      return false;
    }
  }
}

class PendingEmail {
  const PendingEmail();
  @override
  String toString() =>
      'Confirm your email before signing in. Check your inbox and spam folder.';
}
