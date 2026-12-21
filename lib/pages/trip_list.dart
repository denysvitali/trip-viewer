import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:trip_viewer/models/saved_trip.dart';
import 'package:trip_viewer/services/trip_storage_service.dart';
import 'package:trip_viewer/services/trip_provider_service.dart';
import 'package:trip_viewer/pages/trip.dart';
import 'package:trip_viewer/widgets/place_image.dart';

class TripListPage extends StatefulWidget {
  const TripListPage({super.key});

  @override
  State<TripListPage> createState() => _TripListPageState();
}

class _TripListPageState extends State<TripListPage> {
  List<SavedTrip> _trips = [];
  bool _isLoading = true;
  bool _didRunLegacyMigration = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadTrips(migrateLegacyTrip: true));
    });
  }

  Future<void> _loadTrips({bool migrateLegacyTrip = false}) async {
    if (migrateLegacyTrip && !_didRunLegacyMigration) {
      await TripStorageService.migrateLegacyTripId();
      _didRunLegacyMigration = true;
    }
    final trips = await TripStorageService.getSavedTrips();
    if (mounted) {
      setState(() {
        _trips = trips;
        _isLoading = false;
      });
    }
  }

  Future<void> _showAddTripDialog() async {
    final reference = await showDialog<TripImportReference>(
      context: context,
      builder: (context) => const _ImportTripDialog(),
    );
    if (reference == null) return;

    final trip = await TripStorageService.addTrip(
      reference.tripId,
      provider: reference.provider,
    );
    await _loadTrips();
    if (mounted) _openTrip(trip);
  }

  void _openTrip(SavedTrip trip) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => TripPage(
          provider: trip.provider,
          tripId: trip.tripId,
          tripTitle: trip.title,
        ),
      ),
    ).then((_) => _loadTrips());
  }

  Future<void> _deleteTrip(SavedTrip trip) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove Trip'),
        content: Text(
          'Remove "${trip.title ?? trip.tripId}" and its cached data?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await TripStorageService.removeTrip(trip.provider, trip.tripId);
      await _loadTrips();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Trips'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () {
              Navigator.pushNamed(context, '/settings');
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _trips.isEmpty
              ? _buildEmptyState()
              : _buildTripList(),
      // The empty state has its own import button.
      floatingActionButton: _trips.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _showAddTripDialog,
              icon: const Icon(Icons.add),
              label: const Text('Import Trip'),
            ),
    );
  }

  Widget _buildEmptyState() {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.luggage_outlined,
                size: 56,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'No trips yet',
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Paste a trip link to see its itinerary here',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _showAddTripDialog,
              icon: const Icon(Icons.add),
              label: const Text('Import your first trip'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTripList() {
    const minCardWidth = 340.0;
    const maxContentWidth = 1200.0;
    const spacing = 12.0;

    return RefreshIndicator(
      onRefresh: _loadTrips,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final contentWidth =
              math.min(constraints.maxWidth - 32, maxContentWidth);
          final columns = ((contentWidth + spacing) / (minCardWidth + spacing))
              .floor()
              .clamp(1, 3);
          final sidePadding = (constraints.maxWidth - contentWidth) / 2;

          // Rows instead of a grid, so that cards can be as tall as they need.
          return ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(sidePadding, 8, sidePadding, 88),
            itemCount: (_trips.length / columns).ceil(),
            itemBuilder: (context, row) => Padding(
              padding: const EdgeInsets.only(bottom: spacing),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var column = 0; column < columns; column++) ...[
                    if (column > 0) const SizedBox(width: spacing),
                    Expanded(
                      child: _buildTripCard(
                        row * columns + column,
                        alwaysShowCover: columns > 1,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTripCard(int index, {required bool alwaysShowCover}) {
    if (index >= _trips.length) return const SizedBox.shrink();
    final trip = _trips[index];
    return _TripCard(
      key: ValueKey(trip.cacheKey),
      trip: trip,
      alwaysShowCover: alwaysShowCover,
      onTap: () => _openTrip(trip),
      onDelete: () => _deleteTrip(trip),
    );
  }
}

/// Owns its text controller, so that it outlives the closing animation.
class _ImportTripDialog extends StatefulWidget {
  const _ImportTripDialog();

  @override
  State<_ImportTripDialog> createState() => _ImportTripDialogState();
}

class _ImportTripDialogState extends State<_ImportTripDialog> {
  final _controller = TextEditingController();
  var _provider = TripProvider.wanderlog;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final reference = TripProviderService.parseImport(
      provider: _provider,
      input: _controller.text,
    );
    if (reference.tripId.isEmpty) {
      setState(() => _error = 'Enter a valid trip ID or URL');
      return;
    }
    Navigator.pop(context, reference);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Import Trip'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<TripProvider>(
            initialValue: _provider,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Provider'),
            items: [
              for (final client in TripProviderService.providers)
                DropdownMenuItem(
                  value: client.provider,
                  child: Text(client.displayName),
                ),
            ],
            onChanged: (provider) {
              if (provider != null) setState(() => _provider = provider);
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: 'Trip ID or URL',
              hintText: 'e.g. vevtulccsc',
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            // Unlike onSubmitted, this keeps the focus on invalid input.
            onEditingComplete: _submit,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Import')),
      ],
    );
  }
}

class _TripCard extends StatelessWidget {
  final SavedTrip trip;
  final bool alwaysShowCover;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _TripCard({
    super.key,
    required this.trip,
    required this.alwaysShowCover,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imageKey = trip.firstImageKey;
    final showCover = imageKey != null || alwaysShowCover;
    final placeCount = trip.placeCount ?? 0;
    final dateRange = _dateRange();
    final status = _status();

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showCover)
              SizedBox(
                height: 140,
                width: double.infinity,
                child: CoverImage(
                  url: imageKey == null ? null : getImageUrlById(imageKey),
                  icon: Icons.travel_explore,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 4, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!showCover) ...[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.travel_explore,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trip.title ?? trip.tripId,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (dateRange != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              dateRange,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'Trip options',
                    onSelected: (action) => action(),
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: onDelete,
                        child: const Row(
                          children: [
                            Icon(Icons.delete_outline, size: 20),
                            SizedBox(width: 8),
                            Text('Remove'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (status != null)
                    _InfoChip(icon: Icons.event_outlined, label: status),
                  if (placeCount > 0)
                    _InfoChip(
                      icon: Icons.place_outlined,
                      label: placeCount == 1 ? '1 place' : '$placeCount places',
                    ),
                  _InfoChip(
                    icon: Icons.cloud_outlined,
                    label: trip.provider.displayName,
                  ),
                  Text(
                    'Opened ${timeago.format(
                      DateTime.fromMillisecondsSinceEpoch(trip.lastAccessedAt),
                    )}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Whether the trip is ongoing or coming up; null for past trips.
  String? _status() {
    final start = DateTime.tryParse(trip.startDate ?? '');
    final end = DateTime.tryParse(trip.endDate ?? '');
    if (start == null || end == null) return null;
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final daysLeft = DateTime.utc(start.year, start.month, start.day)
        .difference(today)
        .inDays;
    if (daysLeft == 1) return 'Tomorrow';
    if (daysLeft > 1) return 'In $daysLeft days';
    final isOver = DateTime.utc(end.year, end.month, end.day).isBefore(today);
    return isOver ? null : 'Happening now';
  }

  String? _dateRange() {
    final start = DateTime.tryParse(trip.startDate ?? '');
    final end = DateTime.tryParse(trip.endDate ?? '');
    if (start == null || end == null) return null;
    final monthDay = DateFormat('MMM d');
    final full = DateFormat('MMM d, yyyy');
    if (start == end) return full.format(start);
    if (start.year != end.year) {
      return '${full.format(start)} - ${full.format(end)}';
    }
    if (start.month != end.month) {
      return '${monthDay.format(start)} - ${full.format(end)}';
    }
    return '${monthDay.format(start)} - ${DateFormat('d, yyyy').format(end)}';
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _InfoChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer.withAlpha(120),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.onSecondaryContainer),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
