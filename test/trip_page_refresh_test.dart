import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trip_viewer/pages/trip.dart';

String _tripJson(List<String> dates) => jsonEncode({
      'tripPlan': {
        'title': 'Test trip',
        'itinerary': {
          'sections': [
            for (final date in dates)
              {'date': date, 'heading': 'Plan $date', 'blocks': []},
          ],
        },
      },
    });

void _cache(List<String> dates, {Duration age = Duration.zero}) {
  SharedPreferences.setMockInitialValues({
    'trip_data_wanderlog:abc': _tripJson(dates),
    'last_fetch_wanderlog:abc':
        DateTime.now().subtract(age).millisecondsSinceEpoch,
  });
}

/// Runs [body] with every HTTP request answered by [respond].
void _testTrip(
  String description,
  Future<http.Response> Function() respond,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(
    description,
    (tester) => http.runWithClient(
      () => body(tester),
      () => MockClient((_) => respond()),
    ),
  );
}

Future<void> _open(WidgetTester tester, {double textScale = 1}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const TripPage(tripId: 'abc'),
    ),
  );
  // Not pumpAndSettle: the skeleton and progress bar animate forever.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pullToRefresh(WidgetTester tester) async {
  await tester.fling(find.byType(DayView), const Offset(0, 400), 1000);
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  const days = ['2020-05-18', '2020-05-19', '2020-05-20'];

  late Completer<http.Response> background;
  _testTrip(
    'background refresh keeps the day being viewed',
    () => (background = Completer<http.Response>()).future,
    (tester) async {
      _cache(days, age: const Duration(days: 30));
      await _open(tester);
      expect(find.text('Plan 2020-05-20'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await tester.tap(find.text('19'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Plan 2020-05-19'), findsOneWidget);

      // Two earlier days are added, so the index of May 19 changes.
      background.complete(
        http.Response(_tripJson(['2020-05-16', '2020-05-17', ...days]), 200),
      );
      await tester.pumpAndSettle();
      expect(find.text('16'), findsOneWidget);
      expect(find.text('Plan 2020-05-19'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    },
  );

  _testTrip(
    'failed pull-to-refresh keeps the trip and explains why',
    () async => http.Response('oops', 500),
    (tester) async {
      _cache(days);
      await _open(tester);
      await _pullToRefresh(tester);
      expect(find.text('Plan 2020-05-20'), findsOneWidget);
      expect(
        find.text('Wanderlog is having problems. Try again later.'),
        findsOneWidget,
      );
    },
  );

  _testTrip(
    'an error body does not replace the cached trip',
    () async => http.Response('{"error": "nope"}', 200),
    (tester) async {
      _cache(days);
      await _open(tester);
      await _pullToRefresh(tester);
      expect(find.text('Plan 2020-05-20'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('trip_data_wanderlog:abc'), _tripJson(days));
    },
  );

  var attempts = 0;
  _testTrip(
    'a first load that fails can be retried',
    () async => ++attempts == 1
        ? throw http.ClientException('offline')
        : http.Response(_tripJson(days), 200),
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _open(tester);
      expect(
        find.text('Could not reach Wanderlog. Check your connection.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Plan 2020-05-20'), findsOneWidget);
    },
  );

  _testTrip(
    'a hanging request times out',
    () => Completer<http.Response>().future,
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _open(tester);
      await tester.pump(const Duration(seconds: 21));
      await tester.pump();
      expect(find.textContaining('took too long'), findsOneWidget);
    },
  );

  _testTrip(
    'opens on today and can jump back to it',
    () async => http.Response('', 500),
    (tester) async {
      final now = DateTime.now();
      final dates = [
        for (var i = -3; i <= 3; i++)
          DateTime(now.year, now.month, now.day + i)
              .toIso8601String()
              .substring(0, 10),
      ];
      _cache(dates);
      await _open(tester);
      expect(find.text('Plan ${dates[3]}'), findsOneWidget);
      expect(find.byTooltip('Go to today'), findsNothing);

      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Plan ${dates[4]}'), findsOneWidget);
      await tester.tap(find.byTooltip('Go to today'));
      await tester.pumpAndSettle();
      expect(find.text('Plan ${dates[3]}'), findsOneWidget);
    },
  );

  _testTrip(
    'fits a phone with large text while refreshing',
    () => Completer<http.Response>().future,
    (tester) async {
      tester.view
        ..physicalSize = const Size(360, 740)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _cache(days, age: const Duration(days: 30));
      await _open(tester, textScale: 2);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 21)); // Let the request expire
    },
  );
}
