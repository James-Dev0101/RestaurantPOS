import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_pos/auth.dart';
import 'package:restaurant_pos/main.dart';
import 'package:restaurant_pos/pos.dart';
import 'package:restaurant_pos/preview.dart' show PreviewRestaurant;

class FakeAccounts implements AccountService {
  final changes = StreamController<String?>();
  String? name;
  String? resent;
  @override
  Future<void> resend(String email) async {
    resent = email;
  }

  @override
  Stream<String?> get emails async* {
    yield null;
    yield* changes.stream;
  }

  @override
  Future<void> login(String email, String password) async => changes.add(email);
  @override
  Future<bool> register(
    String email,
    String password,
    String restaurant,
  ) async {
    name = restaurant;
    return true;
  }

  @override
  Future<void> logout() async => changes.add(null);
}

void main() {
  Future<void> open(
    WidgetTester tester,
    Size size, [
    AccountService? accounts,
  ]) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountsProvider.overrideWithValue(accounts),
          restaurantProvider.overrideWithValue(PreviewRestaurant()),
        ],
        child: const RestaurantPosApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.descendant(
      of: find.bySubtype<ButtonStyleButton>(),
      matching: find.text(label),
    );
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  final fields = find.byType(TextFormField);
  testWidgets('phone validation and missing configuration', (tester) async {
    await open(tester, const Size(320, 568));
    await tap(tester, 'Sign in');
    expect(find.text('Enter a valid email address'), findsOneWidget);
    await tester.enterText(fields.first, 'test@example.com');
    await tester.enterText(fields.last, 'password');
    await tap(tester, 'Sign in');
    expect(find.textContaining('Supabase is unavailable'), findsOneWidget);
  });
  testWidgets('registration awaits confirmation, then sign in and out', (
    tester,
  ) async {
    final fake = FakeAccounts();
    await open(tester, const Size(1280, 800), fake);
    await tap(tester, 'Create account');
    await tester.enterText(fields.first, 'Bistro');
    await tester.enterText(fields.at(1), 'test@example.com');
    await tester.enterText(fields.last, 'password');
    await tap(tester, 'Create account');
    expect(fake.name, 'Bistro');
    expect(find.textContaining('Check your inbox'), findsOneWidget);
    await tap(tester, 'Resend confirmation email');
    expect(fake.resent, 'test@example.com');
    await tester.enterText(fields.last, 'password');
    await tap(tester, 'Sign in');
    expect(find.text('Sales overview'), findsOneWidget);
    await tap(tester, 'Sign out');
    expect(find.text('Welcome back'), findsOneWidget);
  });
}
