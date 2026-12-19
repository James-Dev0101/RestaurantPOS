import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'brand.dart';
import 'bill_printer.dart';
import 'pos.dart';
import 'menu_photo.dart';
import 'reports.dart';
part 'inventory.dart';
part 'finance.dart';

typedef Submit = Future<void> Function();
typedef Content =
    Widget Function(
      StateSetter update,
      void Function(String label, Submit? save) action,
    );

Future<bool> editProfile(
  BuildContext context,
  Restaurant store,
  String email,
  int initialRate,
) {
  String rateText = taxPercent(initialRate);
  final original = store.profile;
  final changes = <String, dynamic>{};
  Widget field(String key, String label, IconData icon, {TextInputType? type}) {
    final value = original[key];
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: TextFormField(
        initialValue: value is String ? value : '',
        keyboardType: type,
        maxLines: type == TextInputType.streetAddress ? 2 : 1,
        decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
        onChanged: (text) => changes[key] = text.trim(),
      ),
    );
  }

  return _editor(context, 'Edit profile', (update, action) {
    action('Save profile', () async {
      final name = changes['restaurant_name'] ?? original['restaurant_name'];
      if (name is! String || name.trim().isEmpty) {
        throw const FormatException('Enter your restaurant name.');
      }
      if (!RegExp(r'^\d{1,3}(\.\d{1,2})?$').hasMatch(rateText) ||
          double.parse(rateText) > 100) {
        throw const FormatException(
          'Enter a tax rate from 0 to 100 with up to two decimal places.',
        );
      }
      final rate = (double.parse(rateText) * 100).round();
      if (rate != initialRate) changes['tax_bps'] = rate;
      if (changes.isNotEmpty) await store.saveProfile(changes);
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(email, style: const TextStyle(color: muted)),
        field('restaurant_name', 'Restaurant name', Icons.storefront_outlined),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: TextFormField(
            initialValue: rateText,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Tax rate',
              suffixText: '%',
              prefixIcon: Icon(Icons.percent),
              helperText: 'Added to new orders. Enter 0 to turn off. ',
              helperMaxLines: 2,
            ),
            onChanged: (v) => rateText = v.trim().replaceAll(',', '.'),
          ),
        ),
        field('owner_name', 'Owner name', Icons.person_outline),
        field(
          'restaurant_phone',
          'Restaurant phone',
          Icons.phone_outlined,
          type: TextInputType.phone,
        ),
        field(
          'restaurant_address',
          'Restaurant address',
          Icons.location_on_outlined,
          type: TextInputType.streetAddress,
        ),
      ],
    );
  });
}

Future<bool> confirmItemDeletion(
  BuildContext context, {
  required String type,
  required String name,
  required String details,
  required Submit remove,
}) => _editor(context, 'Delete $type?', (_, action) {
  action('Delete', remove);
  return Text(
    '“$name” will be removed from the list. $details\n\nPast orders and stock history will be kept.',
  );
}, destructive: true);

Future<bool> _editor(
  BuildContext context,
  String title,
  Content content, {
  bool destructive = false,
}) async {
  bool busy = false;
  String? error;
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => StatefulBuilder(
          builder: (context, update) {
            String label = 'Save';
            Submit? save;
            final body = content(update, (text, fn) {
              label = text;
              save = fn;
            });
            Future<void> submit() async {
              if (busy || save == null) return;
              update(() {
                busy = true;
                error = null;
              });
              try {
                await save!();
                if (context.mounted) Navigator.pop(context, true);
              } catch (e) {
                if (!context.mounted) return;
                update(() {
                  busy = false;
                  error = switch (e) {
                    FormatException() => e.message,
                    PostgrestException(message: 'Item on open order') =>
                      'Finish the open orders using this item before deleting it.',
                    PostgrestException(message: 'Item deleted') =>
                      'This item was already deleted. Refresh the list.',
                    PostgrestException(code: '23505') =>
                      'This name is already in use.',
                    PostgrestException(message: 'Stock unavailable') =>
                      'Inventory changed. Close this form and choose the stock item again.',
                    PostgrestException(message: 'Table unavailable') =>
                      'Table changed or is already occupied. Close and refresh.',
                    PostgrestException(message: 'Tax changed') =>
                      'Tax rate changed. Refresh and reopen the order.',
                    PostgrestException(message: 'Menu changed') =>
                      'Menu changed. Close and refresh before ordering.',
                    PostgrestException(message: 'Order changed') =>
                      'Items changed on another device. Refresh and reopen this order.',
                    PostgrestException(message: 'Order unavailable') =>
                      'Order already closed or unavailable. Refresh orders.',
                    _ =>
                      'Could not confirm the change. Check your connection and refresh.',
                  };
                });
              }
            }

            return PopScope(
              canPop: !busy,
              child: AlertDialog(
                backgroundColor: Colors.white,
                surfaceTintColor: Colors.transparent,
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 20,
                ),
                scrollable: true,
                title: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                content: SizedBox(
                  width: 440,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IgnorePointer(ignoring: busy, child: body),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            error!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: busy ? null : () => Navigator.pop(context),
                    child: Text(destructive ? 'Cancel' : 'Back'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: destructive
                          ? const Color(0xffb42318)
                          : null,
                      minimumSize: const Size(96, 46),
                    ),
                    onPressed: busy || save == null ? null : submit,
                    child: Text(
                      busy ? (destructive ? 'Deleting…' : 'Saving…') : label,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ) ??
      false;
}

String _stockSummary(Json item) =>
    "${_amount(item['quantity'])} ${item['unit']} in stock · ${money(item['cost'])} per unit";

Future<Json?> _pickStock(BuildContext context, List<Json> stock) {
  var search = '';
  return showModalBottomSheet<Json>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .85,
        child: StatefulBuilder(
          builder: (context, refresh) {
            final items = stock
                .where(
                  (s) => s['name'].toString().toLowerCase().contains(search),
                )
                .toList();
            return Column(
              children: [
                ListTile(
                  title: const Text('Choose from inventory', style: panelTitle),
                  trailing: CloseButton(
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'Search inventory',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) =>
                        refresh(() => search = v.trim().toLowerCase()),
                  ),
                ),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            stock.isEmpty
                                ? 'Add stock in Inventory first.'
                                : 'No matching stock items.',
                          ),
                        )
                      : ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final linked = item['dish_id'] != null;
                            return ListTile(
                              enabled: !linked,
                              title: Text(item['name']),
                              subtitle: Text(
                                linked
                                    ? 'Already linked to a menu item'
                                    : _stockSummary(item),
                              ),
                              trailing: Icon(
                                linked ? Icons.link : Icons.chevron_right,
                              ),
                              onTap: () => Navigator.pop(context, item),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

Future<bool> editDish(
  BuildContext context,
  Restaurant store,
  Overview data, [
  Dish? dish,
]) {
  Json? selected;
  final nameKey = GlobalKey<FormFieldState<String>>();
  final draft = PhotoDraft();
  final choices = <String, String>{};
  for (final value in [
    ...categories(data.menu).where(
      (category) => !const {
        'starters',
        'rice',
        'desserts',
        'uncategorized',
      }.contains(category.trim().toLowerCase()),
    ),
    'Main dishes',
    'Noodles',
    'Soups',
    'Salads',
    'Snacks',
    'Drinks',
    'Sides',
  ]) {
    choices.putIfAbsent(value.toLowerCase(), () => value);
  }
  final selectedCategories = <String, String>{
    for (final c in dish?.categoryNames ?? <String>[]) c.toLowerCase(): c,
  };
  choices.addAll(selectedCategories);
  String name = dish?.name ?? '',
      price = dish == null ? '' : dish.cents.toString();
  bool available = dish?.available ?? true;
  return _editor(context, dish == null ? 'Add menu item' : 'Edit menu item', (
    update,
    action,
  ) {
    action('Save item', () async {
      if (name.trim().isEmpty) {
        throw const FormatException('Enter an item name.');
      }
      if (!RegExp(r'^\d{1,9}$').hasMatch(price.trim())) {
        throw const FormatException('Enter a whole amount in MMK.');
      }
      final amount = int.parse(price.trim());
      if (amount == 0) throw const FormatException('Enter a positive price.');
      if (draft.picking) {
        throw const FormatException('Wait for the photo to finish loading.');
      }
      if (selectedCategories.isEmpty) {
        throw const FormatException('Choose at least one category.');
      }
      final group = Dish.encodeCategories(selectedCategories.values);
      if (group.length > 4096) {
        throw const FormatException('Too many categories selected.');
      }
      await store.save(
        Dish(
          dish?.id ?? '',
          name.trim(),
          amount,
          available,
          group,
          dish?.photoPath ?? selected?['photo_path'] as String?,
        ),
        photo: draft.bytes,
        stockItem: selected,
        removePhoto: draft.removed,
      );
    });
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dish == null) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.inventory_2_outlined),
              label: Text(
                selected == null
                    ? 'Choose from inventory'
                    : 'Change stock item',
              ),
              onPressed: () async {
                FocusManager.instance.primaryFocus?.unfocus();
                final item = await _pickStock(context, data.stock);
                final field = nameKey.currentState;
                if (item == null || field == null || !field.mounted) return;
                update(() {
                  selected = item;
                  draft.removed = false;
                  name = item['name'];
                  field.didChange(name);
                });
              },
            ),
          ),
          if (selected != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(selected!['name']),
              subtitle: Text(
                '${_stockSummary(selected!)}\nEach ordered item deducts 1 stock unit. Cancelling restores it.',
              ),
              trailing: IconButton(
                tooltip: 'Remove inventory link',
                icon: const Icon(Icons.link_off),
                onPressed: () => update(() => selected = null),
              ),
            ),
          const SizedBox(height: 12),
        ],
        PhotoField(
          draft,
          dish?.photoPath ?? selected?['photo_path'] as String?,
        ),
        TextFormField(
          key: nameKey,
          initialValue: name,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Item name'),
          onChanged: (s) => name = s,
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xfff6f7fc),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: lavender),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.category_outlined, size: 20, color: blue),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Categories',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    '${selectedCategories.length} selected',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in choices.entries)
                    FilterChip(
                      label: Text(entry.value),
                      selected: selectedCategories.containsKey(entry.key),
                      selectedColor: lavender,
                      checkmarkColor: blue,
                      backgroundColor: Colors.white,
                      showCheckmark: true,
                      onSelected: (selected) => update(() {
                        if (selected) {
                          selectedCategories[entry.key] = entry.value;
                        } else {
                          selectedCategories.remove(entry.key);
                        }
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add custom category'),
            onPressed: () async {
              final form = GlobalKey<FormState>();
              var draftName = '';
              final value = await showDialog<String>(
                context: context,
                builder: (dialogContext) {
                  void add() {
                    if (form.currentState!.validate()) {
                      Navigator.pop(dialogContext, draftName.trim());
                    }
                  }

                  return AlertDialog(
                    title: const Text('Add custom category'),
                    content: Form(
                      key: form,
                      child: TextFormField(
                        autofocus: true,
                        initialValue: draftName,
                        maxLength: 40,
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(
                          labelText: 'Category name',
                        ),
                        onChanged: (value) => draftName = value,
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter a category name.'
                            : null,
                        onFieldSubmitted: (_) => add(),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(onPressed: add, child: const Text('Add')),
                    ],
                  );
                },
              );
              if (value == null || nameKey.currentState == null) return;
              update(() {
                final label = choices[value.toLowerCase()] ?? value;
                choices[value.toLowerCase()] = label;
                selectedCategories[value.toLowerCase()] = label;
              });
            },
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: price,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Price (MMK)',
            prefixText: 'MMK ',
          ),
          onChanged: (s) => price = s,
        ),
        if (dish != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Available to order'),
            value: available,
            onChanged: (v) => update(() => available = v),
          ),
      ],
    );
  });
}

Future<bool> newOrder(
  BuildContext context,
  Restaurant store,
  Overview data, {
  DiningTable? selected,
  Ticket? editing,
}) => _editor(
  context,
  editing == null ? 'New order' : 'Edit order #${editing.number}',
  _cart(store, data, selected, editing),
);

Content _cart(
  Restaurant store,
  Overview data,
  DiningTable? selected,
  Ticket? editing,
) {
  final options = data.menu.where((d) => d.available).toList();
  final cart = <Dish, int>{};
  final limits = <Dish, int>{};
  if (editing != null) {
    for (final line in editing.lines) {
      final dish =
          options
              .where((d) => d.name == line['name'] && d.cents == line['cents'])
              .firstOrNull ??
          Dish('', line['name'], line['cents'], false, 'Previous items');
      if (!dish.available) {
        options.add(dish);
        limits[dish] = line['qty'];
      }
      cart[dish] = line['qty'];
    }
    options.sort(
      (a, b) =>
          (cart.containsKey(a) ? 0 : 1).compareTo(cart.containsKey(b) ? 0 : 1),
    );
  }
  final id = uuid.v4();
  String search = '';
  String? group;
  DiningTable? table = selected;
  final free = data.tables.where((t) => data.status(t) == 'Available');
  bool dineIn = true;
  return (update, action) {
    final rate = editing?.taxBps ?? data.taxBps;
    final subtotal = cart.entries.fold<int>(
      0,
      (sum, e) => sum + e.key.cents * e.value,
    );
    action(
      editing == null ? 'Place order' : 'Save changes',
      subtotal == 0 || (editing == null && dineIn && table == null)
          ? null
          : () async {
              final lines = [
                for (final e in cart.entries)
                  {...e.key.line(e.value), if (!e.key.available) 'id': null},
              ];
              if (editing != null) {
                await store.changeOrder(editing, 'open', lines: lines);
              } else {
                await store.place(
                  id,
                  dineIn ? table : null,
                  lines,
                  taxBps: rate,
                );
              }
            },
    );
    final menu = options.where(
      (d) =>
          (group == null || d.categoryNames.contains(group)) &&
          d.name.toLowerCase().contains(search.toLowerCase()),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (editing != null)
          Text(
            editing.destination,
            style: const TextStyle(fontWeight: FontWeight.bold),
          )
        else
          Wrap(
            spacing: 8,
            children: [
              for (final v in [true, false])
                ChoiceChip(
                  label: Text(v ? 'Dine in' : 'Takeaway'),
                  selected: dineIn == v,
                  onSelected: (_) => update(() => dineIn = v),
                ),
            ],
          ),
        if (editing == null && dineIn)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: free.isEmpty
                ? Text(
                    data.tables.isEmpty
                        ? 'Add a table in Tables to take dine-in orders.'
                        : 'No available tables. Close an order first.',
                  )
                : DropdownButtonFormField<DiningTable>(
                    initialValue: table,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Available table',
                    ),
                    items: [
                      for (final t in free)
                        DropdownMenuItem(
                          value: t,
                          child: Text(
                            'Table ${t.label} · ${t.seats} seats',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (t) => update(() => table = t),
                  ),
          ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            hintText: 'Search menu',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (s) => update(() => search = s),
        ),
        CategoryBar(
          categories(options),
          group,
          (value) => update(() => group = value),
        ),
        if (menu.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('No matching items'),
          ),
        for (final d in menu)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                DishImage(
                  d.photoPath ??
                      data.stock
                          .where((s) => s['dish_id'] == d.id)
                          .map((s) => s['photo_path'])
                          .whereType<String>()
                          .firstOrNull,
                  size: 36,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        money(d.cents),
                        style: const TextStyle(color: muted),
                      ),
                    ],
                  ),
                ),
                if (cart.containsKey(d)) ...[
                  IconButton(
                    tooltip: 'Remove ${d.name}',
                    onPressed: () => update(() {
                      if (cart[d] == 1) {
                        cart.remove(d);
                      } else {
                        cart[d] = cart[d]! - 1;
                      }
                    }),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text('${cart[d]}'),
                ],
                IconButton(
                  tooltip: 'Add ${d.name}',
                  onPressed:
                      cart[d] == (limits[d] ?? 99) ||
                          (!cart.containsKey(d) && cart.length >= 100)
                      ? null
                      : () => update(() => cart[d] = (cart[d] ?? 0) + 1),
                  icon: const Icon(Icons.add_circle, color: blue),
                ),
              ],
            ),
          ),
        const Divider(),
        if (editing != null && cart.isEmpty)
          const Text('Add an item or cancel the order from its details.'),
        Text('${cart.values.fold<int>(0, (a, b) => a + b)} items'),
        _bill(subtotal, rate),
      ],
    );
  };
}

Widget _bill(int subtotal, int rate) {
  final tax = orderTax(subtotal, rate);
  Widget row(String label, int amount, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: DefaultTextStyle.merge(
      style: bold
          ? const TextStyle(fontWeight: FontWeight.bold, fontSize: 19)
          : const TextStyle(color: muted),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        children: [Text(label), Text(money(amount))],
      ),
    ),
  );
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (rate > 0) ...[
        row('Subtotal', subtotal),
        row('Tax (${taxPercent(rate)}%)', tax),
      ],
      row('Total', subtotal + tax, bold: true),
    ],
  );
}

Future<bool> viewTicket(
  BuildContext context,
  Restaurant store,
  Ticket order,
  Overview data,
) {
  Content? editor;
  bool cancel = false;
  return _editor(context, 'Order #${order.number}', (update, action) {
    if (editor != null) return editor!(update, action);
    if (order.status == 'open') {
      action(
        cancel ? 'Confirm cancellation' : 'Confirm cash received',
        () => store.changeOrder(order, cancel ? 'cancelled' : 'paid'),
      );
    } else {
      action('Done', () async {});
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${order.destination}  ·  ${order.status}'),
        const Divider(height: 28),
        for (final line in order.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(child: Text("${line['qty']} × ${line['name']}")),
                Text(money(line['cents'] * line['qty'])),
              ],
            ),
          ),
        const Divider(),
        _bill(order.subtotal, order.taxBps),
        if (!cancel && order.status != 'cancelled')
          PrintBillButton(store, order),
        if (order.status == 'open') ...[
          if (!cancel)
            OutlinedButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit order'),
              onPressed: () =>
                  update(() => editor = _cart(store, data, null, order)),
            ),
          const SizedBox(height: 12),
          Text(
            cancel
                ? 'This will permanently cancel the order.'
                : 'Confirm only after collecting the full amount in cash.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => update(() => cancel = !cancel),
              child: Text(
                cancel ? 'Keep order' : 'Cancel order',
                style: const TextStyle(color: Colors.red),
              ),
            ),
          ),
        ],
      ],
    );
  });
}

Future<bool> tableEditor(
  BuildContext context,
  Restaurant store, [
  DiningTable? table,
]) {
  String label = table?.label ?? '', seats = (table?.seats ?? 4).toString();
  bool archive = false;
  return _editor(context, table == null ? 'Add table' : 'Edit table', (
    update,
    action,
  ) {
    action(archive ? 'Confirm removal' : 'Save table', () async {
      if (archive) {
        await store.saveTable(table!, archive: true);
        return;
      }
      final count = int.tryParse(seats);
      if (label.trim().isEmpty) {
        throw const FormatException('Enter a table number or label.');
      }
      if (count == null || count < 1 || count > 99) {
        throw const FormatException('Enter 1 to 99 seats.');
      }
      await store.saveTable(
        table?.change(name: label.trim(), capacity: count) ??
            DiningTable('', label.trim(), count),
      );
    });
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!archive) ...[
          TextFormField(
            initialValue: label,
            maxLength: 30,
            decoration: const InputDecoration(
              labelText: 'Number or label',
              hintText: '1 or Patio 1',
            ),
            onChanged: (s) => label = s,
          ),
          TextFormField(
            initialValue: seats,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Seats'),
            onChanged: (s) => seats = s,
          ),
        ] else
          const Text(
            'Remove this table from service? Past orders will remain in your history.',
          ),
        if (table != null)
          TextButton(
            onPressed: () => update(() => archive = !archive),
            child: Text(
              archive ? 'Keep table' : 'Remove table',
              style: const TextStyle(color: Colors.red),
            ),
          ),
      ],
    );
  });
}
