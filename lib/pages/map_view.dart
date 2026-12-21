import 'dart:async';
import 'dart:developer';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:url_launcher/url_launcher.dart';

class MapView extends StatefulWidget {
  final TripPlan tripPlan;

  const MapView({super.key, required this.tripPlan});

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  static const _animationDuration = Duration(milliseconds: 500);
  static final _dayFormat = DateFormat('EEE d');

  late final MapItinerary _itinerary = MapItinerary.fromPlan(widget.tripPlan);
  late final MapSceneRenderer _renderer = MapSceneRenderer(
    onError: () => _showErrorSnackbar('Could not update the map.'),
  );

  MapLibreMapController? _mapController;
  _OpenFreeMapStyle? _mapStyle;
  bool _mapReady = false;
  bool _showPoints = true;
  bool _showTripLine = true;
  bool _show3dBuildings = true;
  bool _myLocationEnabled = false;
  bool _isLocatingUser = false;

  DateTime? _selectedDay;
  late List<MapPlace> _visiblePlaces = _itinerary.places;
  late List<LatLng> _visiblePoints = _pointsOf(_visiblePlaces);
  int _selectedIndex = -1;

  MapPlace? get _selectedPlace =>
      _selectedIndex == -1 ? null : _visiblePlaces[_selectedIndex];

  static List<LatLng> _pointsOf(List<MapPlace> places) =>
      [for (final place in places) place.point];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Only picks the initial style: later choices belong to the user.
    _mapStyle ??= Theme.of(context).brightness == Brightness.dark
        ? _OpenFreeMapStyle.dark
        : _OpenFreeMapStyle.bright;
  }

  @override
  void dispose() {
    _renderer.detach();
    super.dispose();
  }

  void _syncMap() {
    unawaited(
      _renderer.render(
        MapScene(
          markers: _showPoints ? _visiblePlaces : const [],
          route: _showTripLine && _visiblePoints.length > 1
              ? _visiblePoints
              : const [],
          selectedKey: _selectedPlace?.key,
          show3dBuildings: _show3dBuildings,
        ),
      ),
    );
  }

  void _onMapCreated(MapLibreMapController controller) {
    _mapController = controller;
    controller.onCircleTapped.add((circle) => _handleMarkerTap(circle.id));
    // The number is drawn above its circle and can receive the tap instead.
    controller.onSymbolTapped.add((symbol) => _handleMarkerTap(symbol.id));
  }

  void _onStyleLoaded(_OpenFreeMapStyle style) {
    final controller = _mapController;
    // A map that was replaced by a style switch may still report back.
    if (!mounted || controller == null || style != _mapStyle) return;
    setState(() => _mapReady = true);
    _renderer.attach(controller);
    _syncMap();
    _fitVisiblePlaces();
  }

  void _selectDay(DateTime? day) {
    if (day == _selectedDay) return;
    setState(() {
      _selectedDay = day;
      _visiblePlaces = _itinerary.placesOn(day);
      _visiblePoints = _pointsOf(_visiblePlaces);
      _selectedIndex = -1;
    });
    _syncMap();
    _fitVisiblePlaces();
  }

  void _toggleTripLine() {
    setState(() => _showTripLine = !_showTripLine);
    _syncMap();
  }

  void _togglePoints() {
    setState(() {
      _showPoints = !_showPoints;
      _selectedIndex = -1;
    });
    _syncMap();
  }

  void _toggle3dBuildings() {
    setState(() => _show3dBuildings = !_show3dBuildings);
    _syncMap();
  }

  void _setMapStyle(_OpenFreeMapStyle style) {
    if (_mapStyle == style) return;
    _renderer.detach();
    setState(() {
      _mapStyle = style;
      _mapController = null;
      _mapReady = false;
      _selectedIndex = -1;
    });
  }

  void _handleMarkerTap(String annotationId) {
    final key = _renderer.placeKeyFor(annotationId);
    if (key == null) return;
    final index = _visiblePlaces.indexWhere((place) => place.key == key);
    if (index != -1) _selectIndex(index, zoom: false);
  }

  void _selectIndex(int index, {bool zoom = true}) {
    if (_selectedIndex != index) {
      setState(() => _selectedIndex = index);
      _syncMap();
    }
    if (zoom && index != -1) {
      _moveCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: _visiblePoints[index], zoom: 15, tilt: 45),
        ),
      );
    }
  }

  void _moveCamera(CameraUpdate update) {
    final controller = _mapController;
    if (!_mapReady || controller == null || controller.isDisposed) return;
    unawaited(
      controller
          .animateCamera(update, duration: _animationDuration)
          .then<void>((_) {}, onError: (Object e) {
        log('Error moving camera: $e');
      }),
    );
  }

  void _fitVisiblePlaces() {
    if (_visiblePoints.isEmpty) return;
    if (_visiblePoints.length == 1) {
      _moveCamera(CameraUpdate.newLatLngZoom(_visiblePoints.first, 14));
      return;
    }

    // Keep room for the overlays without squeezing the map on short screens.
    final height = MediaQuery.sizeOf(context).height;
    _moveCamera(
      CameraUpdate.newLatLngBounds(
        _boundsForPoints(_visiblePoints),
        left: 48,
        top: math.min(160, height * 0.25),
        right: 72,
        bottom: math.min(140, height * 0.25),
      ),
    );
  }

  Future<void> _showMyLocation() async {
    if (_isLocatingUser) return;

    setState(() => _isLocatingUser = true);
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted) return;
      if (!serviceEnabled) {
        _showErrorSnackbar('Location services are disabled.');
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return;

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _showErrorSnackbar('Location permission is required.');
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;

      setState(() => _myLocationEnabled = true);
      _moveCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(position.latitude, position.longitude),
            zoom: 16,
            tilt: 45,
          ),
        ),
      );
    } catch (e) {
      log('Error locating user: $e');
      _showErrorSnackbar('Could not show your location.');
    } finally {
      if (mounted) setState(() => _isLocatingUser = false);
    }
  }

  LatLngBounds _boundsForPoints(List<LatLng> points) {
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;

    for (final point in points.skip(1)) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    const minSpan = 0.01;
    if ((maxLat - minLat).abs() < minSpan) {
      minLat -= minSpan / 2;
      maxLat += minSpan / 2;
    }
    if ((maxLng - minLng).abs() < minSpan) {
      minLng -= minSpan / 2;
      maxLng += minSpan / 2;
    }

    return LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
  }

  Future<void> _openInMaps(GooglePlace place) async {
    final query =
        Uri.encodeComponent('${place.name}, ${place.formattedAddress}');
    final uri =
        Uri.parse('https://www.google.com/maps/search/?api=1&query=$query');

    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }

    if (place.url != null) {
      final placeUri = Uri.parse(place.url!);
      if (await canLaunchUrl(placeUri)) {
        await launchUrl(placeUri, mode: LaunchMode.externalApplication);
        return;
      }
    }

    _showErrorSnackbar('Could not open maps application');
  }

  void _showErrorSnackbar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mapStyle = _mapStyle!;

    return Scaffold(
      body: Stack(
        children: [
          MapLibreMap(
            key: ValueKey(mapStyle),
            styleString: mapStyle.styleUrl,
            onMapCreated: _onMapCreated,
            onStyleLoadedCallback: () => _onStyleLoaded(mapStyle),
            initialCameraPosition: CameraPosition(
              target: _itinerary.center,
              zoom: _itinerary.places.isEmpty ? 2 : 10,
              tilt: _itinerary.places.isEmpty ? 0 : 35,
            ),
            compassEnabled: true,
            rotateGesturesEnabled: true,
            tiltGesturesEnabled: true,
            myLocationEnabled: _myLocationEnabled,
            myLocationRenderMode: _myLocationEnabled
                ? MyLocationRenderMode.compass
                : MyLocationRenderMode.normal,
            myLocationTrackingMode: MyLocationTrackingMode.none,
            annotationOrder: const [
              AnnotationType.line,
              AnnotationType.circle,
              AnnotationType.symbol,
              AnnotationType.fill,
            ],
          ),
          SafeArea(
            // The bottom gap keeps the map attribution readable.
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopBar(context, mapStyle),
                    if (_itinerary.days.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _buildDayFilter(context),
                    ],
                    const SizedBox(height: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: _buildControls(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _buildPlaceDock(context),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, _OpenFreeMapStyle mapStyle) {
    final theme = Theme.of(context);
    final count = _visiblePlaces.length;

    return Row(
      children: [
        _MapPanel(
          child: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _MapPanel(
            child: Stack(
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.tripPlan.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        switch (count) {
                          0 => 'No mapped places',
                          1 => '1 place',
                          _ => '$count places',
                        },
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_mapReady)
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      semanticsLabel: 'Loading map',
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        _MapPanel(
          child: PopupMenuButton<_OpenFreeMapStyle>(
            icon: const Icon(Icons.map_outlined),
            tooltip: 'Map style',
            onSelected: _setMapStyle,
            itemBuilder: (context) => [
              for (final style in _OpenFreeMapStyle.values)
                CheckedPopupMenuItem(
                  value: style,
                  checked: style == mapStyle,
                  child: Text(style.label),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDayFilter(BuildContext context) {
    return _MapPanel(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('All'),
              selected: _selectedDay == null,
              onSelected: (_) => _selectDay(null),
            ),
            for (final day in _itinerary.days)
              ChoiceChip(
                label: Text(_dayFormat.format(day)),
                selected: _selectedDay == day,
                onSelected: (_) => _selectDay(day),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls() {
    return _MapPanel(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.location_off_outlined),
              selectedIcon: const Icon(Icons.location_on),
              isSelected: _showPoints,
              tooltip: _showPoints ? 'Hide points' : 'Show points',
              onPressed: _visiblePlaces.isEmpty ? null : _togglePoints,
            ),
            IconButton(
              icon: const Icon(Icons.route_outlined),
              selectedIcon: const Icon(Icons.route),
              isSelected: _showTripLine,
              tooltip: _showTripLine ? 'Hide trip line' : 'Show trip line',
              onPressed: _visiblePlaces.length < 2 ? null : _toggleTripLine,
            ),
            IconButton(
              icon: const Icon(Icons.apartment_outlined),
              selectedIcon: const Icon(Icons.apartment),
              isSelected: _show3dBuildings,
              tooltip:
                  _show3dBuildings ? 'Hide 3D buildings' : 'Show 3D buildings',
              onPressed: _toggle3dBuildings,
            ),
            IconButton(
              icon: const Icon(Icons.zoom_out_map),
              tooltip: 'Show visible places',
              onPressed: _visiblePlaces.isEmpty
                  ? null
                  : () {
                      _selectIndex(-1);
                      _fitVisiblePlaces();
                    },
            ),
            IconButton(
              icon: _isLocatingUser
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
              tooltip: 'Show my location',
              onPressed: _isLocatingUser ? null : _showMyLocation,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceDock(BuildContext context) {
    final theme = Theme.of(context);
    final place = _selectedPlace;

    if (place == null) {
      final isEmpty = _visiblePlaces.isEmpty;
      return _MapPanel(
        child: ListTile(
          leading:
              Icon(isEmpty ? Icons.wrong_location_outlined : Icons.explore),
          title: Text(
            isEmpty ? 'No places with a location' : 'Browse places',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: isEmpty ? null : const Icon(Icons.chevron_right),
          onTap: isEmpty ? null : () => _selectIndex(0),
        ),
      );
    }

    final time = place.time;
    return _MapPanel(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(place.type.icon, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _selectIndex(_selectedIndex),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${place.order}. ${place.place.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            [
                              if (time != null && time.isNotEmpty) time,
                              place.type.label,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Close place',
                  onPressed: () => _selectIndex(-1),
                ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Previous place',
                  onPressed: _selectedIndex == 0
                      ? null
                      : () => _selectIndex(_selectedIndex - 1),
                ),
                Text(
                  '${_selectedIndex + 1}/${_visiblePlaces.length}',
                  style: theme.textTheme.labelMedium,
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Next place',
                  onPressed: _selectedIndex == _visiblePlaces.length - 1
                      ? null
                      : () => _selectIndex(_selectedIndex + 1),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: const Text(
                        'Open in Maps',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () => _openInMaps(place.place),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A floating surface on top of the map.
class _MapPanel extends StatelessWidget {
  final Widget child;

  const _MapPanel({required this.child});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.94),
      elevation: 3,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

enum _OpenFreeMapStyle {
  bright('Bright', 'https://tiles.openfreemap.org/styles/bright'),
  liberty('Liberty', 'https://tiles.openfreemap.org/styles/liberty'),
  positron('Positron', 'https://tiles.openfreemap.org/styles/positron'),
  dark('Dark', 'https://tiles.openfreemap.org/styles/dark'),
  fiord('Fiord', 'https://tiles.openfreemap.org/styles/fiord');

  final String label;
  final String styleUrl;

  const _OpenFreeMapStyle(this.label, this.styleUrl);
}

/// The mappable places of a trip, indexed once so switching days is a lookup.
@visibleForTesting
class MapItinerary {
  final List<MapPlace> places;
  final List<DateTime> days;
  final Map<DateTime, List<MapPlace>> _placesByDay;

  MapItinerary._(this.places, this.days, this._placesByDay);

  factory MapItinerary.fromPlan(TripPlan plan) {
    final places = <MapPlace>[];

    void add(
        GooglePlace? place, MapPlaceType type, DateTime? day, String? time) {
      final location = place?.geometry?.location;
      if (place == null || location == null) return;
      places.add(
        MapPlace(
          place: place,
          point: LatLng(location.lat, location.lng),
          day: day,
          order: places.length + 1,
          type: type,
          time: time,
        ),
      );
    }

    for (final section in plan.itinerary.sections) {
      final sectionDay = _parseDay(section.date);
      for (final block in section.blocks) {
        if (block is PlaceBlock) {
          final type =
              block.hotel == null ? MapPlaceType.place : MapPlaceType.hotel;
          add(block.place, type, sectionDay, block.startTime);
        } else if (block is TransitBlock) {
          for (final stop in [block.depart, block.arrive]) {
            add(
              stop.place,
              MapPlaceType.transit,
              _parseDay(stop.date) ?? sectionDay,
              stop.time,
            );
          }
        } else if (block is FlightBlock) {
          for (final stop in [block.depart, block.arrive]) {
            add(
              stop.airport.googlePlace,
              MapPlaceType.flight,
              _parseDay(stop.date) ?? sectionDay,
              stop.time,
            );
          }
        }
      }
    }

    final byDay = <DateTime, List<MapPlace>>{};
    for (final place in places) {
      final day = place.day;
      if (day != null) (byDay[day] ??= []).add(place);
    }
    return MapItinerary._(places, byDay.keys.toList()..sort(), byDay);
  }

  /// Places on [day], or every place when [day] is null.
  List<MapPlace> placesOn(DateTime? day) =>
      day == null ? places : _placesByDay[day] ?? const [];

  LatLng get center {
    if (places.isEmpty) return const LatLng(20, 0);
    var lat = 0.0;
    var lng = 0.0;
    for (final place in places) {
      lat += place.point.latitude;
      lng += place.point.longitude;
    }
    return LatLng(lat / places.length, lng / places.length);
  }

  static DateTime? _parseDay(String? value) {
    final parsed = value == null ? null : DateTime.tryParse(value);
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }
}

@visibleForTesting
class MapPlace {
  final GooglePlace place;
  final LatLng point;
  final DateTime? day;
  final int order;
  final MapPlaceType type;
  final String? time;

  const MapPlace({
    required this.place,
    required this.point,
    required this.day,
    required this.order,
    required this.type,
    this.time,
  });

  String get key => '$order-${place.placeId}';
}

@visibleForTesting
enum MapPlaceType {
  place('Place', Icons.place, '#2563EB'),
  hotel('Hotel', Icons.hotel, '#7C3AED'),
  transit('Transit', Icons.directions_transit, '#059669'),
  flight('Flight', Icons.flight, '#EA580C');

  final String label;
  final IconData icon;
  final String markerColor;

  const MapPlaceType(this.label, this.icon, this.markerColor);
}

/// What the map should currently display. Lists are compared by identity.
@visibleForTesting
class MapScene {
  final List<MapPlace> markers;
  final List<LatLng> route;
  final String? selectedKey;
  final bool show3dBuildings;

  const MapScene({
    this.markers = const [],
    this.route = const [],
    this.selectedKey,
    this.show3dBuildings = false,
  });
}

/// Brings the native map in line with the latest [MapScene].
///
/// Native calls are asynchronous, so only one pass runs per loaded style. It
/// re-reads the scene after every step until nothing differs: intermediate
/// scenes are skipped and the last one always wins.
@visibleForTesting
class MapSceneRenderer {
  static const buildingLayerId = 'trip-viewer-3d-buildings';
  static const _markerRadius = 10.0;
  static const _selectedMarkerRadius = 14.0;

  final VoidCallback onError;
  MapScene _scene = const MapScene();
  _RenderedStyle? _style;

  MapSceneRenderer({required this.onError});

  /// Starts drawing on a freshly loaded style, which has no content yet.
  void attach(MapLibreMapController controller) =>
      _style = _RenderedStyle(controller);

  void detach() => _style = null;

  String? placeKeyFor(String annotationId) =>
      _style?.annotationKeys[annotationId];

  Future<void> render(MapScene scene) async {
    _scene = scene;
    final style = _style;
    if (style == null || style.busy) return;
    style.busy = true;
    try {
      while (_isCurrent(style) && await _step(style)) {}
    } catch (e) {
      if (_isCurrent(style)) {
        log('Error updating map: $e');
        onError();
      }
    } finally {
      style.busy = false;
    }
  }

  bool _isCurrent(_RenderedStyle style) =>
      identical(style, _style) && !style.controller.isDisposed;

  /// Applies one difference; returns false once the style matches the scene.
  Future<bool> _step(_RenderedStyle style) async {
    final scene = _scene;
    if (!identical(style.markers, scene.markers)) {
      await _drawMarkers(style, scene);
    } else if (!identical(style.route, scene.route)) {
      await _drawRoute(style, scene.route);
    } else if (style.selectedKey != scene.selectedKey) {
      final previous = style.circles[style.selectedKey];
      final next = style.circles[scene.selectedKey];
      style.selectedKey = scene.selectedKey;
      await _resize(style, previous, _markerRadius);
      await _resize(style, next, _selectedMarkerRadius);
    } else if (style.show3dBuildings != scene.show3dBuildings) {
      await _drawBuildings(style, scene.show3dBuildings);
    } else {
      return false;
    }
    return true;
  }

  Future<void> _resize(
    _RenderedStyle style,
    Circle? circle,
    double radius,
  ) async {
    if (circle == null || !_isCurrent(style)) return;
    await style.controller
        .updateCircle(circle, CircleOptions(circleRadius: radius));
  }

  Future<void> _drawMarkers(_RenderedStyle style, MapScene scene) async {
    final controller = style.controller;
    final places = scene.markers;
    if (style.markers.isNotEmpty) {
      style.circles.clear();
      style.annotationKeys.clear();
      await controller.clearSymbols();
      if (!_isCurrent(style)) return;
      await controller.clearCircles();
      if (!_isCurrent(style)) return;
    }
    style.markers = places;
    style.selectedKey = scene.selectedKey;
    if (places.isEmpty) return;

    final circles = await controller.addCircles([
      for (final place in places)
        CircleOptions(
          geometry: place.point,
          circleRadius: place.key == scene.selectedKey
              ? _selectedMarkerRadius
              : _markerRadius,
          circleColor: place.type.markerColor,
          circleOpacity: 0.96,
          circleStrokeColor: '#ffffff',
          circleStrokeWidth: 3,
          circleStrokeOpacity: 1,
        ),
    ]);
    if (!_isCurrent(style)) return;
    final symbols = await controller.addSymbols([
      for (final place in places)
        SymbolOptions(
          geometry: place.point,
          textField: '${place.order}',
          textColor: '#ffffff',
          textHaloColor: place.type.markerColor,
          textHaloWidth: 1,
          textSize: 11,
        ),
    ]);
    for (final (i, place) in places.indexed) {
      style.circles[place.key] = circles[i];
      style.annotationKeys[circles[i].id] = place.key;
      style.annotationKeys[symbols[i].id] = place.key;
    }
  }

  Future<void> _drawRoute(_RenderedStyle style, List<LatLng> route) async {
    if (style.route.isNotEmpty) {
      await style.controller.clearLines();
      if (!_isCurrent(style)) return;
    }
    style.route = route;
    if (route.isEmpty) return;
    await style.controller.addLine(
      LineOptions(
        geometry: route,
        lineWidth: 4,
        lineColor: '#2563EB',
        lineOpacity: 0.78,
      ),
    );
  }

  Future<void> _drawBuildings(_RenderedStyle style, bool visible) async {
    final controller = style.controller;
    style.show3dBuildings = visible;
    // Buildings are decoration: a style without them must not break the rest.
    try {
      if (style.hasBuildings) {
        await controller.setLayerVisibility(buildingLayerId, visible);
        return;
      }
      await controller.addFillExtrusionLayer(
        'openmaptiles',
        buildingLayerId,
        const FillExtrusionLayerProperties(
          fillExtrusionColor: [
            'interpolate',
            ['linear'],
            ['get', 'render_height'],
            0,
            '#d1d5db',
            200,
            '#60a5fa',
            400,
            '#bfdbfe',
          ],
          fillExtrusionHeight: [
            'interpolate',
            ['linear'],
            ['zoom'],
            15,
            0,
            16,
            ['get', 'render_height'],
          ],
          fillExtrusionBase: [
            'case',
            [
              '>=',
              ['get', 'zoom'],
              16,
            ],
            ['get', 'render_min_height'],
            0,
          ],
          fillExtrusionOpacity: 0.82,
          fillExtrusionVerticalGradient: true,
        ),
        // Under the lowest annotation layer, so buildings never hide markers.
        belowLayerId: controller.lineManager?.layerIds.first,
        sourceLayer: 'building',
        minzoom: 15,
        filter: [
          '!=',
          ['get', 'hide_3d'],
          true,
        ],
      );
      style.hasBuildings = true;
    } catch (e) {
      log('Error updating 3D buildings: $e');
    }
  }
}

/// What has been drawn on one loaded map style.
class _RenderedStyle {
  final MapLibreMapController controller;
  bool busy = false;
  bool hasBuildings = false;
  bool show3dBuildings = false;
  List<MapPlace> markers = const [];
  List<LatLng> route = const [];
  String? selectedKey;
  final Map<String?, Circle> circles = {};
  final Map<String, String> annotationKeys = {};

  _RenderedStyle(this.controller);
}
