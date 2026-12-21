import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trip_viewer/models/saved_trip.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/pages/day_view.dart';

PlaceBlock _place(String name, {String? startTime}) => PlaceBlock(
      // Without a name or id there is no maps link, so tapping the summary
      // scrolls to the place instead.
      place: GooglePlace(
        formattedAddress: '',
        name: name,
        photos: null,
        url: null,
        placeId: '',
      ),
      hotel: null,
      startTime: startTime,
      endTime: null,
      description: null,
    );

void main() {
  testWidgets('summary scrolls to a next item that is not built yet',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DayView(
            date: DateTime(2020, 5, 18),
            section: Section(
              heading: '',
              date: '2020-05-18',
              blocks: [
                for (var i = 0; i < 60; i++) _place('Place $i'),
                _place('', startTime: '09:41'),
              ],
            ),
            flights: const [],
            hotels: const [],
            transit: const [],
            placeMetadata: const {},
            expensesById: const {},
            sortActivitiesByTime: false,
            tripTitle: 'Trip',
            tripId: 'abc',
            provider: TripProvider.wanderlog,
          ),
        ),
      ),
    );
    expect(find.text('Place 59'), findsNothing);

    await tester.tap(find.text('At a glance'));
    await tester.pumpAndSettle();
    expect(find.text('Place 59').hitTestable(), findsOneWidget);
  });
}
