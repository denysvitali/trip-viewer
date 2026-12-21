import 'package:flutter/material.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/pages/expenses.dart';

class BudgetPage extends StatefulWidget {
  final Budget budget;

  const BudgetPage({super.key, required this.budget});

  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

typedef _Category = ({
  String name,
  List<Expense> expenses,
  Map<String, double> totals,
});

class _BudgetPageState extends State<BudgetPage> {
  late Map<String, double> _totals;
  late List<_Category> _categories;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(BudgetPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.budget, widget.budget)) _prepare();
  }

  void _prepare() {
    final expenses = widget.budget.expenses;
    _totals = totalsByCurrency(expenses);

    final byCategory = <String, List<Expense>>{};
    for (final expense in expenses) {
      final name = expense.category ?? '';
      (byCategory[name.isEmpty ? 'Uncategorized' : name] ??= []).add(expense);
    }
    _categories = [
      for (final MapEntry(:key, :value) in byCategory.entries)
        (name: key, expenses: value, totals: totalsByCurrency(value)),
    ];
    // Amounts are only comparable within a single currency.
    if (_totals.length == 1) {
      _categories.sort(
        (a, b) => b.totals.values.single.compareTo(a.totals.values.single),
      );
    } else {
      _categories.sort((a, b) => a.name.compareTo(b.name));
    }
  }

  void _openExpenses(List<Expense> expenses, {String title = 'Expenses'}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ExpensesPage(expenses: expenses, title: title),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Budget'),
        actions: [
          IconButton(
            icon: const Icon(Icons.list),
            onPressed: () => _openExpenses(widget.budget.expenses),
            tooltip: 'View all expenses',
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        itemCount: _categories.isEmpty ? 1 : _categories.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) return _buildSummary(theme);
          if (index == 1) {
            return Padding(
              padding: const EdgeInsets.only(top: 20, bottom: 4),
              child: Semantics(
                header: true,
                child: Text(
                  'By category',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            );
          }
          return _buildCategory(theme, _categories[index - 2]);
        },
      ),
    );
  }

  Widget _buildSummary(ThemeData theme) {
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Total spent', style: muted),
            const SizedBox(height: 4),
            if (_totals.isEmpty)
              Text(
                'No expenses recorded',
                style: theme.textTheme.titleMedium,
              ),
            for (final MapEntry(key: currency, value: total) in _totals.entries)
              Text(
                formatMoney(total, currency),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (widget.budget.amount.amount > 0) ..._buildBudget(theme, muted),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildBudget(ThemeData theme, TextStyle? muted) {
    final limit = widget.budget.amount.amount;
    final currency = widget.budget.amount.currencyCode ?? '';
    final spent = _totals[currency] ?? 0;
    final remaining = limit - spent;
    final isOver = remaining < 0;
    final hasOtherCurrencies = _totals.keys.any((key) => key != currency);

    return [
      const SizedBox(height: 16),
      LinearProgressIndicator(
        value: (spent / limit).clamp(0.0, 1.0),
        minHeight: 8,
        borderRadius: BorderRadius.circular(4),
        color: isOver ? theme.colorScheme.error : null,
        semanticsLabel: 'Budget used',
      ),
      const SizedBox(height: 8),
      Text('Budget: ${formatMoney(limit, currency)}', style: muted),
      Text(
        isOver
            ? '${formatMoney(-remaining, currency)} over budget'
            : '${formatMoney(remaining, currency)} left',
        style: theme.textTheme.titleSmall?.copyWith(
          color: isOver ? theme.colorScheme.error : null,
          fontWeight: FontWeight.w600,
        ),
      ),
      if (hasOtherCurrencies) ...[
        const SizedBox(height: 4),
        Text(
          'Spending in other currencies is not counted against the budget.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ];
  }

  Widget _buildCategory(ThemeData theme, _Category category) {
    final count = category.expenses.length;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openExpenses(category.expenses,
          title: expenseCategoryLabel(category.name)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: theme.colorScheme.secondaryContainer,
              foregroundColor: theme.colorScheme.onSecondaryContainer,
              child: Icon(expenseCategoryIcon(category.name), size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(expenseCategoryLabel(category.name),
                      style: theme.textTheme.bodyLarge),
                  Text(
                    count == 1 ? '1 item' : '$count items',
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final MapEntry(key: currency, value: total)
                      in category.totals.entries)
                    Text(
                      formatMoney(total, currency),
                      textAlign: TextAlign.end,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
