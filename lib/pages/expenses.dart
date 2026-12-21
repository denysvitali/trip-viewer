import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:trip_viewer/models/trip_plan.dart';

/// Formats [amount] with its currency code and that currency's usual decimals.
String formatMoney(double amount, String currency) {
  if (currency.isEmpty) {
    return NumberFormat.decimalPatternDigits(
      locale: 'en_US',
      decimalDigits: 2,
    ).format(amount);
  }
  return NumberFormat.currency(
    locale: 'en_US',
    name: currency,
    symbol: '$currency ',
  ).format(amount);
}

/// Sums [expenses] per currency. Expenses without one are kept under ''.
Map<String, double> totalsByCurrency(Iterable<Expense> expenses) {
  final totals = <String, double>{};
  for (final expense in expenses) {
    totals.update(
      expense.amount.currencyCode ?? '',
      (total) => total + expense.amount.amount,
      ifAbsent: () => expense.amount.amount,
    );
  }
  return totals;
}

/// Turns provider identifiers such as `publicTransit` into "Public transit".
String expenseCategoryLabel(String category) {
  final words = category
      .replaceAllMapped(
        RegExp('([a-z])([A-Z])'),
        (match) => '${match[1]} ${match[2]!.toLowerCase()}',
      )
      .trim();
  return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
}

IconData expenseCategoryIcon(String? category) {
  return switch (category?.toLowerCase()) {
    'flights' => Icons.flight,
    'lodging' => Icons.hotel,
    'food' => Icons.restaurant,
    'activities' => Icons.local_activity,
    'transport' || 'publictransit' => Icons.directions_transit,
    'carrental' => Icons.directions_car,
    'sightseeing' => Icons.photo_camera,
    _ => Icons.receipt_long,
  };
}

class ExpensesPage extends StatefulWidget {
  final List<Expense> expenses;
  final String title;

  const ExpensesPage({
    super.key,
    required this.expenses,
    this.title = 'Expenses',
  });

  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> {
  static final _dateFormat = DateFormat('EEE, MMM d, yyyy');

  late Map<String, double> _totals;

  /// Date labels (String) followed by the expenses of that day.
  late List<Object> _rows;

  /// The provider only exposes user ids, so payers are numbered instead.
  late Map<int, int> _payerNumbers;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(ExpensesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.expenses, widget.expenses)) _prepare();
  }

  void _prepare() {
    _totals = totalsByCurrency(widget.expenses);
    final payers = widget.expenses.map((e) => e.paidByUserId).toSet().toList()
      ..sort();
    _payerNumbers = {
      if (payers.length > 1)
        for (final (index, id) in payers.indexed) id: index + 1,
    };

    final byDay = <DateTime?, List<Expense>>{};
    for (final expense in widget.expenses) {
      final date = DateTime.tryParse(expense.date ?? '');
      final day =
          date == null ? null : DateTime(date.year, date.month, date.day);
      (byDay[day] ??= []).add(expense);
    }
    // Newest first, undated last.
    final days = byDay.keys.nonNulls.toList()..sort((a, b) => b.compareTo(a));
    _rows = [
      for (final day in days) ...[_dateFormat.format(day), ...byDay[day]!],
      if (byDay[null] case final undated?) ...['No date', ...undated],
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: _rows.isEmpty
          ? const _EmptyExpenses()
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: _rows.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) return _buildTotal(context);
                return switch (_rows[index - 1]) {
                  final Expense expense => _ExpenseRow(
                      expense: expense,
                      payerNumber: _payerNumbers[expense.paidByUserId],
                    ),
                  final label => _buildDateLabel(context, '$label'),
                };
              },
            ),
    );
  }

  Widget _buildTotal(BuildContext context) {
    final theme = Theme.of(context);
    final count = widget.expenses.length;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              count == 1 ? '1 expense' : '$count expenses',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            for (final MapEntry(key: currency, value: total) in _totals.entries)
              Text(
                formatMoney(total, currency),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateLabel(BuildContext context, String label) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ExpenseRow extends StatelessWidget {
  final Expense expense;
  final int? payerNumber;

  const _ExpenseRow({required this.expense, required this.payerNumber});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final description = expense.description?.trim() ?? '';
    final category = expense.category ?? '';
    final details = [
      if (category.isNotEmpty) expenseCategoryLabel(category),
      if (payerNumber != null) 'Payer $payerNumber',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: theme.colorScheme.secondaryContainer,
            foregroundColor: theme.colorScheme.onSecondaryContainer,
            child: Icon(expenseCategoryIcon(category), size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  description.isEmpty ? 'No description' : description,
                  style: theme.textTheme.bodyLarge,
                ),
                if (details.isNotEmpty)
                  Text(
                    details,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(
              formatMoney(
                expense.amount.amount,
                expense.amount.currencyCode ?? '',
              ),
              textAlign: TextAlign.end,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyExpenses extends StatelessWidget {
  const _EmptyExpenses();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Icon(
              Icons.receipt_long,
              size: 56,
              color: theme.colorScheme.primary.withAlpha(80),
            ),
            const SizedBox(height: 12),
            Text('No expenses found', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Expenses added to the trip will show up here.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
