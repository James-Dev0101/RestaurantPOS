import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_pos/main.dart';
import 'package:restaurant_pos/auth.dart';
import 'package:restaurant_pos/pos.dart';
import 'package:restaurant_pos/preview.dart' show PreviewRestaurant;

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(820, 1024),
    const Size(1280, 800),
  ]) {
    testWidgets('Menu to paid order at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final store = PreviewRestaurant(seed: false);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            emailProvider.overrideWith(
              (ref) => Stream.value('test@example.org'),
            ),
            restaurantProvider.overrideWithValue(store),
          ],
          child: const RestaurantPosApp(),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Add menu item'));
      await tester.enterText(find.byType(TextFormField).first, 'Soup');
      await tester.enterText(find.byType(TextFormField).at(1), 'Starters');
      await tester.enterText(find.byType(TextFormField).last, '8500');
      await tap(find.text('Save item'));
      expect(store.menu.single.category, 'Starters');
      Future<void> setTax(String rate) async {
        await tap(find.byTooltip('Edit profile'));
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Tax rate'),
          rate,
        );
        await tap(find.text('Save profile'));
      }

      await setTax('7.25');
      await tap(find.text('New order'));
      await tap(find.text('Starters'));
      await tap(find.text('Takeaway'));
      await tap(find.byTooltip('Add Soup'));
      await tap(find.byTooltip('Add Soup'));
      expect(find.text('Tax (7.25%)'), findsOneWidget);
      expect(find.text('MMK 1233'), findsOneWidget);
      await tap(find.text('Place order'));
      expect(store.orders.single.total, 18233);
      await setTax('0');
      await tap(find.textContaining('#1 '));
      await tap(find.text('Confirm cash received'));
      expect((await store.load()).sales(0), 18233);
      expect(find.text('Paid'), findsOneWidget);
      await tap(find.text('View all'));
      await tap(find.text('Menu').last);
      await tap(find.text('Soup'));
      await tap(find.text('Available to order'));
      await tap(find.text('Save item'));
      expect(store.menu.single.available, isFalse);
      await tap(find.text('Menu').last);
      await tap(find.text('Soup'));
      await tap(find.text('Available to order'));
      await tap(find.text('Save item'));
      await tap(find.text('Tables').last);
      await tap(find.text('Add table').last);
      await tester.enterText(find.byType(TextFormField).first, 'A1');
      await tap(find.text('Save table'));
      expect(find.textContaining('Reserved'), findsNothing);
      await tap(find.text('Start order'));
      bool selected(String label) => tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
          .selected;
      expect(selected('Dine in'), isTrue);
      expect(selected('Takeaway'), isFalse);
      await tap(find.text('Takeaway'));
      expect(selected('Dine in'), isFalse);
      expect(selected('Takeaway'), isTrue);
      await tap(find.text('Dine in'));
      expect(selected('Takeaway'), isFalse);
      await tap(find.byTooltip('Add Soup'));
      await tap(find.text('Place order'));
      expect((await store.load()).status(store.tables.single), 'Not Available');
      final ticket = store.orders.first;
      expect(ticket.tableId, store.tables.single.id);
      await tap(find.byTooltip('Edit order'));
      await tap(find.byTooltip('Add Soup'));
      await tap(find.text('Save changes'));
      expect(store.orders.first.id, ticket.id);
      expect(store.orders.first.total, 17000);
      await tap(find.text('View order'));
      await tap(find.text('Edit order'));
      await tap(find.byTooltip('Remove Soup'));
      await tap(find.text('Save changes'));
      expect(store.orders.first.total, 8500);
      expect(store.orders.length, 2);
      await tap(find.text('View order'));
      await tap(find.text('Confirm cash received'));
      expect(find.text('Start order'), findsOneWidget);
      await tap(find.byTooltip('Edit table A1'));
      await tap(find.text('Remove table'));
      await tap(find.text('Confirm removal'));
      expect(store.tables, isEmpty);
      await tap(find.text('Inventory').last);
      await tap(find.text('Add stock item'));
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(fields.at(0), 'Rice');
      await tester.enterText(fields.at(1), '200');
      await tester.enterText(fields.at(2), 'kg');
      await tester.pump();
      expect(find.text('Cost for 1 kg (MMK)'), findsOneWidget);
      await tester.enterText(fields.at(3), '2000');
      await tester.enterText(fields.at(4), '100');
      await tap(find.text('Save item'));
      expect(find.text('MMK 400000'), findsNWidgets(2));
      expect(find.text('Out of stock'), findsNothing);
      expect(find.text('History'), findsNothing);
      await tap(find.byTooltip('Edit stock item'));
      await tester.enterText(fields.at(1), '1.25');
      await tester.enterText(fields.at(3), '4000');
      await tester.enterText(fields.at(4), '1');
      await tap(find.text('Save item'));
      expect(find.text('Low stock (0)'), findsOneWidget);
      expect(find.text('Total amount'), findsOneWidget);
      expect(find.text('MMK 5000'), findsNWidgets(2));
      await tap(find.byTooltip('Edit stock item'));
      expect(fields, findsNWidgets(5));
      await tester.enterText(fields.at(2), 'kilogram');
      await tester.pump();
      expect(find.text('Cost for 1 kilogram (MMK)'), findsOneWidget);
      await tap(find.text('Save item'));
      expect(store.stock.single['unit'], 'kilogram');
      expect(store.stock.single['quantity'], 1.25);
      await tap(find.byTooltip('Edit stock item'));
      await tester.enterText(fields.at(1), '1');
      await tap(find.text('Save item'));
      expect(store.stock.single['quantity'], 1);
      expect(find.text('Low stock (1)'), findsOneWidget);
      await tap(find.text('Dashboard').last);
      expect(find.text('Low stock · 1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
