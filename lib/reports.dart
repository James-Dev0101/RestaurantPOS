import 'dart:math';
import 'package:flutter/material.dart';
import 'brand.dart';
import 'pos.dart';

const teal = Color(0xff087958);
const panelTitle = TextStyle(
  fontSize: 18,
  fontWeight: FontWeight.bold,
  letterSpacing: -.4,
);

class Panel extends StatelessWidget {
  const Panel({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: Color(0xffe6e9f1)),
    ),
    child: Padding(padding: const EdgeInsets.all(18), child: child),
  );
}

class Reports extends StatelessWidget {
  const Reports(
    this.data, {
    required this.onOpen,
    required this.onPaid,
    super.key,
  });
  final Overview data;
  final VoidCallback onOpen, onPaid;
  @override
  Widget build(BuildContext context) {
    final sales = data.sales(0), count = data.paid(0).length;
    final itemsSold = data
        .paid(0)
        .expand((order) => order.lines)
        .fold<int>(0, (total, line) => total + (line['qty'] as int));
    final stat = [
      (
        'Today’s sales',
        money(sales),
        Icons.account_balance_wallet_outlined,
        blue,
        onPaid,
      ),
      (
        'Paid today',
        '$count',
        Icons.check_circle_outline_rounded,
        teal,
        onPaid,
      ),
      (
        'Open orders',
        '${data.open.length}',
        Icons.receipt_long_outlined,
        const Color(0xffb75508),
        onOpen,
      ),
      (
        'Items sold today',
        '$itemsSold',
        Icons.restaurant_menu_outlined,
        const Color(0xff8553cf),
        onPaid,
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final cols = box.maxWidth >= 760 ? 4 : 2;
        final chart = Panel(child: _SalesChart(data));
        final top = Panel(child: _Popular(data));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final s in stat)
                  SizedBox(
                    width: (box.maxWidth - 12 * (cols - 1)) / cols,
                    child: Material(
                      color: s.$4 == blue ? blue : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: s.$5,
                        child: Padding(
                          padding: EdgeInsets.all(box.maxWidth < 400 ? 12 : 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: s.$4 == blue
                                      ? Colors.white24
                                      : s.$4.withValues(alpha: .1),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Icon(
                                  s.$3,
                                  size: 22,
                                  color: s.$4 == blue ? Colors.white : s.$4,
                                ),
                              ),
                              const SizedBox(height: 14),
                              FittedBox(
                                child: Text(
                                  s.$1,
                                  style: TextStyle(
                                    color: s.$4 == blue ? Colors.white : muted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              FittedBox(
                                child: Text(
                                  s.$2,
                                  style: TextStyle(
                                    color: s.$4 == blue ? Colors.white : ink,
                                    fontSize: 26,
                                    letterSpacing: -.8,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            if (cols == 4)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: chart),
                  const SizedBox(width: 18),
                  Expanded(flex: 2, child: top),
                ],
              )
            else ...[
              chart,
              const SizedBox(height: 18),
              top,
            ],
          ],
        );
      },
    );
  }
}

class _SalesChart extends StatelessWidget {
  const _SalesChart(this.data);
  final Overview data;
  @override
  Widget build(BuildContext context) {
    final amounts = [for (int i = -6; i <= 0; i++) data.sales(i)];
    final peak = max(1, amounts.reduce(max));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Sales overview', style: panelTitle),
        const SizedBox(height: 6),
        Text(
          'Last 7 days  ·  ${money(amounts.reduce((a, b) => a + b))}',
          style: const TextStyle(color: muted),
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 174,
          child: Row(
            children: [
              for (int i = 0; i < 7; i++)
                Expanded(
                  child: Tooltip(
                    triggerMode: TooltipTriggerMode.tap,
                    message:
                        '${MaterialLocalizations.of(context).formatMediumDate(data.day(i - 6))} · ${money(amounts[i])}',
                    child: Column(
                      children: [
                        Expanded(
                          child: Container(
                            width: 26,
                            alignment: Alignment.bottomCenter,
                            decoration: BoxDecoration(
                              color: const Color(0xfff3f5fd),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: FractionallySizedBox(
                              heightFactor: amounts[i] / peak,
                              widthFactor: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: i == 6
                                      ? blue
                                      : const Color(0xff9cafff),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        FittedBox(
                          child: Text(
                            [
                              'Mon',
                              'Tue',
                              'Wed',
                              'Thu',
                              'Fri',
                              'Sat',
                              'Sun',
                            ][data.day(i - 6).weekday - 1],
                            style: TextStyle(
                              color: i == 6 ? blue : muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Popular extends StatelessWidget {
  const _Popular(this.data);
  final Overview data;
  @override
  Widget build(BuildContext context) {
    final items = data.popular.take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Top sellers', style: panelTitle),
        const SizedBox(height: 6),
        const Text(
          'Last 7 days  ·  Units sold',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 18),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 174),
          child: items.isEmpty
              ? const Center(
                  child: Text(
                    'Paid orders will appear here.',
                    style: TextStyle(color: muted),
                  ),
                )
              : Column(
                  children: [
                    for (int i = 0; i < items.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 15,
                              backgroundColor: lavender,
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(
                                  color: blue,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                items[i].key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              '${items[i].value}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
