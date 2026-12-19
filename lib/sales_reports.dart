import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'brand.dart';
import 'pos.dart';
import 'reports.dart';

typedef _Range = ({String email, DateTime start, DateTime end});

int _days(_Range range) {
  DateTime utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);
  return utc(range.end).difference(utc(range.start)).inDays;
}

List<DateTime> _boundaries(_Range range) {
  final start = range.start;
  final end = range.end;
  final days = _days(range);
  final bounds = <DateTime>[];
  for (var d = start; d.isBefore(end);) {
    bounds.add(d);
    if (days == 1) {
      d = d.add(const Duration(hours: 1));
    } else if (days <= 31) {
      d = DateTime(d.year, d.month, d.day + 1);
    } else {
      d = DateTime(d.year, d.month + 1);
    }
  }
  return [...bounds, end];
}

final _reportProvider = FutureProvider.autoDispose.family<Json, _Range>((
  ref,
  range,
) async {
  final data = ref.watch(overviewProvider(range.email).select((s) => s.value));
  final store = ref.watch(restaurantProvider)!;
  final bounds = _boundaries(range);
  if (store is SupabaseRestaurant) {
    return await store.client.rpc(
          'pos_reports',
          params: {
            'p_bounds': [for (final d in bounds) d.toUtc().toIso8601String()],
            'p_first': calendarDate(range.start),
            'p_until': calendarDate(range.end),
          },
        )
        as Json;
  }
  final dishes = <String, Json>{},
      channels = <String, Json>{},
      expenses = <String, Json>{};
  final trend = <int, Json>{};
  int cancelled = 0;
  for (final order in data?.orders ?? <Ticket>[]) {
    final time = order.closed;
    if (time == null ||
        time.isBefore(range.start) ||
        !time.isBefore(range.end)) {
      continue;
    }
    if (order.status == 'cancelled') {
      cancelled++;
      continue;
    }
    if (order.status != 'paid') continue;
    final slot = bounds.lastIndexWhere((d) => !d.isAfter(time));
    final channel = order.destination == 'Takeaway' ? 'Takeaway' : 'Dine in';
    for (final row in [
      trend.putIfAbsent(slot, () => {'slot': slot, 'orders': 0, 'amount': 0}),
      channels.putIfAbsent(
        channel,
        () => {'name': channel, 'orders': 0, 'amount': 0},
      ),
    ]) {
      row['orders']++;
      row['amount'] += order.total;
    }
    for (final line in order.lines) {
      final row = dishes.putIfAbsent(
        line['name'],
        () => {'name': line['name'], 'units': 0, 'amount': 0},
      );
      row['units'] += line['qty'];
      row['amount'] += line['qty'] * line['cents'];
    }
  }
  final finances = await store.finance(range.start, range.end);
  for (final expense in finances['expenses']) {
    final row = expenses.putIfAbsent(
      expense['category'],
      () => {'name': expense['category'], 'amount': 0},
    );
    row['amount'] += expense['amount'];
  }
  return {
    'trend': trend.values.toList(),
    'dishes': dishes.values.toList(),
    'channels': channels.values.toList(),
    'expenses': expenses.values.toList(),
    'cancelled': cancelled,
  };
});

class SalesReports extends ConsumerStatefulWidget {
  const SalesReports(this.email, this.today, {super.key});
  final String email;
  final DateTime today;
  @override
  ConsumerState<SalesReports> createState() => _SalesReportsState();
}

class _SalesReportsState extends ConsumerState<SalesReports> {
  String preset = 'This month';
  DateTimeRange? custom;
  bool byAmount = false;
  bool expanded = false;
  _Range get range {
    final today = widget.today;
    final month = DateTime(today.year, today.month);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final (start, end) = switch (preset) {
      'Today' => (today, tomorrow),
      'Last 7 days' => (
        DateTime(today.year, today.month, today.day - 6),
        tomorrow,
      ),
      'Last month' => (DateTime(today.year, today.month - 1), month),
      'This year' => (DateTime(today.year), tomorrow),
      'Custom' => (
        custom!.start,
        DateTime(custom!.end.year, custom!.end.month, custom!.end.day + 1),
      ),
      _ => (month, tomorrow),
    };
    return (email: widget.email, start: start, end: end);
  }

  Future<void> select(String label) async {
    if (label == 'Custom') {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: widget.today,
        initialDateRange: custom,
        helpText: 'Report dates',
      );
      if (picked == null || !mounted) return;
      custom = picked;
    }
    setState(() {
      preset = label;
      expanded = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final period = range;
    final result = ref.watch(_reportProvider(period));
    final local = MaterialLocalizations.of(context);
    final last = DateTime(
      period.end.year,
      period.end.month,
      period.end.day - 1,
    );
    final dates = period.start == last
        ? local.formatFullDate(last)
        : '${local.formatShortDate(period.start)} – ${local.formatShortDate(last)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final label in [
              'Today',
              'Last 7 days',
              'This month',
              'Last month',
              'This year',
              'Custom',
            ])
              ChoiceChip(
                label: Text(label),
                selected: preset == label,
                showCheckmark: false,
                selectedColor: lavender,
                avatar: label == 'Custom'
                    ? const Icon(Icons.date_range_outlined, size: 18)
                    : null,
                onSelected: (_) => select(label),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (result.isLoading) const LinearProgressIndicator(),
        if (result.hasError)
          TextButton.icon(
            onPressed: () => ref.invalidate(_reportProvider(period)),
            icon: const Icon(Icons.refresh),
            label: const Text('Could not load reports. Retry'),
          ),
        if (result.value != null) summary(result.value!, dates, local),
      ],
    );
  }

  Widget summary(Json data, String dates, MaterialLocalizations local) {
    final trend = List<Json>.from(data['trend'])
      ..sort((a, b) => a['slot'].compareTo(b['slot']));
    final dishes = List<Json>.from(data['dishes']);
    final channels = List<Json>.from(data['channels']);
    final expenses = List<Json>.from(data['expenses'])
      ..sort((a, b) => b['amount'].compareTo(a['amount']));
    final key = byAmount ? 'amount' : 'units';
    dishes.sort((a, b) => b[key].compareTo(a[key]));
    int sum(List<Json> rows, [String field = 'amount']) =>
        rows.fold<int>(0, (n, row) => n + (row[field] as int));
    final paid = sum(trend),
        orders = sum(trend, 'orders'),
        sales = sum(dishes),
        spent = sum(expenses);
    final totals = {
      'Payments received': money(paid),
      'Paid orders': '$orders',
      'Average order': money(orders == 0 ? 0 : (paid / orders).round()),
      'Items sold': '${sum(dishes, 'units')}',
    };
    final breakdown = {
      'Sales before tax': money(sales),
      'Tax collected': money(paid - sales),
      'Recorded expenses': money(spent),
      'Net cash flow': money(paid - spent),
      'Cancelled orders': "${data['cancelled']}",
    };
    final bounds = _boundaries(range);
    final days = _days(range);
    String label(DateTime d) => days == 1
        ? local.formatTimeOfDay(TimeOfDay.fromDateTime(d))
        : days <= 31
        ? local.formatMediumDate(d)
        : local.formatMonthYear(d);
    final slots = {for (final row in trend) row['slot']: row};
    final bars = <Json>[
      for (int i = 0; i < bounds.length - 1; i++)
        {
          'name': label(bounds[i]),
          'amount': slots[i]?['amount'] ?? 0,
          'orders': slots[i]?['orders'] ?? 0,
        },
    ];

    Future<void> copy() async {
      final lines = [
        'Sales report · $dates',
        for (final e in {...totals, ...breakdown}.entries)
          '${e.key}: ${e.value}',
        for (final section in {
          'Payments by period': bars,
          'Order types': channels,
          'Item sales before tax': dishes,
          'Expenses': expenses,
        }.entries) ...[
          '',
          section.key,
          for (final r in section.value)
            [
              r['name'],
              if (r.containsKey('orders')) "${r['orders']} orders",
              if (r.containsKey('units')) "${r['units']} sold",
              money(r['amount']),
            ].join(' · '),
        ],
      ];
      final messenger = ScaffoldMessenger.of(context);
      try {
        await Clipboard.setData(ClipboardData(text: lines.join('\n')));
        if (mounted) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Report copied')),
          );
        }
      } catch (_) {
        if (mounted) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Could not copy report')),
          );
        }
      }
    }

    const gap = SizedBox(height: 16);
    Widget panel(String title, List<Widget> children) => Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: panelTitle),
          ...children,
        ],
      ),
    );
    Widget pair(Widget first, Widget second) => LayoutBuilder(
      builder: (context, size) => size.maxWidth < 720
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, gap, second],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: first),
                const SizedBox(width: 16),
                Expanded(child: second),
              ],
            ),
    );

    Widget rows(
      List<Json> list,
      String empty, {
      Color color = blue,
      String field = 'amount',
      int? limit,
    }) {
      if (list.isEmpty) {
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text(empty, style: const TextStyle(color: muted)),
        );
      }
      final peak = list.fold<int>(1, (n, r) => r[field] > n ? r[field] : n);
      return Column(
        children: [
          for (final r in list.take(limit ?? list.length))
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            r['name'],
                            if (r.containsKey('units')) "${r['units']} sold",
                            if (r.containsKey('orders'))
                              "${r['orders']} ${r['orders'] == 1 ? 'order' : 'orders'}",
                          ].join(' · '),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          money(r['amount']),
                          textAlign: TextAlign.end,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: r[field] / peak,
                    color: color,
                    backgroundColor: const Color(0xffeff1f8),
                    borderRadius: BorderRadius.circular(5),
                    minHeight: 6,
                  ),
                ],
              ),
            ),
        ],
      );
    }

    final active = bars.where((r) => r['orders'] > 0).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              dates,
              style: const TextStyle(color: muted, fontWeight: FontWeight.w600),
            ),
            TextButton.icon(
              onPressed: copy,
              icon: const Icon(Icons.copy_outlined, size: 18),
              label: const Text('Copy report'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, size) {
            final count = size.maxWidth >= 800
                ? 4
                : size.maxWidth >= 340
                ? 2
                : 1;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final e in totals.entries)
                  Container(
                    width: (size.maxWidth - 12 * (count - 1)) / count,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: e.key == totals.keys.first ? blue : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: lavender),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          e.key,
                          style: TextStyle(
                            color: e.key == totals.keys.first
                                ? Colors.white
                                : muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 30,
                          child: FittedBox(
                            alignment: Alignment.centerLeft,
                            fit: BoxFit.scaleDown,
                            child: Text(
                              e.value,
                              style: TextStyle(
                                color: e.key == totals.keys.first
                                    ? Colors.white
                                    : ink,
                                fontSize: 23,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        gap,
        pair(
          panel('Sales summary', [
            for (final e in breakdown.entries)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(e.key, style: const TextStyle(color: muted)),
                    ),
                    Flexible(
                      child: Text(
                        e.value,
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
          ]),
          panel('Payments by order type', [
            rows(channels, 'No paid orders in this period.', color: teal),
          ]),
        ),
        gap,
        pair(
          panel('Best sellers', [
            const Text('Item sales before tax', style: TextStyle(color: muted)),
            if (dishes.isNotEmpty)
              Wrap(
                spacing: 8,
                children: [
                  for (final amount in [false, true])
                    ChoiceChip(
                      label: Text(amount ? 'Sales' : 'Units sold'),
                      selected: byAmount == amount,
                      onSelected: (_) => setState(() => byAmount = amount),
                      showCheckmark: false,
                      selectedColor: lavender,
                    ),
                ],
              ),
            rows(
              dishes,
              'No items sold in this period.',
              field: key,
              limit: expanded ? null : 5,
            ),
            if (dishes.length > 5)
              TextButton(
                onPressed: () => setState(() => expanded = !expanded),
                child: Text(
                  expanded ? 'Show top 5' : 'Show all ${dishes.length} items',
                ),
              ),
          ]),
          panel('Expenses by category', [
            rows(
              expenses,
              'No expenses recorded in this period.',
              color: const Color(0xffcc681c),
            ),
          ]),
        ),
        gap,
        panel(
          days == 1
              ? 'Hourly sales'
              : days <= 31
              ? 'Daily sales'
              : 'Monthly sales',
          [
            const Text(
              'Periods with paid orders · Tax included',
              style: TextStyle(color: muted),
            ),
            rows(active, 'No paid orders in this period.'),
          ],
        ),
        gap,
      ],
    );
  }
}
