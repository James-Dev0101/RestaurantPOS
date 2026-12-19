part of 'pos_dialogs.dart';

typedef _Period = ({String email, DateTime start, DateTime end});

final _financeProvider = FutureProvider.autoDispose.family<Json, _Period>((
  ref,
  period,
) {
  ref.watch(overviewProvider(period.email).select((state) => state.value));
  return ref.watch(restaurantProvider)!.finance(period.start, period.end);
});

class FinancePage extends ConsumerStatefulWidget {
  const FinancePage(this.email, this.today, this.store, {super.key});
  final String email;
  final DateTime today;
  final Restaurant store;
  @override
  ConsumerState<FinancePage> createState() => _FinancePageState();
}

class _FinancePageState extends ConsumerState<FinancePage> {
  DateTime? selected;
  bool daily = false;
  String? category;
  DateTime get date => selected ?? widget.today;

  _Period get period {
    final d = date;
    return (
      email: widget.email,
      start: daily ? d : DateTime(d.year, d.month),
      end: daily
          ? DateTime(d.year, d.month, d.day + 1)
          : DateTime(d.year, d.month + 1),
    );
  }

  void change(DateTime? target, bool day) {
    setState(() {
      selected = target;
      daily = day;
      category = null;
    });
  }

  Future<void> pick() async {
    final day = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: widget.today,
    );
    if (day != null && mounted) change(day, true);
  }

  Future<void> edit([Json? row]) async {
    final saved = await _expenseEditor(
      context,
      widget.store,
      !daily && DateUtils.isSameMonth(date, widget.today) ? widget.today : date,
      widget.today,
      row,
    );
    if (!mounted || saved == null) return;
    ref.invalidate(_financeProvider(period));
    change(saved, daily);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Expenses updated')));
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(_financeProvider(period));
    final local = MaterialLocalizations.of(context);
    final start = period.start;
    final next = period.end;
    final previous = daily
        ? DateTime(start.year, start.month, start.day - 1)
        : DateTime(start.year, start.month - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous period',
                  onPressed: previous.year < 2000
                      ? null
                      : () => change(previous, daily),
                  icon: const Icon(Icons.chevron_left),
                ),
                TextButton.icon(
                  onPressed: pick,
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(
                    daily
                        ? local.formatMediumDate(date)
                        : local.formatMonthYear(date),
                  ),
                ),
                IconButton(
                  tooltip: 'Next period',
                  onPressed: next.isAfter(widget.today)
                      ? null
                      : () => change(next, daily),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Today'),
                  selected: daily && date == widget.today,
                  onSelected: (_) => change(null, true),
                ),
                ChoiceChip(
                  label: const Text('This month'),
                  selected: !daily && DateUtils.isSameMonth(date, widget.today),
                  onSelected: (_) => change(null, false),
                ),
                if (daily)
                  TextButton(
                    onPressed: () => change(date, false),
                    child: const Text('Full month'),
                  ),
              ],
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => edit(),
              icon: const Icon(Icons.add),
              label: const Text('Add expense'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (result.isLoading) const LinearProgressIndicator(),
        if (result.hasError)
          TextButton.icon(
            onPressed: () => ref.invalidate(_financeProvider(period)),
            icon: const Icon(Icons.refresh),
            label: const Text('Could not load finances. Retry'),
          ),
        if (result.value != null) report(result.value!),
      ],
    );
  }

  Widget report(Json data) {
    final rows = List<Json>.from(data['expenses']);
    final totals = <String, int>{};
    for (final row in rows) {
      final String key = row['category'];
      totals[key] = (totals[key] ?? 0) + (row['amount'] as int);
    }
    final groups = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final spent = totals.values.fold<int>(0, (a, b) => a + b);
    final int paid = data['paid'], tax = data['tax'];
    final net = paid - spent;
    final active = totals.containsKey(category) ? category : null;
    final visible = rows.where(
      (r) => active == null || r['category'] == active,
    );
    final local = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 650;
            final cards = [
              ('Payments received', paid, Icons.payments_outlined, teal),
              (
                'Expenses',
                spent,
                Icons.receipt_long_outlined,
                const Color(0xffb75508),
              ),
              (
                'Net cash flow',
                net,
                Icons.account_balance_wallet_outlined,
                net < 0 ? Colors.red.shade800 : blue,
              ),
            ];
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final card in cards)
                  SizedBox(
                    width: wide ? (box.maxWidth - 24) / 3 : box.maxWidth,
                    child: Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(card.$3, color: card.$4, size: 21),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  card.$1,
                                  style: const TextStyle(
                                    color: muted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          FittedBox(
                            child: Text(
                              money(card.$2),
                              style: TextStyle(
                                color: card.$4,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Panel(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 18,
            runSpacing: 8,
            children: [
              Text("Paid orders · ${data['count']}"),
              Text('Sales before tax · ${money(paid - tax)}'),
              Text('Tax collected · ${money(tax)}'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Net cash flow includes tax collected and subtracts recorded expenses. Enter stock purchases as expenses when paid.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 18),
        if (groups.isNotEmpty) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Spending by category', style: panelTitle),
                for (final group in groups)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(group.key)),
                            Text(
                              money(group.value),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        LinearProgressIndicator(
                          value: group.value / spent,
                          minHeight: 7,
                          color: blue,
                          backgroundColor: lavender,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Expense records', style: panelTitle),
                  if (groups.length > 1 || active != null)
                    DropdownButton<String>(
                      value: active ?? '',
                      underline: const SizedBox.shrink(),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All categories'),
                        ),
                        for (final group in groups)
                          DropdownMenuItem(
                            value: group.key,
                            child: Text(group.key),
                          ),
                      ],
                      onChanged: (v) => setState(() => category = v),
                    ),
                ],
              ),
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: Text(
                    'No expenses recorded for this period.',
                    style: TextStyle(color: muted),
                  ),
                ),
              for (final row in visible) ...[
                const Divider(height: 24),
                InkWell(
                  onTap: () => edit(row),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              row['description'],
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              "${local.formatMediumDate(DateTime.parse(row['spent_on']))} · ${row['category']}",
                              style: const TextStyle(color: muted),
                            ),
                            Text(
                              money(row['amount']),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Edit expense',
                        onPressed: () => edit(row),
                        icon: const Icon(Icons.edit_outlined, color: muted),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

Future<DateTime?> _expenseEditor(
  BuildContext context,
  Restaurant store,
  DateTime initial,
  DateTime today,
  Json? row,
) async {
  final id = row?['id'] ?? uuid.v4();
  String description = row?['description'] ?? '';
  String amount = row?['amount']?.toString() ?? '';
  String category = row?['category'] ?? 'Ingredients';
  DateTime date = row == null ? initial : DateTime.parse(row['spent_on']);
  bool voiding = false;
  final saved = await _editor(
    context,
    row == null ? 'Add expense' : 'Edit expense',
    (update, action) {
      action(voiding ? 'Confirm void' : 'Save expense', () async {
        if (voiding) {
          await store.saveExpense(id, row!['revision'], {'voided': true});
          return;
        }
        final value = int.tryParse(amount.trim());
        if (value == null || value < 1 || value > 999999999999) {
          throw const FormatException(
            'Enter a positive whole MMK amount up to 12 digits.',
          );
        }
        if (description.trim().isEmpty) {
          throw const FormatException('Enter what you paid for.');
        }
        await store.saveExpense(id, row?['revision'], {
          'description': description.trim(),
          'amount': value,
          'category': category,
          'spent_on': calendarDate(date),
        });
      });
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (voiding)
            Text(
              'Void "$description" for ${money(row!['amount'])}? This removes it from expense totals.',
            )
          else ...[
            TextFormField(
              initialValue: description,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'e.g. Rice delivery',
              ),
              maxLength: 160,
              onChanged: (v) => description = v,
            ),
            TextFormField(
              initialValue: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount (MMK)'),
              onChanged: (v) => amount = v,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final c in {
                  'Ingredients',
                  'Supplies',
                  'Rent',
                  'Utilities',
                  'Payroll',
                  'Transport',
                  'Repairs',
                  'Marketing',
                  'Tax payments',
                  'Other',
                  category,
                })
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) {
                if (v != null) category = v;
              },
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (dialog) => OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  MaterialLocalizations.of(dialog).formatMediumDate(date),
                ),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: dialog,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: today,
                    helpText: 'Expense date',
                  );
                  if (dialog.mounted && picked != null) {
                    update(() => date = picked);
                  }
                },
              ),
            ),
          ],
          if (row != null)
            TextButton(
              onPressed: () => update(() => voiding = !voiding),
              child: Text(
                voiding ? 'Keep expense' : 'Void expense',
                style: const TextStyle(color: Colors.red),
              ),
            ),
        ],
      );
    },
  );
  return saved ? date : null;
}
