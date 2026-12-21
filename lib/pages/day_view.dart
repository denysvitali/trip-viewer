import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:trip_viewer/models/amount.dart';
import 'package:trip_viewer/models/saved_trip.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/services/day_text_formatter.dart';
import 'package:trip_viewer/widgets/blocks/flight_block.dart';
import 'package:trip_viewer/widgets/blocks/hotel_block.dart';
import 'package:trip_viewer/widgets/blocks/note_block.dart';
import 'package:trip_viewer/widgets/blocks/place_block.dart';
import 'package:trip_viewer/widgets/blocks/transit_block.dart';
import 'package:trip_viewer/widgets/calendar_strip.dart';
import 'package:trip_viewer/widgets/text_container_widget.dart';
import 'package:url_launcher/url_launcher.dart';

EdgeInsets _pagePadding(BuildContext context) => EdgeInsets.fromLTRB(
      16,
      16,
      16,
      32 + MediaQuery.paddingOf(context).bottom,
    );

TransitType _getTransitType(String type) {
  switch (type) {
    case 'train':
      return TransitType.train;
    case 'bus':
      return TransitType.bus;
    default:
      return TransitType.other;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DayView
// ─────────────────────────────────────────────────────────────────────────────

class DayView extends StatefulWidget {
  final DateTime date;
  final Section section;
  final List<FlightBlock> flights;
  final List<PlaceBlock> hotels;
  final List<TransitBlock> transit;
  final Map<String, PlaceMetadata> placeMetadata;
  final Map<int, Expense> expensesById;
  final bool compactMode;
  final bool sortActivitiesByTime;
  final String tripTitle;
  final String tripId;
  final TripProvider provider;
  final Future<void> Function()? onRefresh;

  const DayView({
    super.key,
    required this.date,
    required this.section,
    required this.flights,
    required this.hotels,
    required this.transit,
    required this.placeMetadata,
    required this.expensesById,
    required this.tripTitle,
    required this.tripId,
    required this.provider,
    this.compactMode = false,
    this.sortActivitiesByTime = true,
    this.onRefresh,
  });

  @override
  State<DayView> createState() => _DayViewState();
}

class _DayViewState extends State<DayView> {
  static final _timePattern = RegExp(
    r'^\s*(\d{1,2}):(\d{2})(?:\s*([AaPp][Mm]))?',
  );

  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _timedItemKeys = {};

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool get _isEmpty =>
      widget.flights.isEmpty &&
      widget.hotels.isEmpty &&
      widget.transit.isEmpty &&
      widget.section.blocks.isEmpty &&
      widget.section.text == null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activityEntries = _activityEntries();

    return RefreshIndicator(
      onRefresh: widget.onRefresh ?? () => Future.value(),
      child: ListView(
        key: PageStorageKey('day-view-${widget.date}'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: _pagePadding(context),
        children: [
          _buildHeader(theme),
          if (!_isEmpty) _buildDaySummary(theme),
          if (widget.section.text != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextContainerWidget(textContainer: widget.section.text!),
            ),
          if (_isEmpty) _buildEmptyDay(theme),
          if (widget.flights.isNotEmpty) ...[
            _SectionLabel(label: 'Flights', icon: Icons.flight),
            ...widget.flights.indexed.map(
              (entry) {
                final (index, f) = entry;
                return Padding(
                  key: _targetKey(_flightTargetId(f, index)),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FlightBlockWidget(
                    flightBlock: f,
                    initiallyExpanded: false,
                    expense: widget.expensesById[f.expenseId],
                  ),
                );
              },
            ),
          ],
          if (widget.hotels.isNotEmpty) ...[
            _SectionLabel(label: 'Lodging', icon: Icons.hotel),
            ...widget.hotels.map(
              (h) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: HotelBlockWidget(
                  placeBlock: h,
                  metadata: widget.placeMetadata[h.place.placeId],
                  initiallyExpanded: false,
                  expense: widget.expensesById[h.expenseId],
                ),
              ),
            ),
          ],
          if (widget.transit.isNotEmpty) ...[
            _SectionLabel(label: 'Transit', icon: Icons.directions_transit),
            ...widget.transit.indexed.map(
              (entry) {
                final (index, t) = entry;
                return Padding(
                  key: _targetKey(_transitTargetId(t, index)),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TransitBlockWidget(
                    transitBlock: t,
                    transitType: _getTransitType(t.type),
                    initiallyExpanded: false,
                    expense: widget.expensesById[t.expenseId],
                  ),
                );
              },
            ),
          ],
          if (activityEntries.isNotEmpty) ...[
            _SectionLabel(label: 'Activities', icon: Icons.place),
            ...activityEntries.map((entry) {
              final index = entry.index;
              final b = entry.block;
              if (b is PlaceBlock) {
                return Padding(
                  key: _targetKey(_placeTargetId(b, index)),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: PlaceBlockWidget(
                    placeBlock: b,
                    metadata: widget.placeMetadata[b.place.placeId],
                    expense: widget.expensesById[b.expenseId],
                    compact: widget.compactMode,
                  ),
                );
              }
              if (b is NoteBlock) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: NoteBlockWidget(block: b),
                );
              }
              return const SizedBox.shrink();
            }),
          ],
        ],
      ),
    );
  }

  List<({int index, Block block})> _activityEntries() {
    final entries = widget.section.blocks.indexed
        .where((entry) => entry.$2 is PlaceBlock || entry.$2 is NoteBlock)
        .map((entry) => (index: entry.$1, block: entry.$2))
        .toList();

    if (!widget.sortActivitiesByTime) return entries;

    entries.sort((a, b) {
      final aTime = _activitySortTime(a.block);
      final bTime = _activitySortTime(b.block);

      if (aTime != null && bTime != null) {
        final timeOrder = _compareTimes(aTime, bTime);
        if (timeOrder != 0) return timeOrder;
      } else if (aTime != null) {
        return -1;
      } else if (bTime != null) {
        return 1;
      }

      return a.index.compareTo(b.index);
    });

    return entries;
  }

  TimeOfDay? _activitySortTime(Block block) {
    return block is PlaceBlock ? _parseTimeOfDay(block.startTime) : null;
  }

  Widget _buildDaySummary(ThemeData theme) {
    final nextItem = _nextTimedItem();
    final plannedSpend = _plannedSpendLabel();
    final summaryItems = <_DaySummaryItem>[
      if (widget.flights.isNotEmpty)
        _DaySummaryItem(
          icon: Icons.flight_takeoff,
          label: widget.flights.length == 1 ? 'Flight' : 'Flights',
          value: widget.flights.length.toString(),
        ),
      if (widget.transit.isNotEmpty)
        _DaySummaryItem(
          icon: Icons.directions_transit,
          label: 'Transit',
          value: widget.transit.length.toString(),
        ),
      if (widget.hotels.isNotEmpty)
        _DaySummaryItem(
          icon: Icons.hotel,
          label: 'Lodging',
          value: widget.hotels.length.toString(),
        ),
      if (_activityCount > 0)
        _DaySummaryItem(
          icon: Icons.place_outlined,
          label: _activityCount == 1 ? 'Stop' : 'Stops',
          value: _activityCount.toString(),
        ),
      if (plannedSpend != null)
        _DaySummaryItem(
          icon: Icons.receipt_long_outlined,
          label: 'Known spend',
          value: plannedSpend,
        ),
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      color: theme.colorScheme.surfaceContainerHighest.withAlpha(120),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: nextItem == null ? null : () => _activateNextItem(nextItem),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.route_outlined,
                      color: theme.colorScheme.onPrimaryContainer,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'At a glance',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          nextItem == null
                              ? 'No timed items yet'
                              : 'Next: ${nextItem.time} - ${nextItem.title}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (nextItem != null) ...[
                    const SizedBox(width: 8),
                    Icon(
                      nextItem.place == null
                          ? Icons.expand_more
                          : Icons.map_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ],
              ),
            ),
            if (summaryItems.isNotEmpty) ...[
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in summaryItems)
                      _DaySummaryChip(item: item),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  int get _activityCount => widget.section.blocks
      .where((block) => block is PlaceBlock && block.hotel == null)
      .length;

  _TimedSummaryItem? _nextTimedItem() {
    final items = <_TimedSummaryItem>[];

    for (final entry in widget.flights.indexed) {
      final (index, flight) = entry;
      final time = _parseTimeOfDay(flight.depart.time);
      if (time == null) continue;
      items.add(
        _TimedSummaryItem(
          time: flight.depart.time,
          sortTime: time,
          title:
              '${flight.flightInfo.flightNumber} to ${flight.arrive.airport.iata}',
          targetId: _flightTargetId(flight, index),
          place: flight.depart.airport.googlePlace,
        ),
      );
    }

    for (final entry in widget.transit.indexed) {
      final (index, transit) = entry;
      final rawTime = transit.depart.time;
      if (rawTime == null || rawTime.isEmpty) continue;
      final time = _parseTimeOfDay(rawTime);
      if (time == null) continue;
      items.add(
        _TimedSummaryItem(
          time: rawTime,
          sortTime: time,
          title: transit.arrive.place.name,
          targetId: _transitTargetId(transit, index),
          place: transit.depart.place,
        ),
      );
    }

    for (final entry in widget.section.blocks.indexed) {
      final (index, block) = entry;
      if (block is! PlaceBlock) continue;
      final rawTime = block.startTime;
      if (rawTime == null || rawTime.isEmpty) continue;
      final time = _parseTimeOfDay(rawTime);
      if (time == null) continue;
      items.add(_TimedSummaryItem(
        time: rawTime,
        sortTime: time,
        title: block.place.name,
        targetId: _placeTargetId(block, index),
        place: block.place,
      ));
    }

    if (items.isEmpty) return null;
    items.sort((a, b) => _compareTimes(a.sortTime, b.sortTime));

    if (_isSameDate(widget.date, DateTime.now())) {
      final now = TimeOfDay.now();
      for (final item in items) {
        if (_compareTimes(item.sortTime, now) >= 0) return item;
      }
      return items.last;
    }

    return items.first;
  }

  GlobalKey _targetKey(String targetId) {
    return _timedItemKeys.putIfAbsent(targetId, GlobalKey.new);
  }

  String _flightTargetId(FlightBlock flight, int index) {
    return 'flight-$index-${flight.depart.date}-${flight.depart.time}-${flight.flightInfo.flightNumber}';
  }

  String _transitTargetId(TransitBlock transit, int index) {
    return 'transit-$index-${transit.depart.time}-${transit.depart.place.placeId}-${transit.arrive.place.placeId}';
  }

  String _placeTargetId(PlaceBlock block, int index) {
    return 'place-$index-${block.startTime}-${block.place.placeId}';
  }

  TimeOfDay? _parseTimeOfDay(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final match = _timePattern.firstMatch(value);
    if (match == null) return null;
    var hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null) return null;
    final meridiem = match.group(3)?.toLowerCase();
    if (meridiem != null) {
      if (hour < 1 || hour > 12) return null;
      if (meridiem == 'am') {
        if (hour == 12) hour = 0;
      } else if (hour != 12) {
        hour += 12;
      }
    }
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  int _compareTimes(TimeOfDay a, TimeOfDay b) {
    return (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute);
  }

  bool _isSameDate(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  Future<void> _activateNextItem(_TimedSummaryItem item) async {
    if (item.place != null && await _openPlaceInMaps(item.place!)) return;
    await _scrollToTimedItem(item);
  }

  Future<bool> _openPlaceInMaps(GooglePlace place) async {
    final url = place.url;
    if (url != null && url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri != null &&
          await launchUrl(
            uri,
            mode: LaunchMode.externalApplication,
            webOnlyWindowName: '_blank',
          )) {
        return true;
      }
    }

    Uri? uri;
    if (place.placeId.isNotEmpty) {
      uri = Uri.https(
        'www.google.com',
        '/maps/search/',
        {
          'api': '1',
          'query': place.name,
          'query_place_id': place.placeId,
        },
      );
    } else {
      final query = [place.name, place.formattedAddress]
          .where((part) => part.isNotEmpty)
          .join(', ');
      if (query.isNotEmpty) {
        uri = Uri.https(
          'www.google.com',
          '/maps/search/',
          {'api': '1', 'query': query},
        );
      }
    }

    return uri != null &&
        await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
          webOnlyWindowName: '_blank',
        );
  }

  Future<void> _scrollToTimedItem(_TimedSummaryItem item) async {
    BuildContext? target() => _timedItemKeys[item.targetId]?.currentContext;

    // The list is lazy, so a distant item has no context until it is close to
    // the viewport. It is always below the summary card that was tapped.
    while (target() == null) {
      final position = _scrollController.position;
      if (position.pixels >= position.maxScrollExtent) return;
      _scrollController.jumpTo(
        (position.pixels + position.viewportDimension)
            .clamp(0.0, position.maxScrollExtent),
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final targetContext = target()!;
    if (!targetContext.mounted) return;
    await Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      alignment: 0.12,
    );
  }

  String? _plannedSpendLabel() {
    final expenseIds = <int>{};

    void addExpense(Block block) {
      final id = block.expenseId;
      if (id != null) expenseIds.add(id);
    }

    for (final flight in widget.flights) {
      addExpense(flight);
    }
    for (final hotel in widget.hotels) {
      addExpense(hotel);
    }
    for (final transit in widget.transit) {
      addExpense(transit);
    }
    for (final block in widget.section.blocks) {
      addExpense(block);
    }

    final totalsByCurrency = <String, double>{};
    for (final id in expenseIds) {
      final expense = widget.expensesById[id];
      if (expense == null) continue;
      final currency = expense.amount.currencyCode ?? '';
      totalsByCurrency[currency] =
          (totalsByCurrency[currency] ?? 0) + expense.amount.amount;
    }

    if (totalsByCurrency.isEmpty) return null;

    final labels = totalsByCurrency.entries.map((entry) {
      return Amount(amount: entry.value, currencyCode: entry.key).format();
    }).toList()
      ..sort();

    return labels.join(' + ');
  }

  Widget _buildHeader(ThemeData theme) {
    final today = DateTime.now();
    final isToday = widget.date.year == today.year &&
        widget.date.month == today.month &&
        widget.date.day == today.day;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      DateFormat('EEEE').format(widget.date),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (isToday) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Today',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  DateFormat('MMMM d, yyyy').format(widget.date),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (widget.section.heading.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      widget.section.heading,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.copy_outlined),
            tooltip: 'Copy day',
            onPressed: _copyDay,
          ),
        ],
      ),
    );
  }

  Future<void> _copyDay() async {
    final text = formatDayAsText(
      tripTitle: widget.tripTitle,
      tripId: widget.tripId,
      provider: widget.provider,
      date: widget.date,
      section: widget.section,
      flights: widget.flights,
      hotels: widget.hotels,
      transit: widget.transit,
      placeMetadata: widget.placeMetadata,
      expensesById: widget.expensesById,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Day copied to clipboard')),
    );
  }

  Widget _buildEmptyDay(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(
            Icons.wb_sunny_outlined,
            size: 56,
            color: theme.colorScheme.primary.withAlpha(80),
          ),
          const SizedBox(height: 12),
          Text(
            'Free day',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Nothing planned — enjoy exploring!',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant.withAlpha(160),
            ),
          ),
        ],
      ),
    );
  }
}

class _DaySummaryChip extends StatelessWidget {
  final _DaySummaryItem item;

  const _DaySummaryChip({required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(item.icon, size: 15, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text(
            item.value,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            item.label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _DaySummaryItem {
  final IconData icon;
  final String label;
  final String value;

  const _DaySummaryItem({
    required this.icon,
    required this.label,
    required this.value,
  });
}

class _TimedSummaryItem {
  final String time;
  final TimeOfDay sortTime;
  final String title;
  final String targetId;
  final GooglePlace? place;

  const _TimedSummaryItem({
    required this.time,
    required this.sortTime,
    required this.title,
    required this.targetId,
    this.place,
  });
}

class _SectionLabel extends StatelessWidget {
  final String label;
  final IconData icon;

  const _SectionLabel({required this.label, required this.icon});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// UnscheduledSectionView — displays sections without a date (wishlists, etc.)
// ─────────────────────────────────────────────────────────────────────────────

class UnscheduledSectionView extends StatefulWidget {
  final Section section;
  final Map<String, PlaceMetadata> placeMetadata;
  final Map<int, Expense> expensesById;
  final String tripTitle;
  final String tripId;
  final TripProvider provider;
  final Future<void> Function()? onRefresh;

  const UnscheduledSectionView({
    super.key,
    required this.section,
    required this.placeMetadata,
    required this.expensesById,
    required this.tripTitle,
    required this.tripId,
    required this.provider,
    this.onRefresh,
  });

  @override
  State<UnscheduledSectionView> createState() => _UnscheduledSectionViewState();
}

class _UnscheduledSectionViewState extends State<UnscheduledSectionView> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocks = widget.section.blocks;

    return RefreshIndicator(
      onRefresh: widget.onRefresh ?? () => Future.value(),
      child: ListView.builder(
        key: PageStorageKey(
            widget.key ?? 'unscheduled-${widget.section.heading}'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: _pagePadding(context),
        itemCount: blocks.length + 1,
        itemBuilder: (context, index) => index == 0
            ? _buildHeader(theme)
            : Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildBlock(blocks[index - 1]),
              ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  sectionIcon(widget.section.heading),
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.section.heading,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${widget.section.blocks.length} items',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy_outlined),
                tooltip: 'Copy section',
                onPressed: _copySection,
              ),
            ],
          ),
        ),
        if (widget.section.text != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextContainerWidget(textContainer: widget.section.text!),
          ),
      ],
    );
  }

  Widget _buildBlock(Block b) {
    if (b is PlaceBlock) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: PlaceBlockWidget(
          placeBlock: b,
          metadata: widget.placeMetadata[b.place.placeId],
          expense: widget.expensesById[b.expenseId],
        ),
      );
    }
    if (b is FlightBlock) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: FlightBlockWidget(
          flightBlock: b,
          initiallyExpanded: false,
          expense: widget.expensesById[b.expenseId],
        ),
      );
    }
    if (b is TransitBlock) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TransitBlockWidget(
          transitBlock: b,
          transitType: _getTransitType(b.type),
          initiallyExpanded: false,
          expense: widget.expensesById[b.expenseId],
        ),
      );
    }
    if (b is NoteBlock) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: NoteBlockWidget(block: b),
      );
    }
    return const SizedBox.shrink();
  }

  Future<void> _copySection() async {
    final text = formatUnscheduledSectionAsText(
      tripTitle: widget.tripTitle,
      tripId: widget.tripId,
      provider: widget.provider,
      section: widget.section,
      placeMetadata: widget.placeMetadata,
      expensesById: widget.expensesById,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Section copied to clipboard')),
    );
  }
}
