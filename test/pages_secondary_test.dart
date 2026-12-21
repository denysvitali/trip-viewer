import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trip_viewer/models/saved_trip.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/pages/budget.dart';
import 'package:trip_viewer/pages/expenses.dart';
import 'package:trip_viewer/pages/packing_list.dart';
import 'package:trip_viewer/pages/settings.dart';
import 'package:trip_viewer/pages/trip_info.dart';

void main() {
  test('expenseCategoryLabel makes provider categories readable', () {
    expect(expenseCategoryLabel('publicTransit'), 'Public transit');
    expect(expenseCategoryLabel('food'), 'Food');
    expect(expenseCategoryLabel(''), '');
  });

  test('money keeps currencies apart and uses their decimals', () {
    final totals = totalsByCurrency([
      _expense(10, 'USD'),
      _expense(5.5, 'USD'),
      _expense(2000, 'JPY'),
      _expense(3, null),
    ]);
    expect(totals, {'USD': 15.5, 'JPY': 2000, '': 3});
    expect(formatMoney(1234.5, 'USD'), 'USD 1,234.50');
    expect(formatMoney(2000, 'JPY'), 'JPY 2,000');
    expect(formatMoney(3, ''), '3.00');
  });

  testWidgets('budget only counts spending in its own currency',
      (tester) async {
    await _pump(
      tester,
      BudgetPage(
        budget: _budget(100, [
          _expense(30, 'EUR', category: 'Food'),
          _expense(2000, 'JPY', category: 'Food'),
        ]),
      ),
    );
    expect(find.text('EUR 70.00 left'), findsOneWidget);
    expect(find.textContaining('other currencies'), findsOneWidget);
    expect(find.text('2 items'), findsOneWidget);
  });

  testWidgets('expenses are newest first and tolerate missing dates',
      (tester) async {
    await _pump(
      tester,
      ExpensesPage(expenses: [
        _expense(1, 'EUR', description: 'Undated'),
        _expense(2, 'EUR', description: 'Old', date: '2026-05-01'),
        _expense(3, 'EUR', description: 'New', date: '2026-05-02'),
      ]),
    );
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('New'), lessThan(top('Old')));
    expect(top('Old'), lessThan(top('No date')));
    expect(top('No date'), lessThan(top('Undated')));
  });

  group('packing list', () {
    const key = 'packing_list_trip';
    Future<List<Map<String, dynamic>>> stored() async {
      final prefs = await SharedPreferences.getInstance();
      return (jsonDecode(prefs.getString(key)!) as List)
          .cast<Map<String, dynamic>>();
    }

    Future<void> open(WidgetTester tester) async {
      await _pump(tester, PackingListPage(tripPlan: _plan(), tripId: 'trip'));
      await tester.pumpAndSettle();
    }

    testWidgets('repairs duplicate ids stored by older versions',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        key: jsonEncode([
          {'id': '1', 'name': 'A', 'category': 'Other', 'packed': true},
          {'id': '1', 'name': 'B', 'category': 'Other', 'packed': false},
        ]),
      });
      await open(tester);
      expect(find.text('1 of 2 packed'), findsOneWidget);

      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();
      expect(find.text('All packed, ready to go!'), findsOneWidget);
      final items = await stored();
      expect(items.map((i) => i['packed']), [true, true]);
      expect(items.map((i) => i['id']).toSet(), hasLength(2));
    });

    testWidgets('keeps every quick change, including undo', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await open(tester);
      // No pump in between: both changes land while a write may be running.
      await tester.tap(find.text('Passport'));
      await tester.tap(find.text('Toothbrush'));
      await tester.pumpAndSettle();
      expect(
        (await stored())
            .where((i) => i['packed'] == true)
            .map((i) => i['name']),
        ['Passport', 'Toothbrush'],
      );

      await tester.drag(find.text('Medications'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(await stored(), hasLength(3));
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect((await stored()).last['name'], 'Medications');
    });

    testWidgets('adds an item from the keyboard', (tester) async {
      SharedPreferences.setMockInitialValues({key: '[]'});
      await open(tester);
      expect(find.text('Your packing list is empty'), findsOneWidget);
      await tester.tap(find.byTooltip('Add item'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), ' Socks ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Socks'), findsOneWidget);
      expect((await stored()).single['name'], 'Socks');
    });
  });

  testWidgets('clearing the cache keeps other data', (tester) async {
    SharedPreferences.setMockInitialValues({
      'trip_data_x': '{}',
      'last_fetch_x': 1,
      'saved_trips': '[]',
    });
    await _pump(tester, const SettingsPage());
    await tester.tap(find.text('Clear cache'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Cache cleared'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'saved_trips'});
  });

  final plan = _plan(
    budget: _budget(100, [
      for (var i = 0; i < 5; i++)
        _expense(
          123456.78,
          i.isEven ? 'EUR' : 'JPY',
          category: 'Entertainment',
          description: 'A rather long expense description',
          date: '2026-05-0${i + 1}',
        ),
    ]),
  );
  final pages = <String, Widget>{
    'budget': BudgetPage(budget: plan.itinerary.budget),
    'expenses': ExpensesPage(expenses: plan.expenses),
    'empty expenses': const ExpensesPage(expenses: []),
    'packing': PackingListPage(tripPlan: plan, tripId: 'trip'),
    'settings': const SettingsPage(),
    'trip info': TripInfoPage(
      provider: TripProvider.wanderlog,
      tripId: 'averyveryverylongtripidentifier',
      plan: TripPlanResponse(
        tripPlan: plan,
        resources: Resources(placeMetadata: []),
      ),
      lastFetchTime: DateTime(2026),
    ),
  };
  for (final MapEntry(key: name, value: page) in pages.entries) {
    testWidgets('$name fits a narrow screen with large text', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(tester, page, textScale: 2.5);
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -400),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> _pump(WidgetTester tester, Widget page, {double textScale = 1}) =>
    tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: page,
      ),
    );

Expense _expense(
  double amount,
  String? currency, {
  String? category,
  String? description,
  String? date,
}) =>
    Expense.fromJson({
      'id': 1,
      'amount': {'amount': amount, 'currencyCode': currency},
      'category': category,
      'description': description,
      'date': date,
    });

Budget _budget(double amount, List<Expense> expenses) {
  final base = Budget.fromJson({
    'amount': {'amount': amount, 'currencyCode': 'EUR'},
  });
  return Budget(
    amount: base.amount,
    expenses: expenses,
    payments: const [],
    simplifyDebt: false,
  );
}

TripPlan _plan({Budget? budget}) => TripPlan(
      title: 'A trip',
      itinerary: Itinerary(
        sections: const [],
        budget: budget ?? _budget(0, const []),
        options: const {},
      ),
    );
