import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trip_viewer/pages/trip_list.dart';
import 'package:trip_viewer/theme/app_theme.dart';

void main() {
  Future<void> pumpPage(
    WidgetTester tester, {
    int trips = 0,
    Size size = const Size(400, 900),
    double textScale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({
      'saved_trips': jsonEncode([
        for (var i = 0; i < trips; i++)
          {
            'tripId': 'trip$i',
            'title': 'Trip number $i',
            'placeCount': i + 1,
            'startDate': '2020-05-0${i + 1}',
            'endDate': '2020-06-01',
            'addedAt': 0,
            'lastAccessedAt': 100 - i,
          },
      ]),
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const TripListPage()),
    );
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, int trip) =>
      tester.getTopLeft(find.text('Trip number $trip')).dy;

  testWidgets('stacks trips on phones, even with large text', (tester) async {
    await pumpPage(tester, trips: 2, size: const Size(320, 900), textScale: 2);
    expect(tester.takeException(), isNull);
    expect(top(tester, 1), greaterThan(top(tester, 0)));
    expect(find.text('1 place'), findsOneWidget);
  });

  testWidgets('uses columns on wide screens', (tester) async {
    await pumpPage(tester, trips: 4, size: const Size(1400, 900));
    expect(top(tester, 2), top(tester, 0));
    expect(top(tester, 3), greaterThan(top(tester, 0)));
  });

  testWidgets('removes a trip only after confirmation', (tester) async {
    await pumpPage(tester, trips: 1);

    Future<void> remove(String answer) async {
      await tester.tap(find.byTooltip('Trip options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
    }

    await remove('Cancel');
    expect(find.text('Trip number 0'), findsOneWidget);
    await remove('Remove');
    expect(find.text('Trip number 0'), findsNothing);
    expect(find.text('No trips yet'), findsOneWidget);
  });

  testWidgets('import dialog rejects empty input and closes cleanly',
      (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Import your first trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid trip ID or URL'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
