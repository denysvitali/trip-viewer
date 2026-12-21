import 'package:trip_viewer/models/trip_plan.dart';

/// Everything shown on the page of a single calendar day.
class TripDay {
  final DateTime date;
  final Section section;
  final List<FlightBlock> flights = [];
  final List<PlaceBlock> hotels = [];
  final List<TransitBlock> transit = [];

  TripDay({required this.date, required this.section});

  String get key => 'day-${date.year}-${date.month}-${date.day}';
}

/// View of a [TripPlanResponse] organised by page: undated sections first, then
/// one page per day. Built once per fetched plan so widgets only do lookups.
class TripSchedule {
  final TripPlanResponse response;
  final List<Section> unscheduled;
  final List<TripDay> days;
  final Map<String, PlaceMetadata> placeMetadata;
  final Map<int, Expense> expensesById;

  /// Identity of every page; stable across refreshes, unlike page indexes.
  final List<String> pageKeys;

  TripSchedule._({
    required this.response,
    required this.unscheduled,
    required this.days,
    required this.placeMetadata,
    required this.expensesById,
  }) : pageKeys = [
          ..._sectionKeys(unscheduled),
          for (final day in days) day.key,
        ];

  factory TripSchedule(TripPlanResponse response) {
    final plan = response.tripPlan;
    final unscheduled = <Section>[];
    final sectionsByDate = <DateTime, Section>{};
    final flights = <DateTime, List<FlightBlock>>{};
    final hotels = <DateTime, List<PlaceBlock>>{};
    final transit = <DateTime, List<TransitBlock>>{};

    for (final section in plan.itinerary.sections) {
      final date = _parseDay(section.date);
      if (date != null) {
        final existing = sectionsByDate[date];
        sectionsByDate[date] =
            existing == null ? section : _merge(existing, section);
      } else if (section.blocks.isNotEmpty) {
        unscheduled.add(section);
      }

      for (final block in section.blocks) {
        if (block is FlightBlock) {
          for (final day in _travelDays(block.depart.date, block.arrive.date)) {
            flights.putIfAbsent(day, () => []).add(block);
          }
        } else if (block is TransitBlock) {
          for (final day in _travelDays(block.depart.date, block.arrive.date)) {
            transit.putIfAbsent(day, () => []).add(block);
          }
        } else if (block is PlaceBlock && block.hotel != null) {
          for (final day in _hotelNights(block.hotel!)) {
            hotels.putIfAbsent(day, () => []).add(block);
          }
        }
      }
    }

    final dates = {
      ...sectionsByDate.keys,
      ...flights.keys,
      ...hotels.keys,
      ...transit.keys,
    }.toList()
      ..sort();

    return TripSchedule._(
      response: response,
      unscheduled: unscheduled,
      days: [
        for (final date in dates)
          TripDay(
            date: date,
            section: sectionsByDate[date] ??
                Section(heading: '', date: date.toString(), blocks: const []),
          )
            ..flights.addAll(flights[date] ?? const [])
            ..hotels.addAll(hotels[date] ?? const [])
            ..transit.addAll(
              (transit[date] ?? [])
                ..sort(
                  (a, b) => (a.depart.time ?? '00:00')
                      .compareTo(b.depart.time ?? '00:00'),
                ),
            ),
      ],
      placeMetadata: {
        for (final p in response.resources.placeMetadata) p.placeId: p,
      },
      expensesById: {for (final e in plan.expenses) e.id: e},
    );
  }

  int get pageCount => pageKeys.length;

  /// Page for [date], or null when it is not part of the trip.
  int? pageOfDate(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final index = days.indexWhere((d) => d.date == day);
    return index == -1 ? null : unscheduled.length + index;
  }

  /// Today or the next upcoming day, falling back to the last day.
  int relevantPage(DateTime now) => _pageOnOrAfter(now);

  /// Where [page] of [previous] lives in this schedule. If that page is gone,
  /// picks the nearest following day, or the closest valid index.
  int pageMatching(TripSchedule previous, int page) {
    if (pageCount == 0) return 0;
    if (page >= 0 && page < previous.pageCount) {
      final match = pageKeys.indexOf(previous.pageKeys[page]);
      if (match != -1) return match;

      final dayIndex = page - previous.unscheduled.length;
      if (dayIndex >= 0) return _pageOnOrAfter(previous.days[dayIndex].date);
    }
    return page.clamp(0, pageCount - 1);
  }

  int _pageOnOrAfter(DateTime date) {
    if (days.isEmpty) return 0;
    final day = DateTime(date.year, date.month, date.day);
    final index = days.indexWhere((d) => !d.date.isBefore(day));
    return unscheduled.length + (index == -1 ? days.length - 1 : index);
  }

  static List<String> _sectionKeys(List<Section> sections) {
    final seen = <String, int>{};
    return [
      for (final section in sections)
        'section-${section.heading}-'
            '${seen.update(section.heading, (n) => n + 1, ifAbsent: () => 0)}',
    ];
  }

  static Section _merge(Section a, Section b) {
    final ops = [
      ...?a.text?.ops,
      if (a.text != null && b.text != null) TextOps(insert: '\n'),
      ...?b.text?.ops,
    ];
    return Section(
      heading: {a.heading, b.heading}.where((h) => h.isNotEmpty).join(' · '),
      date: a.date,
      blocks: [...a.blocks, ...b.blocks],
      text: ops.isEmpty ? null : TextContainer(ops: ops),
    );
  }

  static Set<DateTime> _travelDays(String depart, String arrive) =>
      {_parseDay(depart), _parseDay(arrive)}.nonNulls.toSet();

  static Iterable<DateTime> _hotelNights(Hotel hotel) sync* {
    final checkIn = _parseDay(hotel.checkIn);
    if (checkIn == null) return;
    final checkOut = _parseDay(hotel.checkOut);
    if (checkOut == null) {
      yield checkIn;
      return;
    }
    // Calendar arithmetic, not Duration: days are not always 24 hours long.
    for (var day = checkIn;
        day.isBefore(checkOut);
        day = DateTime(day.year, day.month, day.day + 1)) {
      yield day;
    }
  }

  static DateTime? _parseDay(String? value) {
    final parsed = value == null ? null : DateTime.tryParse(value);
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }
}
