part of 'pos_dialogs.dart';

String _amount(num value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

num _quantity(String input) {
  final value = num.tryParse(input.trim());
  if (value == null ||
      !value.isFinite ||
      value < 0 ||
      value > 999999999 ||
      value != num.parse(value.toStringAsFixed(3))) {
    throw const FormatException(
      'Enter a nonnegative amount with up to 3 decimal places.',
    );
  }
  return value;
}

int _stockAmount(Json item) {
  final quantity = item['quantity'] as num;
  if (quantity <= 0) return 0;
  // Use thousandths to match inventory precision and round once per row.
  return (((quantity * 1000).round() * (item['cost'] as int)) + 500) ~/ 1000;
}

Future<bool> stockEditor(BuildContext context, Restaurant store, [Json? item]) {
  final draft = PhotoDraft();
  String name = item?['name'] ?? '';
  String unitText = item?['unit'] ?? 'pcs';
  final originalCount = _amount(item?['quantity'] ?? 0);
  String quantity = originalCount;
  String minimum = '${item?['minimum'] ?? 0}', cost = '${item?['cost'] ?? 0}';
  Widget field(
    String label,
    String value,
    ValueChanged<String> change, {
    bool numeric = true,
    int? limit,
    String? suffix,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      key: ValueKey(label),
      maxLength: limit,
      initialValue: value,
      onChanged: change,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        counterText: '',
      ),
    ),
  );
  return _editor(context, item == null ? 'Add stock item' : 'Edit stock item', (
    update,
    action,
  ) {
    final unit = unitText.trim();
    final unitLabel = unit.isEmpty
        ? 'unit'
        : unit == 'pcs'
        ? 'piece'
        : unit;
    action('Save item', () async {
      if (draft.picking) {
        throw const FormatException('Wait for the photo to finish loading.');
      }
      if (name.trim().isEmpty ||
          name.trim().length > 80 ||
          unit.isEmpty ||
          unit.length > 15) {
        throw const FormatException(
          'Enter a name (1–80 characters) and unit (1–15 characters).',
        );
      }
      if (num.tryParse(unit) != null) {
        throw const FormatException(
          'Enter the count in Total units and a unit name such as cans or kg.',
        );
      }
      final price = int.tryParse(cost);
      if (price == null || price < 0 || price > 2147483647) {
        throw const FormatException('Enter a whole MMK unit cost.');
      }
      await store.saveStock(
        item,
        {
          'name': name.trim(),
          'unit': unit,
          if (item == null || quantity != originalCount)
            'quantity': _quantity(quantity),
          if (item != null && quantity != originalCount)
            'reason': 'Stock count',
          if (item == null) 'per_serving': 1,
          'minimum': _quantity(minimum),
          'cost': price,
        },
        photo: draft.bytes,
        removePhoto: draft.removed,
      );
    });
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PhotoField(draft, item?['photo_path']),
        const SizedBox(height: 12),
        field('Item name', name, (v) => name = v, numeric: false),
        field('Total units', quantity, (v) => quantity = v),
        field(
          'Unit name (e.g. cans, kg)',
          unitText,
          (value) => update(() => unitText = value),
          numeric: false,
          limit: 15,
        ),
        field('Cost for 1 $unitLabel (MMK)', cost, (v) => cost = v),
        field('Low stock limit', minimum, (v) => minimum = v, suffix: unit),
        const Text(
          'Total units is the current stock count. The dashboard alerts you at or below the limit.',
          style: TextStyle(color: muted),
        ),
      ],
    );
  });
}

class LowStockAlert extends StatelessWidget {
  const LowStockAlert(this.data, {required this.onTap, super.key});

  final Overview data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final items = data.lowStockItems.toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final empty = items.where((item) => item['quantity'] <= 0).toList();
    final ordered = [...empty, ...items.where((item) => item['quantity'] > 0)];
    final color = empty.isEmpty
        ? const Color(0xff914000)
        : const Color(0xffac241b);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: empty.isEmpty
            ? const Color(0xfffff5e5)
            : const Color(0xffffefed),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: color.withValues(alpha: .25)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Low stock · ${items.length}',
                        style: panelTitle.copyWith(color: color),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: color),
                  ],
                ),
                for (final item in ordered.take(3))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      children: [
                        Text(
                          item['name'],
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          item['quantity'] <= 0
                              ? 'Out of stock'
                              : "${_amount(item['quantity'])} ${item['unit']} left · Min ${_amount(item['minimum'])} ${item['unit']}",
                          style: TextStyle(color: color),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  items.length > 3
                      ? 'View all ${items.length} items'
                      : 'Review inventory',
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Inventory extends StatefulWidget {
  const Inventory(
    this.data,
    this.store,
    this.edit, {
    this.lowStock = false,
    super.key,
  });
  final bool lowStock;
  final Overview data;
  final Restaurant store;
  final void Function(Future<bool>) edit;
  @override
  State<Inventory> createState() => _InventoryState();
}

class _InventoryState extends State<Inventory> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String query = '';
  late String filter = widget.lowStock ? 'Low stock' : 'All';
  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final items = data.stock;
    final value = items.fold<int>(
      0,
      (total, item) => total + _stockAmount(item),
    );
    final shown = data.stock.where(
      (s) =>
          ['name', 'category', 'supplier', 'storage_location'].any(
            (key) => (s[key] as String? ?? '').toLowerCase().contains(query),
          ) &&
          (filter != 'Low stock' || s['quantity'] <= s['minimum']),
    );
    final lowCount = data.lowCount;
    final stockValue = _metric(
      'Stock value',
      money(value),
      Icons.account_balance_wallet_outlined,
      blue,
    );
    final counts = [
      _metric(
        'Total items',
        '${items.length}',
        Icons.inventory_2_outlined,
        teal,
      ),
      _metric(
        'Low stock',
        '$lowCount',
        Icons.warning_amber_rounded,
        const Color(0xffaf5106),
      ),
    ];
    final tabs = Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final label in ['All', 'Low stock'])
          ChoiceChip(
            showCheckmark: false,
            label: Text(label == 'Low stock' ? 'Low stock ($lowCount)' : label),
            selected: filter == label,
            selectedColor: lavender,
            backgroundColor: Colors.white,
            side: BorderSide(
              color: filter == label
                  ? Colors.transparent
                  : const Color(0xffe1e5ef),
            ),
            labelStyle: TextStyle(
              fontWeight: FontWeight.w600,
              color: filter == label ? blue : muted,
            ),
            onSelected: (_) => setState(() => filter = label),
          ),
      ],
    );
    final search = TextField(
      controller: _search,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search_rounded),
        hintText: 'Search inventory',
        isDense: true,
        suffixIcon: query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  _search.clear();
                  setState(() => query = '');
                },
              ),
      ),
      onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 580;
            return Column(
              children: [
                if (narrow) ...[stockValue, const SizedBox(height: 10)],
                Row(
                  children: [
                    if (!narrow) ...[
                      Expanded(child: stockValue),
                      const SizedBox(width: 12),
                    ],
                    Expanded(child: counts.first),
                    const SizedBox(width: 12),
                    Expanded(child: counts.last),
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        Panel(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide =
                  box.maxWidth >= 720 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 16;
              final showSearch = items.isNotEmpty;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (wide && showSearch)
                    Row(
                      children: [
                        Expanded(child: tabs),
                        SizedBox(width: 300, child: search),
                      ],
                    )
                  else ...[
                    tabs,
                    if (showSearch) ...[const SizedBox(height: 12), search],
                  ],
                  const SizedBox(height: 16),
                  if (items.isEmpty)
                    _empty(
                      Icons.inventory_2_outlined,
                      'Use Add stock item to track your first ingredient or supply.',
                    )
                  else if (shown.isEmpty)
                    _empty(
                      Icons.search_off,
                      query.isEmpty
                          ? 'No low stock items'
                          : 'No matching items',
                    )
                  else ...[
                    if (wide)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xfff5f7fc),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: DefaultTextStyle.merge(
                          style: const TextStyle(
                            color: muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                          child: _columns(
                            const Text('Item'),
                            const Text('Low stock limit'),
                            const Text('Unit cost'),
                            const Text('Total amount'),
                            const Text('Actions'),
                          ),
                        ),
                      ),
                    for (final s in shown) itemRow(s, wide),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _metric(String label, String value, IconData icon, Color color) {
    final primary = color == blue;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: primary ? blue : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: primary ? blue : const Color(0xffe6e9f1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: primary ? Colors.white : color, size: 20),
              const SizedBox(width: 7),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    style: TextStyle(
                      color: primary ? Colors.white : muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: primary ? Colors.white : ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(IconData icon, String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36),
    child: Column(
      children: [
        Icon(icon, size: 36, color: muted),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted),
        ),
      ],
    ),
  );

  Widget _columns(
    Widget name,
    Widget limit,
    Widget cost,
    Widget amount,
    Widget actions,
  ) => Row(
    children: [
      const SizedBox(width: 10),
      Expanded(flex: 4, child: name),
      Expanded(flex: 3, child: limit),
      Expanded(flex: 3, child: cost),
      Expanded(flex: 3, child: amount),
      SizedBox(width: 104, child: Center(child: actions)),
    ],
  );

  Widget itemRow(Json s, bool wide) {
    final low = s['quantity'] <= s['minimum'];
    final empty = s['quantity'] <= 0;
    final color = empty
        ? const Color(0xffb42318)
        : low
        ? const Color(0xffa64b05)
        : teal;
    final dish = widget.data.menu
        .where((d) => d.id == s['dish_id'])
        .firstOrNull;
    final suffix = wide ? '' : " ${s['unit']}";
    final details = [
      "${_amount(s['quantity'])} ${s['unit']}",
      s['category'],
      s['storage_location'],
      if (s['supplier'] != null) "Supplier · ${s['supplier']}",
      if (dish != null)
        '${dish.name} · ${_amount(s['per_serving'])} ${s['unit']} per serving',
    ].whereType<String>().join('  •  ');
    final title = Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: '${s['name']} photo',
            image: true,
            child: DishImage(
              s['photo_path'] as String?,
              size: wide ? 48 : 44,
              placeholder: Icons.inventory_2_outlined,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s['name'],
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                if (details.isNotEmpty)
                  Text(
                    details,
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    final status = Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text(
        empty
            ? 'Out of stock'
            : low
            ? 'Low stock'
            : 'In stock',
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final amount = Text(
      money(_stockAmount(s)),
      style: const TextStyle(fontWeight: FontWeight.bold),
    );
    final limit = "${_amount(s['minimum'])}$suffix";
    final price = money(s['cost']);
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Edit stock item',
          icon: const Icon(Icons.edit_outlined, color: muted, size: 20),
          onPressed: () => widget.edit(stockEditor(context, widget.store, s)),
        ),
        IconButton(
          tooltip: 'Delete stock item',
          icon: const Icon(
            Icons.delete_outline_rounded,
            color: Color(0xffb42318),
          ),
          onPressed: () => widget.edit(
            confirmItemDeletion(
              context,
              type: 'stock item',
              name: s['name'],
              details: dish == null
                  ? 'Its value of ${money(_stockAmount(s))} will be excluded from inventory totals.'
                  : '“${dish.name}” will stay on the menu and sales will stop deducting this stock.',
              remove: () => widget.store.deleteStock(s),
            ),
          ),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xffedf0f6))),
      ),
      child: wide
          ? _columns(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, const SizedBox(height: 5), status],
              ),
              Text(limit),
              Text(price),
              amount,
              actions,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: title),
                    actions,
                  ],
                ),
                Align(alignment: Alignment.centerLeft, child: status),
                const SizedBox(height: 10),
                Text(
                  'Low stock limit: $limit',
                  style: const TextStyle(color: muted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Unit cost', style: TextStyle(color: muted)),
                        Text(price),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Total amount',
                          style: TextStyle(color: muted),
                        ),
                        amount,
                      ],
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
