import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'brand.dart';
import 'pos.dart';
import 'reports.dart';

typedef HistoryQuery = ({
  String email,
  DateTime month,
  DateTime? day,
  DateTime? rangeStart,
  DateTime? rangeEnd,
  String status,
  String search,
  int page,
});

final historyProvider = FutureProvider.autoDispose.family<Json, HistoryQuery>((
  ref,
  q,
) async {
  final store = ref.watch(restaurantProvider);
  final snapshot = ref.watch(
    overviewProvider(q.email).select((state) => state.value),
  );
  final next = DateTime(q.month.year, q.month.month + 1);
  final start = q.rangeStart ?? q.day ?? q.month;
  final end =
      q.rangeEnd ??
      (q.day == null ? next : DateTime(start.year, start.month, start.day + 1));
  final totalStart = start;
  final totalEnd = end;
  if (store is SupabaseRestaurant) {
    return await store.client.rpc(
          'pos_order_history',
          params: {
            'p_month': totalStart.toUtc().toIso8601String(),
            'p_next': totalEnd.toUtc().toIso8601String(),
            'p_start': start.toUtc().toIso8601String(),
            'p_end': end.toUtc().toIso8601String(),
            'p_status': q.status,
            'p_search': q.search,
            'p_page': q.page,
          },
        )
        as Json;
  }
  final orders = snapshot?.orders ?? <Ticket>[];
  bool inMonth(DateTime d) => !d.isBefore(totalStart) && d.isBefore(totalEnd);
  final placed = orders.where((o) => inMonth(o.created));
  final matches = placed.where(
    (o) =>
        !o.created.isBefore(start) &&
        o.created.isBefore(end) &&
        (q.status.isEmpty || o.status == q.status) &&
        _matches(o, q.search),
  );
  return {
    'orders': placed.length,
    'amount': _total(placed.where((o) => o.status != 'cancelled')),
    'unpaid': _total(placed.where((o) => o.status == 'open')),
    'cancelled': _total(placed.where((o) => o.status == 'cancelled')),
    'paid': _total(
      orders.where((o) => o.status == 'paid' && inMonth(o.closed!)),
    ),
    'count': matches.length,
    'subtotal': _total(matches),
    'tickets': matches.skip(q.page * 25).take(25).toList(),
  };
});

bool _matches(Ticket o, String search) =>
    ('#${o.number} ${o.destination} ${o.lines.map((l) => l['name']).join(' ')}')
        .toLowerCase()
        .contains(search);
int _total(Iterable<Ticket> rows) =>
    rows.fold<int>(0, (sum, o) => sum + o.total);

class OrderHistory extends ConsumerStatefulWidget {
  const OrderHistory(
    this.email,
    this.data,
    this.initialFilter,
    this.tickets, {
    super.key,
  });
  final String email;
  final Overview data;
  final int initialFilter;
  final Widget Function(Iterable<Ticket>) tickets;
  @override
  ConsumerState<OrderHistory> createState() => _OrderHistoryState();
}

class _OrderHistoryState extends ConsumerState<OrderHistory> {
  DateTime? selectedMonth, day;
  DateTimeRange? range;
  late int quick = widget.initialFilter;
  String status = '', search = '';
  int page = 0;
  Timer? debounce;
  DateTime get month =>
      selectedMonth ??
      DateTime(widget.data.today.year, widget.data.today.month);
  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  void changeMonth(DateTime? value, {DateTime? date}) {
    setState(() {
      selectedMonth = value == null ? null : DateTime(value.year, value.month);
      day = date;
      range = null;
      quick = 0;
      page = 0;
    });
  }

  Future<void> pickDate() async {
    final today = widget.data.today;
    final picked = await showDatePicker(
      context: context,
      initialDate: day ?? (DateUtils.isSameMonth(month, today) ? today : month),
      firstDate: DateTime(2000),
      lastDate: today,
      helpText: 'Orders placed on',
    );
    if (mounted && picked != null) changeMonth(picked, date: picked);
  }

  Future<void> pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: widget.data.today,
      initialDateRange: range,
      helpText: 'Orders placed from date to date',
      saveText: 'Show orders',
    );
    if (!mounted || picked == null) return;
    setState(() {
      range = picked;
      day = null;
      quick = 0;
      page = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = MaterialLocalizations.of(context);
    final current = DateUtils.isSameMonth(month, widget.data.today);
    final key = (
      email: widget.email,
      month: month,
      day: day,
      rangeStart: range?.start,
      rangeEnd: range == null
          ? null
          : DateTime(range!.end.year, range!.end.month, range!.end.day + 1),
      status: status,
      search: search,
      page: page,
    );
    final state = ref.watch(historyProvider(key));
    final result = state.value;
    final shortcuts = quick == 1 ? widget.data.open : widget.data.paid(0);
    final local = shortcuts.where((o) => _matches(o, search));
    final rows = quick != 0
        ? local.skip(25 * page).take(25)
        : (result?['tickets'] as List? ?? []).map<Ticket>(
            (o) => o is Ticket ? o : Ticket.from(o),
          );
    final count = quick != 0 ? local.length : (result?['count'] as int? ?? 0);
    final subtotal = quick != 0
        ? _total(local)
        : (result?['subtotal'] as int? ?? 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous month',
                    onPressed: month.isAfter(DateTime(2000))
                        ? () =>
                              changeMonth(DateTime(month.year, month.month - 1))
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      range == null
                          ? loc.formatMonthYear(month)
                          : 'Selected period',
                      textAlign: TextAlign.center,
                      style: panelTitle,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next month',
                    onPressed: current
                        ? null
                        : () => changeMonth(
                            DateTime(month.year, month.month + 1),
                          ),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              if (state.isLoading) const LinearProgressIndicator(minHeight: 2),
              if (state.hasError)
                TextButton.icon(
                  onPressed: () => ref.invalidate(historyProvider(key)),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Could not refresh orders. Retry'),
                ),
              if (result != null) ...[
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, box) {
                    final cols = box.maxWidth > 760
                        ? 4
                        : box.maxWidth > 380
                        ? 2
                        : 1;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final entry in [
                          ('All orders (${result['orders']})', 'amount', blue),
                          ('Paid sales', 'paid', teal),
                          ('Open', 'unpaid', const Color(0xff965207)),
                          ('Cancelled', 'cancelled', muted),
                        ])
                          Container(
                            width: (box.maxWidth - 10 * (cols - 1)) / cols,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: entry.$3.withValues(alpha: .075),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.$1,
                                  style: TextStyle(
                                    color: entry.$3,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    money(result[entry.$2]),
                                    style: panelTitle,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  'All orders amount excludes cancellations. Cancelled amounts are shown separately. Paid sales use the payment date.',
                  style: const TextStyle(color: muted, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: pickRange,
              icon: const Icon(Icons.date_range_outlined),
              label: Text(
                range == null
                    ? 'From date – To date'
                    : '${loc.formatShortDate(range!.start)} – ${loc.formatShortDate(range!.end)}',
              ),
            ),
            OutlinedButton.icon(
              onPressed: pickDate,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                day == null ? 'Choose date' : loc.formatMediumDate(day!),
              ),
            ),
            TextButton(
              onPressed: () =>
                  changeMonth(widget.data.today, date: widget.data.today),
              child: const Text('Today'),
            ),
            TextButton(
              onPressed: () => changeMonth(month),
              child: const Text('Whole month'),
            ),
            if (!current)
              TextButton(
                onPressed: () => changeMonth(null),
                child: const Text('This month'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          decoration: const InputDecoration(
            filled: true,
            fillColor: Colors.white,
            prefixIcon: Icon(Icons.search),
            hintText: 'Search order, table or item',
          ),
          onChanged: (s) {
            debounce?.cancel();
            debounce = Timer(
              const Duration(milliseconds: 280),
              () => setState(() {
                search = s.trim().toLowerCase();
                page = 0;
              }),
            );
          },
        ),
        const SizedBox(height: 10),
        if (quick != 0)
          Wrap(
            children: [
              InputChip(
                label: Text(quick == 1 ? 'All open orders' : 'Paid today'),
                onDeleted: () => changeMonth(null),
              ),
            ],
          )
        else
          Wrap(
            spacing: 8,
            children: [
              for (final s in ['All', 'Open', 'Paid', 'Cancelled'])
                ChoiceChip(
                  label: Text(s),
                  selected: status == (s == 'All' ? '' : s.toLowerCase()),
                  onSelected: (_) => setState(() {
                    status = s == 'All' ? '' : s.toLowerCase();
                    page = 0;
                  }),
                ),
            ],
          ),
        if (result != null || quick != 0) ...[
          const SizedBox(height: 12),
          Text(
            '$count matching orders · ${money(subtotal)}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Panel(child: widget.tickets(rows)),
          if (count > 25 || page > 0)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: page == 0 ? null : () => setState(() => page--),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('Page ${page + 1}'),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: (page + 1) * 25 >= count
                      ? null
                      : () => setState(() => page++),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
