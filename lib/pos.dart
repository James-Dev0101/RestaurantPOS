import 'dart:typed_data';
import 'dart:convert';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;
const uuid = Uuid();
String money(int amount) => 'MMK $amount';

class Dish {
  const Dish(
    this.id,
    this.name,
    this.cents, [
    this.available = true,
    this.category = 'Uncategorized',
    this.photoPath,
  ]);
  final String id, name, category;
  List<String> get categoryNames {
    try {
      final decoded = jsonDecode(category);
      if (decoded is List && decoded.every((v) => v is String)) {
        return decoded.cast<String>();
      }
    } on FormatException {
      // Legacy categories are plain text.
    }
    return [category];
  }

  String get categoryLabel => categoryNames.join(' · ');
  static String encodeCategories(Iterable<String> values) =>
      jsonEncode(values.toList());
  final String? photoPath;
  final int cents;
  final bool available;
  factory Dish.from(Json m) => Dish(
    m['id'],
    m['name'],
    m['cents'],
    m['available'],
    m['category'] ?? 'Uncategorized',
    m['photo_path'],
  );
  Json line(int qty) => {'id': id, 'name': name, 'cents': cents, 'qty': qty};
}

class DiningTable {
  const DiningTable(this.id, this.label, this.seats, {this.revision = 0});
  final String id, label;
  final int seats, revision;
  factory DiningTable.from(Json row) => DiningTable(
    row['id'],
    row['label'],
    row['seats'],
    revision: row['revision'],
  );
  DiningTable change({String? name, int? capacity}) =>
      DiningTable(id, name ?? label, capacity ?? seats, revision: revision);
}

// One basis point is 0.01%. Round the full order once to whole MMK.
int orderTax(int subtotal, int taxBps) => (subtotal * taxBps + 5000) ~/ 10000;
String taxPercent(int taxBps) =>
    (taxBps / 100).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

class Ticket {
  Ticket(
    this.id,
    this.number,
    this.destination,
    this.lines,
    this.created,
    this.status,
    this.closed, [
    this.tableId,
    this.taxBps = 0,
  ]);
  final String? tableId;
  final String id, destination, status;
  final int number;
  final List<Json> lines;
  final DateTime created;
  final DateTime? closed;
  final int taxBps;
  int get total => subtotal + orderTax(subtotal, taxBps);
  int get subtotal => lines.fold<int>(
    0,
    (sum, l) => sum + (l['qty'] as int) * (l['cents'] as int),
  );
  factory Ticket.from(Json o) => Ticket(
    o['id'],
    o['ticket'],
    o['destination'],
    List<Json>.from(o['lines']),
    DateTime.parse(o['created_at']).toLocal(),
    o['status'],
    o['closed_at'] == null ? null : DateTime.parse(o['closed_at']).toLocal(),
    o['table_id'],
    o['tax_bps'] ?? 0,
  );
}

class Overview {
  Overview(
    this.menu,
    this.orders,
    DateTime now, [
    this.tables = const [],
    this.stock = const [],
    this.movements = const [],
    this.taxBps = 0,
  ]) : today = DateTime(now.year, now.month, now.day);
  final int taxBps;
  final List<DiningTable> tables;
  final List<Json> stock, movements;
  Iterable<Json> get lowStockItems =>
      stock.where((item) => item['quantity'] <= item['minimum']);
  int get lowCount => lowStockItems.length;
  late final occupied = {
    for (final o in open)
      if (o.tableId != null) o.tableId!: o,
  };
  String status(DiningTable table) =>
      occupied.containsKey(table.id) ? 'Not Available' : 'Available';
  final List<Dish> menu;
  final List<Ticket> orders;
  final DateTime today;
  DateTime day(int offset) =>
      DateTime(today.year, today.month, today.day + offset);
  List<Ticket> get open => orders.where((o) => o.status == 'open').toList();
  Iterable<Ticket> paid(int offset) => orders.where(
    (o) =>
        o.status == 'paid' &&
        !o.closed!.isBefore(day(offset)) &&
        o.closed!.isBefore(day(offset + 1)),
  );
  int sales(int offset) => paid(offset).fold(0, (sum, o) => sum + o.total);
  List<MapEntry<String, int>> get popular {
    final counts = <String, int>{};
    for (final o in orders.where(
      (o) =>
          o.status == 'paid' &&
          !o.closed!.isBefore(day(-6)) &&
          o.closed!.isBefore(day(1)),
    )) {
      for (final l in o.lines) {
        counts[l['name']] = (counts[l['name']] ?? 0) + (l['qty'] as int);
      }
    }
    return counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}

String calendarDate(DateTime date) => date.toIso8601String().split('T').first;

abstract interface class Restaurant {
  Future<Json> finance(DateTime start, DateTime end);
  Future<void> saveExpense(String id, int? revision, Json values);
  String get name;
  Json get profile;
  Future<void> saveProfile(Json changes);
  Future<Overview> load();
  Future<void> save(
    Dish dish, {
    Uint8List? photo,
    bool removePhoto = false,
    Json? stockItem,
  });
  Future<Uint8List> photoBytes(String path);
  Future<void> place(
    String id,
    DiningTable? table,
    List<Json> lines, {
    int taxBps = 0,
  });
  Future<void> saveTable(DiningTable table, {bool archive = false});
  Future<void> saveStock(
    Json? item,
    Json values, {
    Uint8List? photo,
    bool removePhoto = false,
  });
  Future<void> deleteStock(Json item);
  Future<void> deleteDish(Dish dish);
  Future<void> changeOrder(Ticket order, String status, {List<Json>? lines});
}

class SupabaseRestaurant implements Restaurant {
  SupabaseRestaurant(this.client);
  final SupabaseClient client;
  @override
  Future<Json> finance(DateTime start, DateTime end) async {
    return await client.rpc(
          'pos_finance',
          params: {
            'p_start': start.toUtc().toIso8601String(),
            'p_end': end.toUtc().toIso8601String(),
            'p_first': calendarDate(start),
            'p_until': calendarDate(end),
          },
        )
        as Json;
  }

  @override
  Future<void> saveExpense(String id, int? revision, Json values) async {
    final expenses = client.from('pos_expenses');
    if (revision == null) {
      try {
        await expenses.insert({'id': id, ...values});
      } on PostgrestException catch (e) {
        if (e.code != '23505') rethrow;
        throw const FormatException(
          'Expense already saved. Close and refresh.',
        );
      }
      return;
    }
    final saved = await expenses
        .update(values)
        .eq('id', id)
        .eq('revision', revision)
        .eq('voided', false)
        .select('id')
        .maybeSingle();
    if (saved == null) {
      throw const FormatException('Expense changed. Refresh and reopen it.');
    }
  }

  @override
  Json get profile => client.auth.currentUser?.userMetadata ?? const {};

  @override
  Future<void> saveProfile(Json changes) async {
    await client.auth.updateUser(UserAttributes(data: changes));
  }

  @override
  String get name {
    final value = profile['restaurant_name'];
    return value is String && value.trim().isNotEmpty ? value : 'My restaurant';
  }

  @override
  Future<Overview> load() async {
    final Json result = await client.rpc('pos_floor');
    return Overview(
      List<Json>.from(result['menu']).map(Dish.from).toList(),
      List<Json>.from(result['orders']).map(Ticket.from).toList(),
      DateTime.now(),
      List<Json>.from(result['tables']).map(DiningTable.from).toList(),
      List<Json>.from(result['stock']),
      List<Json>.from(result['movements']),
      result['tax_bps'] ?? 0,
    );
  }

  StorageFileApi get photos => client.storage.from('pos-menu-photos');
  @override
  Future<Uint8List> photoBytes(String path) => photos.download(path);

  Future<void> _discard(String path) async {
    // The bucket policy protects images still referenced by a menu item.
    try {
      await photos.remove([path]);
    } on Exception {
      /* A failed cleanup must not repeat a saved order or dish. */
    }
  }

  @override
  Future<void> save(
    Dish dish, {
    Uint8List? photo,
    Json? stockItem,
    bool removePhoto = false,
  }) async {
    final old = dish.photoPath;
    String? path = removePhoto ? null : old;
    if (photo != null) {
      path = '${client.auth.currentUser!.id}/${uuid.v4()}.png';
      await photos.uploadBinary(
        path,
        photo,
        fileOptions: const FileOptions(contentType: 'image/png'),
      );
    }
    final data = {
      'name': dish.name,
      'cents': dish.cents,
      'category': dish.category,
      'photo_path': path,
    };
    try {
      if (dish.id.isEmpty && stockItem != null) {
        await client.rpc(
          'pos_menu_from_stock',
          params: {
            'p_stock': stockItem['id'],
            'p_revision': stockItem['revision'],
            'p_name': dish.name,
            'p_cents': dish.cents,
            'p_category': dish.category,
            'p_photo': path,
          },
        );
      } else if (dish.id.isEmpty) {
        await client.from('pos_menu').insert(data);
      } else {
        var update = client
            .from('pos_menu')
            .update({...data, 'available': dish.available})
            .eq('id', dish.id);
        update = old == null
            ? update.isFilter('photo_path', null)
            : update.eq('photo_path', old);
        final saved = await update.select('id').maybeSingle();
        if (saved == null) {
          throw const FormatException(
            'This photo changed on another device. Reopen the item.',
          );
        }
      }
    } catch (_) {
      if (photo != null && path != null) await _discard(path);
      rethrow;
    }
    if (old != null && old != path) await _discard(old);
  }

  @override
  Future<void> saveTable(DiningTable table, {bool archive = false}) async {
    final data = {'label': table.label, 'seats': table.seats};
    if (table.id.isEmpty) {
      await client.from('pos_tables').insert(data);
    } else {
      final saved = await client
          .from('pos_tables')
          .update({...data, 'archived': archive})
          .eq('id', table.id)
          .eq('revision', table.revision)
          .select('id')
          .maybeSingle();
      if (saved == null) {
        throw const FormatException('Table changed. Refresh and try again.');
      }
    }
  }

  @override
  Future<void> place(
    String id,
    DiningTable? table,
    List<Json> lines, {
    int taxBps = 0,
  }) async {
    // Send the displayed rate for comparison with the owner's current setting.
    final cart = [
      {...lines.first, 'tax_bps': taxBps},
      ...lines.skip(1),
    ];
    if (table != null) {
      await client.rpc(
        'pos_seat_order',
        params: {
          'p_id': id,
          'p_table': table.id,
          'p_revision': table.revision,
          'p_lines': cart,
        },
      );
      return;
    }
    await client.rpc(
      'pos_place',
      params: {'p_id': id, 'p_destination': 'Takeaway', 'p_lines': cart},
    );
  }

  @override
  Future<void> deleteDish(Dish dish) async {
    var query = client
        .from('pos_menu')
        .update({'archived': true})
        .eq('id', dish.id)
        .eq('archived', false)
        .eq('name', dish.name)
        .eq('cents', dish.cents)
        .eq('category', dish.category)
        .eq('available', dish.available);
    final path = dish.photoPath;
    query = path == null
        ? query.isFilter('photo_path', null)
        : query.eq('photo_path', path);
    if (await query.select('id').maybeSingle() == null) {
      throw const FormatException('Menu item changed. Refresh and try again.');
    }
    if (path != null) await _discard(path);
  }

  @override
  Future<void> deleteStock(Json item) async {
    final saved = await client
        .from('pos_stock')
        .update({'archived': true})
        .eq('id', item['id'])
        .eq('revision', item['revision'])
        .eq('archived', false)
        .select('id')
        .maybeSingle();
    if (saved == null) {
      throw const FormatException('Stock changed. Refresh and try again.');
    }
  }

  @override
  Future<void> saveStock(
    Json? item,
    Json values, {
    Uint8List? photo,
    bool removePhoto = false,
  }) async {
    final old = item?['photo_path'] as String?;
    String? path = removePhoto ? null : old;
    if (photo != null) {
      path = '${client.auth.currentUser!.id}/${uuid.v4()}.png';
      await photos.uploadBinary(
        path,
        photo,
        fileOptions: const FileOptions(contentType: 'image/png'),
      );
    }
    final data = {
      ...values,
      if (photo != null || removePhoto) 'photo_path': path,
    };
    try {
      await _saveStockValues(item, data);
    } catch (_) {
      if (photo != null && path != null) await _discard(path);
      rethrow;
    }
    if (old != null && old != path) await _discard(old);
  }

  Future<void> _saveStockValues(Json? item, Json values) async {
    final table = client.from('pos_stock');
    if (item == null) {
      await table.insert(values);
      return;
    }
    final result = await table
        .update(values)
        .eq('id', item['id'])
        .eq('revision', item['revision'])
        .select('id')
        .maybeSingle();
    if (result == null) {
      throw const FormatException(
        'Stock changed. Refresh and reopen this item.',
      );
    }
  }

  @override
  Future<void> changeOrder(
    Ticket order,
    String status, {
    List<Json>? lines,
  }) async {
    await client.rpc(
      'pos_change_order',
      params: {
        'p_id': order.id,
        'p_expected': order.lines,
        'p_lines': lines,
        'p_status': status,
      },
    );
  }
}

final restaurantProvider = Provider<Restaurant?>((ref) => null);
final overviewProvider = FutureProvider.autoDispose.family<Overview, String>((
  ref,
  email,
) {
  final store = ref.watch(restaurantProvider);
  if (store == null) throw StateError('No project');
  return store.load();
});

enum SyncState { connecting, live, offline, preview }

final floorSyncProvider = StreamProvider.autoDispose.family<SyncState, String>((
  ref,
  email,
) {
  final store = ref.watch(restaurantProvider);
  if (store is! SupabaseRestaurant) return Stream.value(SyncState.preview);
  final client = store.client;
  final owner = client.auth.currentUser!.id;
  final events = StreamController<SyncState>();
  final channel = client.channel('floor-$owner-${uuid.v4()}');
  Timer? debounce;
  void refresh() {
    if (events.isClosed) return;
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 180), () {
      if (!events.isClosed) ref.invalidate(overviewProvider(email));
    });
  }

  for (final relation in [
    'pos_orders',
    'pos_tables',
    'pos_menu',
    'pos_stock',
    'pos_expenses',
  ]) {
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: relation,
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'owner_id',
        value: owner,
      ),
      callback: (_) => refresh(),
    );
  }
  channel.subscribe((status, error) {
    if (events.isClosed) return;
    final connected = status == RealtimeSubscribeStatus.subscribed;
    events.add(connected ? SyncState.live : SyncState.offline);
    if (connected) refresh();
  });
  ref.onDispose(() {
    debounce?.cancel();
    events.close();
    client.removeChannel(channel);
  });
  return events.stream;
});
