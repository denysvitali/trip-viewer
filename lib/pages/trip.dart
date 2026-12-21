import 'dart:async';
import 'dart:developer';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shimmer/shimmer.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:trip_viewer/models/saved_trip.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/models/trip_schedule.dart';
import 'package:trip_viewer/pages/budget.dart';
import 'package:trip_viewer/pages/day_view.dart';
import 'package:trip_viewer/pages/expenses.dart';
import 'package:trip_viewer/pages/map_view.dart';
import 'package:trip_viewer/pages/packing_list.dart';
import 'package:trip_viewer/pages/trip_info.dart';
import 'package:trip_viewer/services/trip_cache_service.dart';
import 'package:trip_viewer/services/trip_parser.dart';
import 'package:trip_viewer/services/trip_provider_service.dart';
import 'package:trip_viewer/services/trip_storage_service.dart';
import 'package:trip_viewer/widgets/calendar_strip.dart';

export 'package:trip_viewer/pages/day_view.dart' show DayView;

class TripPage extends StatefulWidget {
  final TripProvider provider;
  final String tripId;
  final String? tripTitle;

  const TripPage({
    super.key,
    this.provider = TripProvider.wanderlog,
    required this.tripId,
    this.tripTitle,
  });

  @override
  State<TripPage> createState() => TripPageState();
}

class TripPageState extends State<TripPage> {
  static const _sortActivitiesByTimeKey = 'sort_activities_by_time';

  TripSchedule? _schedule;
  String? _error;
  DateTime? _lastFetchTime;
  bool _compactMode = false;
  bool _sortActivitiesByTime = true;

  PageController _pageController = PageController(keepPage: false);

  // Notifiers rather than setState: these change on every swipe or refresh and
  // must not rebuild the day pages.
  final _currentPage = ValueNotifier<int>(0);
  final _isRefreshing = ValueNotifier<bool>(false);

  Future<void>? _pendingRefresh;
  bool _reportRefreshFailure = false;

  @override
  void initState() {
    super.initState();
    _loadDisplayPreferences();
    _loadTrip();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _currentPage.dispose();
    _isRefreshing.dispose();
    super.dispose();
  }

  Future<void> _loadDisplayPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final sortByTime = prefs.getBool(_sortActivitiesByTimeKey) ?? true;
    if (!mounted || sortByTime == _sortActivitiesByTime) return;
    setState(() => _sortActivitiesByTime = sortByTime);
  }

  Future<void> _toggleSortActivitiesByTime() async {
    final value = !_sortActivitiesByTime;
    setState(() => _sortActivitiesByTime = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_sortActivitiesByTimeKey, value);
  }

  /// Stale-while-revalidate: show cached data immediately, refresh if expired.
  Future<void> _loadTrip() async {
    final transaction = _startTransaction('TripPage load');
    CachedTrip? cached;
    try {
      cached = await _runSpan(
        transaction,
        'cache.read',
        'Read cached trip data',
        () => TripCacheService.getCachedTrip(widget.provider, widget.tripId),
      );
      transaction.setData('cache.hit', cached != null);
      if (cached != null) {
        _showPlan(cached.plan, cached.fetchedAt);
        // Awaited so that it can't interleave with the metadata update of a
        // refresh. Without a cached trip that update records the access too.
        await TripStorageService.updateLastAccessed(
          widget.provider,
          widget.tripId,
        );
      }
    } catch (e, stackTrace) {
      transaction.throwable = e;
      _reportError(e, stackTrace);
    } finally {
      unawaited(_finishTransaction(transaction));
    }
    if (mounted && (cached == null || cached.isStale)) await _refresh();
  }

  /// Fetches the trip, joining a refresh that is already running. Never throws;
  /// failures are shown when [userInitiated] or when there is no trip to show.
  Future<void> _refresh({bool userInitiated = false}) {
    _reportRefreshFailure |= userInitiated;
    return _pendingRefresh ??= _fetchTrip().whenComplete(() {
      _pendingRefresh = null;
      _reportRefreshFailure = false;
    });
  }

  Future<void> _fetchTrip() async {
    _isRefreshing.value = true;
    final transaction = _startTransaction('TripPage refresh');
    try {
      final trip = await _runSpan(
        transaction,
        'http.client',
        'Fetch and parse trip from provider',
        () => TripProviderService.fetchTrip(
          provider: widget.provider,
          tripId: widget.tripId,
        ),
      );
      _showPlan(trip.plan, DateTime.now());
      await _runSpan(
        transaction,
        'cache.write',
        'Store fetched trip',
        () => _storeTrip(trip),
      );
    } catch (e, stackTrace) {
      transaction.throwable = e;
      _reportError(e, stackTrace);
      if (mounted) {
        final message = e is TripFetchException
            ? e.message
            : 'Something went wrong while loading the trip.';
        if (_schedule == null) {
          setState(() => _error = message);
        } else if (_reportRefreshFailure) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
        }
      }
    } finally {
      unawaited(_finishTransaction(transaction));
      if (mounted) _isRefreshing.value = false;
    }
  }

  /// The trip is already on screen here, so a storage failure is only reported.
  Future<void> _storeTrip(TripPayload trip) async {
    try {
      await TripCacheService.cacheTrip(
        widget.provider,
        widget.tripId,
        trip.json,
      );
      await TripStorageService.updateTripMetadata(
        widget.provider,
        widget.tripId,
        trip.plan,
      );
    } catch (e, stackTrace) {
      _reportError(e, stackTrace);
    }
  }

  /// Swaps in [plan], staying on the day the user is looking at.
  void _showPlan(TripPlanResponse plan, DateTime? fetchedAt) {
    if (!mounted) return;
    final previous = _schedule;
    final schedule = TripSchedule(plan);
    final page = previous == null
        ? schedule.relevantPage(DateTime.now())
        : schedule.pageMatching(previous, _currentPage.value);

    if (previous == null || page != _currentPage.value) {
      // A fresh controller opens directly on the right page, whereas jumping
      // after the rebuild would flash the wrong day for a frame.
      final oldController = _pageController;
      _pageController = PageController(initialPage: page, keepPage: false);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => oldController.dispose(),
      );
    }

    setState(() {
      _schedule = schedule;
      _lastFetchTime = fetchedAt;
      _error = null;
    });
    _currentPage.value = page;
  }

  void _goToPage(int page) {
    if (!_pageController.hasClients) return;
    // Animating builds every day on the way, so only do it for close ones.
    if ((page - _currentPage.value).abs() > 2) {
      _pageController.jumpToPage(page);
    } else {
      _pageController.animateToPage(
        page,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _open(WidgetBuilder builder) {
    Navigator.push(context, MaterialPageRoute<void>(builder: builder));
  }

  void _reportError(Object e, StackTrace stackTrace) {
    log('Trip ${widget.tripId}: $e', stackTrace: stackTrace);
    unawaited(Sentry.captureException(e, stackTrace: stackTrace));
  }

  ISentrySpan _startTransaction(String name) {
    return Sentry.startTransaction(name, 'trip.load', bindToScope: true)
      ..setTag('trip.provider', widget.provider.name)
      ..setData('trip.id_length', widget.tripId.length);
  }

  Future<void> _finishTransaction(ISentrySpan transaction) {
    return transaction.finish(
      status: transaction.throwable == null
          ? const SpanStatus.ok()
          : const SpanStatus.internalError(),
    );
  }

  Future<T> _runSpan<T>(
    ISentrySpan parentSpan,
    String operation,
    String description,
    Future<T> Function() callback,
  ) async {
    final span = parentSpan.startChild(
      operation,
      description: description,
    );
    try {
      final result = await callback();
      await span.finish(status: const SpanStatus.ok());
      return result;
    } catch (e) {
      span
        ..throwable = e
        ..status = const SpanStatus.internalError();
      await span.finish(status: span.status);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final schedule = _schedule;
    if (schedule == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.tripTitle ?? (_error == null ? 'Loading...' : 'Trip'),
          ),
        ),
        body: _error == null ? _buildLoadingSkeleton() : _buildError(_error!),
      );
    }

    return Scaffold(
      appBar: _buildAppBar(schedule),
      body: schedule.pageCount == 0
          ? _buildEmptyTrip()
          : PageView.builder(
              key: ObjectKey(_pageController),
              controller: _pageController,
              onPageChanged: (page) => _currentPage.value = page,
              itemCount: schedule.pageCount,
              itemBuilder: (context, index) => _buildPage(schedule, index),
            ),
    );
  }

  Widget _buildPage(TripSchedule schedule, int index) {
    final key = ValueKey(schedule.pageKeys[index]);
    final title = schedule.response.tripPlan.title;
    Future<void> onRefresh() => _refresh(userInitiated: true);

    if (index < schedule.unscheduled.length) {
      return UnscheduledSectionView(
        key: key,
        section: schedule.unscheduled[index],
        placeMetadata: schedule.placeMetadata,
        expensesById: schedule.expensesById,
        tripTitle: title,
        tripId: widget.tripId,
        provider: widget.provider,
        onRefresh: onRefresh,
      );
    }

    final day = schedule.days[index - schedule.unscheduled.length];
    return DayView(
      key: key,
      date: day.date,
      section: day.section,
      flights: day.flights,
      hotels: day.hotels,
      transit: day.transit,
      placeMetadata: schedule.placeMetadata,
      expensesById: schedule.expensesById,
      compactMode: _compactMode,
      sortActivitiesByTime: _sortActivitiesByTime,
      tripTitle: title,
      tripId: widget.tripId,
      provider: widget.provider,
      onRefresh: onRefresh,
    );
  }

  PreferredSizeWidget _buildAppBar(TripSchedule schedule) {
    final theme = Theme.of(context);
    final tripPlan = schedule.response.tripPlan;
    final subtitle = [
      if (schedule.days.isNotEmpty)
        _formatDateRange(schedule.days.first.date, schedule.days.last.date),
      if (_lastFetchTime != null) 'Updated ${timeago.format(_lastFetchTime!)}',
    ].join(' · ');

    return AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tripPlan.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (subtitle.isNotEmpty)
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
        ],
      ),
      actions: [
        ValueListenableBuilder<int>(
          valueListenable: _currentPage,
          builder: (context, page, _) {
            final todayPage = schedule.pageOfDate(DateTime.now());
            if (todayPage == null || todayPage == page) {
              return const SizedBox.shrink();
            }
            return IconButton(
              icon: const Icon(Icons.today),
              tooltip: 'Go to today',
              onPressed: () => _goToPage(todayPage),
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.map_outlined),
          tooltip: 'Map View',
          onPressed: () => _open((_) => MapView(tripPlan: tripPlan)),
        ),
        PopupMenuButton<VoidCallback>(
          onSelected: (action) => action(),
          itemBuilder: (context) => [
            _menuItem(
              _compactMode
                  ? Icons.view_agenda_outlined
                  : Icons.format_list_bulleted,
              _compactMode ? 'Comfortable mode' : 'Compact mode',
              () => setState(() => _compactMode = !_compactMode),
            ),
            _menuItem(
              _sortActivitiesByTime
                  ? Icons.format_list_numbered
                  : Icons.schedule,
              _sortActivitiesByTime
                  ? 'Use itinerary order'
                  : 'Sort activities by time',
              () => unawaited(_toggleSortActivitiesByTime()),
            ),
            const PopupMenuDivider(),
            _menuItem(
              Icons.info_outline,
              'Trip Info',
              () => _open(
                (_) => TripInfoPage(
                  provider: widget.provider,
                  tripId: widget.tripId,
                  plan: schedule.response,
                  lastFetchTime: _lastFetchTime,
                ),
              ),
            ),
            _menuItem(
              Icons.checklist,
              'Packing List',
              () => _open(
                (_) =>
                    PackingListPage(tripPlan: tripPlan, tripId: widget.tripId),
              ),
            ),
            _menuItem(
              Icons.account_balance_wallet,
              'Budget',
              () => _open(
                (_) => BudgetPage(budget: tripPlan.itinerary.budget),
              ),
            ),
            _menuItem(
              Icons.receipt_long,
              'Expenses',
              () => _open((_) => ExpensesPage(expenses: tripPlan.expenses)),
            ),
          ],
        ),
      ],
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(CalendarStrip.heightOf(context) + 16),
        child: Column(
          children: [
            SizedBox(
              height: 2,
              child: ValueListenableBuilder<bool>(
                valueListenable: _isRefreshing,
                builder: (context, refreshing, _) => refreshing
                    ? const LinearProgressIndicator(
                        minHeight: 2,
                        semanticsLabel: 'Refreshing trip',
                      )
                    : const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 4),
            CalendarStrip(
              dates: [for (final day in schedule.days) day.date],
              unscheduledSections: schedule.unscheduled,
              selectedIndex: _currentPage,
              onSelected: _goToPage,
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<VoidCallback> _menuItem(
    IconData icon,
    String label,
    VoidCallback action,
  ) {
    return PopupMenuItem(
      value: action,
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        contentPadding: EdgeInsets.zero,
      ),
    );
  }

  String _formatDateRange(DateTime start, DateTime end) {
    final full = DateFormat('MMM d, yyyy');
    if (start == end) return full.format(start);
    if (start.year != end.year) {
      return '${full.format(start)} – ${full.format(end)}';
    }
    final endLabel =
        DateFormat(start.month == end.month ? 'd, yyyy' : 'MMM d, yyyy')
            .format(end);
    return '${DateFormat('MMM d').format(start)} – $endLabel';
  }

  Widget _buildEmptyTrip() {
    return _buildMessage(
      icon: Icons.event_note_outlined,
      title: 'Nothing planned yet',
      message: 'Days and places added to this trip will show up here.',
      buttonLabel: 'Refresh',
      onPressed: () => _refresh(userInitiated: true),
    );
  }

  Widget _buildError(String message) {
    return _buildMessage(
      icon: Icons.cloud_off_outlined,
      title: 'Could not load trip',
      message: message,
      buttonLabel: 'Retry',
      onPressed: () {
        setState(() => _error = null);
        _refresh();
      },
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required String title,
    required String message,
    required String buttonLabel,
    required VoidCallback onPressed,
  }) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Icon(icon, size: 56, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onPressed,
              icon: const Icon(Icons.refresh),
              label: Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton() {
    return Shimmer.fromColors(
      baseColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      highlightColor: Theme.of(context).colorScheme.surface,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Calendar skeleton
          Container(
            height: 60,
            margin: const EdgeInsets.only(bottom: 24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          // Day header skeleton
          Container(
            height: 20,
            width: 100,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Container(
            height: 28,
            width: 200,
            margin: const EdgeInsets.only(bottom: 24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          // Card skeletons
          for (int i = 0; i < 4; i++)
            Container(
              height: 120,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
            ),
        ],
      ),
    );
  }
}
