import 'package:flutter_test/flutter_test.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/models/trip_schedule.dart';

TripSchedule _schedule(List<Map<String, dynamic>> sections) => TripSchedule(
      TripPlanResponse.fromJson({
        'tripPlan': {
          'title': 'Trip',
          'itinerary': {'sections': sections},
        },
      }),
    );

Map<String, dynamic> _day(String date, [List<Map<String, dynamic>>? blocks]) =>
    {'date': date, 'blocks': blocks ?? []};

Map<String, dynamic> _place(String name, {Map<String, dynamic>? hotel}) => {
      'type': 'place',
      'place': {'name': name, 'place_id': name},
      'hotel': hotel,
    };

void main() {
  test('merges sections that share a date', () {
    final schedule = _schedule([
      _day('2026-05-18', [_place('A')]),
      _day('2026-05-18', [_place('B')]),
    ]);
    expect(schedule.days, hasLength(1));
    expect(schedule.days.single.section.blocks, hasLength(2));
  });

  test('hotels cover each night once, including across DST changes', () {
    final schedule = _schedule([
      _day('2026-10-24', [
        _place(
          'Hotel',
          hotel: {'checkIn': '2026-10-24', 'checkOut': '2026-10-28'},
        ),
      ]),
    ]);
    expect(schedule.days.map((d) => d.date), [
      for (var d = 24; d < 28; d++) DateTime(2026, 10, d),
    ]);
  });

  test('tolerates incomplete hotel and section dates', () {
    final schedule = _schedule([
      _day('not a date', [
        _place('No dates', hotel: {}),
        _place('No check-out', hotel: {'checkIn': '2026-05-19'}),
      ]),
      _day('2026-05-18'),
    ]);
    expect(schedule.unscheduled, hasLength(1));
    expect(schedule.days.last.date, DateTime(2026, 5, 19));
    expect(schedule.days.last.hotels.single.place.name, 'No check-out');
  });

  test('pageMatching follows the day, not the index', () {
    final old = _schedule([_day('2026-05-18'), _day('2026-05-19')]);
    final updated = _schedule([
      {
        'heading': 'Ideas',
        'blocks': [_place('A')],
      },
      _day('2026-05-17'),
      _day('2026-05-19'),
    ]);
    expect(updated.pageMatching(old, 1), 2);
    // May 18 is gone: next following day
    expect(updated.pageMatching(old, 0), 2);
    expect(_schedule([]).pageMatching(old, 1), 0);
  });

  test('relevantPage picks today, the next day, or the last one', () {
    final schedule = _schedule([_day('2026-05-18'), _day('2026-05-20')]);
    expect(schedule.relevantPage(DateTime(2026, 5, 1)), 0);
    expect(schedule.relevantPage(DateTime(2026, 5, 18, 23)), 0);
    expect(schedule.relevantPage(DateTime(2026, 5, 19)), 1);
    expect(schedule.relevantPage(DateTime(2026, 6, 1)), 1);
  });
}
