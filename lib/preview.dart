import 'dart:typed_data';
// Separate entry point. Never initializes Supabase or accepts credentials.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth.dart';
import 'main.dart' show RestaurantPosApp;
import 'pos.dart';

void main() => runApp(
  ProviderScope(
    overrides: [
      restaurantProvider.overrideWithValue(PreviewRestaurant()),
      emailProvider.overrideWith((ref) => Stream.value('preview@example.com')),
    ],
    child: const RestaurantPosApp(),
  ),
);

class PreviewRestaurant implements Restaurant {
  final _expenses = <String, Json>{};
  @override
  Future<void> saveExpense(String id, int? revision, Json values) async {
    final old = _expenses[id];
    if (old?['revision'] != revision) {
      throw const FormatException('Expense changed. Reopen it.');
    }
    _expenses[id] = {
      'id': id,
      ...?old,
      ...values,
      'revision': (revision ?? -1) + 1,
    };
  }

  @override
  Future<Json> finance(DateTime start, DateTime end) async {
    bool included(DateTime date) => !date.isBefore(start) && date.isBefore(end);
    final paid = orders.where((o) => o.status == 'paid' && included(o.closed!));
    final expenses =
        _expenses.values
            .where(
              (e) =>
                  e['voided'] != true &&
                  included(DateTime.parse(e['spent_on'])),
            )
            .toList()
          ..sort((a, b) => b['spent_on'].compareTo(a['spent_on']));
    return {
      'paid': paid.fold<int>(0, (sum, o) => sum + o.total),
      'tax': paid.fold<int>(0, (sum, o) => sum + o.total - o.subtotal),
      'count': paid.length,
      'expenses': expenses,
    };
  }

  @override
  String get name => profile['restaurant_name'];
  @override
  final Json profile = {'restaurant_name': 'Juniper Kitchen'};
  @override
  Future<void> saveProfile(Json changes) async => profile.addAll(changes);
  final tables = <DiningTable>[];
  final menu = <Dish>[];
  final orders = <Ticket>[];
  PreviewRestaurant({bool seed = true}) {
    if (!seed) return;
    for (final dish in [
      ('Mushroom risotto', 1450),
      ('Lemon tart', 650),
      ('Iced latte', 450),
      ('Margherita pizza', 1600),
      ('Caesar salad', 850),
    ]) {
      menu.add(
        Dish(
          uuid.v4(),
          dish.$1,
          dish.$2,
          true,
          ['Mains', 'Desserts', 'Drinks', 'Mains', 'Salads'][menu.length],
        ),
      );
    }
    for (int i = 1; i <= 8; i++) {
      tables.add(DiningTable(uuid.v4(), '$i', i.isEven ? 4 : 2));
    }
    final today = DateTime.now();
    for (int i = 6; i >= 0; i--) {
      for (int j = 0; j < [10, 6, 12, 7, 4, 9, 5][i]; j++) {
        final date = i == 0
            ? today.subtract(Duration(minutes: (10 - j) * 9))
            : DateTime(today.year, today.month, today.day - i, 12, j);
        orders.insert(
          0,
          Ticket(
            uuid.v4(),
            orders.length + 1,
            j.isEven ? 'Table ${j + 1}' : 'Takeaway',
            [menu[(i + j) % 5].line(j % 3 + 1)],
            date,
            'paid',
            date,
          ),
        );
      }
    }
    for (final d in menu.take(2)) {
      orders.insert(
        0,
        Ticket(
          uuid.v4(),
          orders.length + 1,
          'Table ${orders.length - 49}',
          [d.line(2)],
          today,
          'open',
          null,
          tables[orders.length - 50].id,
        ),
      );
    }
  }
  @override
  Future<Overview> load() async => Overview(
    List.of(menu),
    List.of(orders),
    DateTime.now(),
    List.of(tables),
    List.of(stock),
    movements.take(50).toList(),
    profile['tax_bps'] ?? 0,
  );
  final stock = <Json>[], movements = <Json>[];
  void _checkOpen(String? name) {
    if (name != null &&
        orders.any(
          (o) => o.status == 'open' && o.lines.any((l) => l['name'] == name),
        )) {
      throw const FormatException(
        'Finish the open orders using this item before deleting it.',
      );
    }
  }

  @override
  Future<void> deleteDish(Dish dish) async {
    _checkOpen(dish.name);
    if (!menu.remove(dish)) {
      throw const FormatException('Refresh the menu and try again.');
    }
    images.remove(dish.photoPath);
    for (final item in List.of(stock)) {
      if (item['dish_id'] == dish.id) await saveStock(item, {'dish_id': null});
    }
  }

  @override
  Future<void> deleteStock(Json item) async {
    _checkOpen(menu.where((d) => d.id == item['dish_id']).firstOrNull?.name);
    if (!stock.remove(item)) {
      throw const FormatException('Refresh inventory and try again.');
    }
  }

  @override
  Future<void> saveStock(
    Json? item,
    Json values, {
    Uint8List? photo,
    bool removePhoto = false,
  }) async {
    values = {...values};
    if (removePhoto) values['photo_path'] = null;
    if (photo != null) {
      final path = uuid.v4();
      images[path] = photo;
      values['photo_path'] = path;
    }
    final row = <String, dynamic>{'id': uuid.v4(), ...?item, ...values};
    final delta = row['quantity'] - (item?['quantity'] ?? 0);
    if (item == null) {
      stock.add(row);
    } else {
      stock[stock.indexOf(item)] = row;
    }
    if (item == null || delta != 0) {
      movements.insert(0, {
        'stock_id': row['id'],
        'unit': row['unit'],
        'delta': delta,
        'balance': row['quantity'],
        'reason': values['reason'] ?? 'Opening stock',
        'created_at': DateTime.now().toIso8601String(),
      });
    }
  }

  final images = <String, Uint8List>{};
  @override
  Future<Uint8List> photoBytes(String path) async => images[path]!;
  @override
  Future<void> save(
    Dish dish, {
    Uint8List? photo,
    Json? stockItem,
    bool removePhoto = false,
  }) async {
    if (stockItem != null &&
        (!stock.contains(stockItem) || stockItem['dish_id'] != null)) {
      throw const FormatException('Stock changed. Reopen the menu item form.');
    }
    String? path = removePhoto ? null : dish.photoPath;
    if (photo != null) {
      path = uuid.v4();
      images[path] = photo;
    }
    if (path != dish.photoPath) images.remove(dish.photoPath);
    final saved = Dish(
      dish.id.isEmpty ? uuid.v4() : dish.id,
      dish.name,
      dish.cents,
      dish.available,
      dish.category,
      path,
    );
    if (dish.id.isEmpty) {
      if (stockItem != null) {
        await saveStock(stockItem, {'dish_id': saved.id, 'per_serving': 1});
      }
      menu.add(saved);
    } else {
      menu[menu.indexWhere((d) => d.id == dish.id)] = saved;
    }
  }

  @override
  Future<void> saveTable(DiningTable table, {bool archive = false}) async {
    if (tables.any(
      (t) =>
          t.id != table.id &&
          t.label.toLowerCase() == table.label.toLowerCase(),
    )) {
      throw const FormatException('Choose a unique table label.');
    }
    if (archive) {
      tables.removeWhere((t) => t.id == table.id);
      return;
    }
    if (table.id.isEmpty) {
      tables.add(DiningTable(uuid.v4(), table.label, table.seats));
      return;
    }
    tables[tables.indexWhere((t) => t.id == table.id)] = table;
  }

  @override
  Future<void> place(
    String id,
    DiningTable? table,
    List<Json> lines, {
    int taxBps = 0,
  }) async {
    final destination = table == null ? 'Takeaway' : 'Table ${table.label}';
    await _orderStock([], lines);
    orders.insert(
      0,
      Ticket(
        id,
        orders.length + 1,
        destination,
        lines,
        DateTime.now(),
        'open',
        null,
        table?.id,
        taxBps,
      ),
    );
  }

  @override
  Future<void> changeOrder(
    Ticket order,
    String status, {
    List<Json>? lines,
  }) async {
    final index = orders.indexOf(order);
    if (index < 0 || order.status != 'open') {
      throw const FormatException('Order changed. Refresh orders.');
    }
    await _orderStock(
      order.lines,
      status == 'cancelled' ? [] : lines ?? order.lines,
    );
    orders[index] = Ticket(
      order.id,
      order.number,
      order.destination,
      lines ?? order.lines,
      order.created,
      status,
      status == 'open' ? null : DateTime.now(),
      order.tableId,
      order.taxBps,
    );
  }

  Future<void> _orderStock(List<Json> before, List<Json> after) async {
    for (final item in List.of(stock)) {
      final dish = menu.where((d) => d.id == item['dish_id']).firstOrNull;
      num count(List<Json> lines) => lines
          .where((l) => l['name'] == dish?.name)
          .fold<num>(0, (n, l) => n + l['qty']);
      final delta = count(after) - count(before);
      if (delta != 0) {
        await saveStock(item, {
          'quantity': item['quantity'] - delta * item['per_serving'],
          'reason': 'Order updated',
        });
      }
    }
  }
}
