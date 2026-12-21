import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/pages/map_view.dart';

void main() {
  group('MapItinerary', () {
    test('groups located places by day and skips the others', () {
      final itinerary = MapItinerary.fromPlan(_plan([
        _section('2026-05-19', [_place('c', 3)]),
        _section('2026-05-18', [_place('a', 1), _place('nowhere', null)]),
        _section(null, [_place('b', 2)]),
      ]));

      expect(_names(itinerary.places), ['c', 'a', 'b']);
      expect(itinerary.days, [DateTime(2026, 5, 18), DateTime(2026, 5, 19)]);
      expect(_names(itinerary.placesOn(DateTime(2026, 5, 18))), ['a']);
      expect(itinerary.placesOn(null), same(itinerary.places));
      expect(itinerary.placesOn(DateTime(2030)), isEmpty);
      expect(itinerary.center, const LatLng(2, 2));
    });

    test('supports a trip without places', () {
      final itinerary = MapItinerary.fromPlan(_plan([]));
      expect(itinerary.places, isEmpty);
      expect(itinerary.days, isEmpty);
      expect(itinerary.center, isA<LatLng>());
    });
  });

  group('MapSceneRenderer', () {
    late int errors;
    late MapSceneRenderer renderer;
    late _FakeController controller;

    final days = [
      for (final name in ['a', 'b', 'c'])
        MapItinerary.fromPlan(_plan([
          _section('2026-05-18', [_place(name, 1), _place('$name$name', 2)]),
        ])).places,
    ];
    MapScene scene(
      List<MapPlace> places, {
      String? selected,
      bool buildings = false,
    }) =>
        MapScene(
          markers: places,
          route: places.map((p) => p.point).toList(),
          selectedKey: selected,
          show3dBuildings: buildings,
        );

    setUp(() {
      errors = 0;
      renderer = MapSceneRenderer(onError: () => errors++);
      controller = _FakeController();
      renderer.attach(controller);
    });

    test('rapid changes settle on the last scene', () async {
      final gate = controller.gate = Completer<void>();
      final pass = renderer.render(scene(days[0]));
      unawaited(renderer.render(scene(days[1])));
      unawaited(renderer.render(scene(days[2])));
      gate.complete();
      await pass;

      expect(controller.markerKeys(renderer), days[2].map((p) => p.key));
      expect(controller.drawnLines, 1);
      // The scene in between was never drawn.
      expect(controller.calls.where((c) => c == 'addCircles'), hasLength(2));
      expect(errors, 0);
    });

    test('a hanging replaced style does not block the new one', () async {
      controller.gate = Completer<void>();
      final stalePass = renderer.render(scene(days[0]));

      final next = _FakeController();
      renderer.attach(next);
      await renderer.render(scene(days[1]));
      expect(next.markerKeys(renderer), days[1].map((p) => p.key));

      controller.gate!.complete();
      await stalePass;
      expect(controller.calls, ['addCircles']);
      expect(next.markerKeys(renderer), days[1].map((p) => p.key));
    });

    test('selecting a place only resizes circles', () async {
      final base = scene(days[0]);
      MapScene select(int? i) => MapScene(
            markers: base.markers,
            route: base.route,
            selectedKey: i == null ? null : days[0][i].key,
          );
      await renderer.render(base);
      controller.calls.clear();
      await renderer.render(select(0));
      await renderer.render(select(1));

      expect(controller.calls.toSet(), {'updateCircle'});
      expect(
          controller.drawnCircles.map((c) => c.options.circleRadius), [10, 14]);
    });

    test('toggling buildings keeps the layer and the markers', () async {
      final base = scene(days[0], buildings: true);
      MapScene buildings(bool show) => MapScene(
            markers: base.markers,
            route: base.route,
            show3dBuildings: show,
          );
      await renderer.render(base);
      controller.calls.clear();
      await renderer.render(buildings(false));
      await renderer.render(buildings(true));

      expect(controller.calls, ['visible:false', 'visible:true']);
    });

    test('stops when the controller is disposed', () async {
      final gate = controller.gate = Completer<void>();
      final pass = renderer.render(scene(days[0]));
      controller.isDisposed = true;
      gate.complete();
      await pass;
      expect(controller.calls, ['addCircles']);
      expect(errors, 0);
    });
  });

  group('MapView overlays', () {
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 3.0),
      (Size(640, 360), 2.0),
    ]) {
      testWidgets('fit $size at text scale $scale', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // The native view is not available; only the Flutter overlays are.
        _mockPlatformViews(tester);
        final title = 'A long trip title ' * 5;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: MapView(
              tripPlan: _plan([
                for (var day = 10; day < 20; day++)
                  _section('2026-05-$day', [
                    _place('Place $day with quite a long name', 1),
                    _place('Other $day', 2),
                  ]),
              ], title: title),
            ),
          ),
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Browse places'));
        await tester.pump();
        expect(find.text('1/20'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byTooltip('Next place'));
        await tester.pump();
        expect(find.text('2. Other 10'), findsOneWidget);
        await tester.tap(find.byTooltip('Close place'));
        await tester.pump();
        expect(find.text('Browse places'), findsOneWidget);
      });
    }

    testWidgets('explain an empty map', (tester) async {
      _mockPlatformViews(tester);
      await tester.pumpWidget(MaterialApp(home: MapView(tripPlan: _plan([]))));
      expect(find.text('No mapped places'), findsOneWidget);
      expect(find.text('No places with a location'), findsOneWidget);
    });
  });
}

void _mockPlatformViews(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    SystemChannels.platform_views,
    (call) async => switch (call.method) {
      'create' => 1,
      'resize' => call.arguments,
      _ => null,
    },
  );
  addTearDown(
    () => messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      null,
    ),
  );
}

class _FakeController extends Fake implements MapLibreMapController {
  final calls = <String>[];
  Completer<void>? gate;
  List<Circle> drawnCircles = [];
  int drawnLines = 0;
  int _id = 0;

  @override
  LineManager? get lineManager => null;

  @override
  bool isDisposed = false;

  Future<void> _call(String name) async {
    calls.add(name);
    await gate?.future;
  }

  List<String?> markerKeys(MapSceneRenderer renderer) =>
      [for (final circle in drawnCircles) renderer.placeKeyFor(circle.id)];

  @override
  Future<List<Circle>> addCircles(
    List<CircleOptions> options, [
    List<Map<String, dynamic>>? data,
  ]) async {
    await _call('addCircles');
    return drawnCircles = [for (final o in options) Circle('c${_id++}', o)];
  }

  @override
  Future<List<Symbol>> addSymbols(
    List<SymbolOptions> options, [
    List<Map<String, dynamic>>? data,
  ]) async {
    await _call('addSymbols');
    return [for (final o in options) Symbol('s${_id++}', o)];
  }

  @override
  Future<Line> addLine(LineOptions options,
      [Map<String, dynamic>? data]) async {
    await _call('addLine');
    drawnLines++;
    return Line('l${_id++}', options);
  }

  @override
  Future<void> clearCircles() async {
    await _call('clearCircles');
    drawnCircles = [];
  }

  @override
  Future<void> clearSymbols() => _call('clearSymbols');

  @override
  Future<void> clearLines() async {
    await _call('clearLines');
    drawnLines = 0;
  }

  @override
  Future<void> updateCircle(Circle circle, CircleOptions changes) async {
    await _call('updateCircle');
    circle.options = circle.options.copyWith(changes);
  }

  @override
  Future<void> addFillExtrusionLayer(
    String sourceId,
    String layerId,
    FillExtrusionLayerProperties properties, {
    String? belowLayerId,
    String? sourceLayer,
    double? minzoom,
    double? maxzoom,
    dynamic filter,
    bool enableInteraction = true,
  }) =>
      _call('addBuildings');

  @override
  Future<void> setLayerVisibility(String layerId, bool visible) =>
      _call('visible:$visible');
}

List<String> _names(List<MapPlace> places) =>
    [for (final place in places) place.place.name];

TripPlan _plan(List<Section> sections, {String title = 'Trip'}) =>
    TripPlan.fromJson({'title': title})._with(sections);

extension on TripPlan {
  TripPlan _with(List<Section> sections) => TripPlan(
        title: title,
        itinerary: Itinerary(
          sections: sections,
          budget: itinerary.budget,
          options: const {},
        ),
      );
}

Section _section(String? date, List<Block> blocks) =>
    Section(heading: '', date: date, blocks: blocks);

PlaceBlock _place(String name, double? position) => PlaceBlock(
      place: GooglePlace(
        formattedAddress: '',
        name: name,
        photos: null,
        url: null,
        placeId: name,
        geometry: position == null
            ? null
            : Geometry(location: Location(lat: position, lng: position)),
      ),
      hotel: null,
      startTime: null,
      endTime: null,
      description: null,
    );
