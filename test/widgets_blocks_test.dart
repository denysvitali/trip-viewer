import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/theme/app_theme.dart';
import 'package:trip_viewer/widgets/blocks/flight_block.dart';
import 'package:trip_viewer/widgets/blocks/hotel_block.dart';
import 'package:trip_viewer/widgets/blocks/note_block.dart';
import 'package:trip_viewer/widgets/blocks/place_block.dart';
import 'package:trip_viewer/widgets/blocks/transit_block.dart';
import 'package:trip_viewer/widgets/place_image.dart';
import 'package:trip_viewer/widgets/text_container_widget.dart';

void main() {
  for (final (name, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    for (final scale in [1.0, 3.0]) {
      testWidgets('blocks fit a narrow $name screen at ${scale}x text',
          (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _app(
            theme: theme,
            textScale: scale,
            // Not lazy, so that every block is laid out.
            SingleChildScrollView(
              child: Column(children: [
                FlightBlockWidget(flightBlock: _flight()),
                HotelBlockWidget(placeBlock: _place(), metadata: null),
                TransitBlockWidget(
                  transitBlock: _transit(),
                  transitType: TransitType.train,
                ),
                PlaceBlockWidget(placeBlock: _place(), metadata: null),
                PlaceBlockWidget(
                  placeBlock: _place(),
                  metadata: null,
                  compact: true,
                ),
                NoteBlockWidget(block: NoteBlock(text: _text())),
              ]),
            ),
          ),
        );

        // Overflows are reported as exceptions.
        expect(tester.takeException(), isNull);
        expect(find.byType(NoteBlockWidget), findsOneWidget);
      });
    }
  }

  testWidgets('flight tolerates missing times and marks overnight arrivals',
      (tester) async {
    await tester.pumpWidget(
      _app(FlightBlockWidget(flightBlock: _flight(departTime: ''))),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('06:15 +1'), findsOneWidget);
  });

  testWidgets('flight details are built only once expanded', (tester) async {
    await tester.pumpWidget(
      _app(
        FlightBlockWidget(flightBlock: _flight(), initiallyExpanded: false),
      ),
    );
    expect(find.text('Track flight'), findsNothing);

    await tester.tap(find.text('ZRH'));
    await tester.pumpAndSettle();
    expect(find.text('Track flight'), findsOneWidget);
    expect(
      tester
          .getSize(find.byWidgetPredicate((widget) => widget is TextButton))
          .height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('links keep their recognizer across rebuilds', (tester) async {
    final text = _text();
    Widget build(ThemeData theme) =>
        _app(theme: theme, TextContainerWidget(textContainer: text));

    await tester.pumpWidget(build(AppTheme.lightTheme));
    final before = _link(tester);
    await tester.pumpWidget(build(AppTheme.darkTheme));
    await tester.pumpAndSettle();
    final after = _link(tester);

    expect(after.recognizer, isA<TapGestureRecognizer>());
    expect(after.recognizer, same(before.recognizer));
    expect(after.style?.color, AppTheme.darkTheme.colorScheme.primary);
  });

  test('images are decoded at display size', () {
    // Wide box: the width is what matters, rounded up to a multiple of 128.
    expect(CoverImage.decodeWidth(const Size(360, 180), 3), 1152);
    // Tall box: wide enough for a landscape image to cover the height.
    expect(CoverImage.decodeWidth(const Size(88, 96), 2), 384);
    expect(CoverImage.decodeWidth(Size.zero, 2), 128);
  });

  test('accents are legible on card surfaces', () {
    const accents = [
      AppTheme.flightColor,
      AppTheme.hotelColor,
      AppTheme.transitColor,
      AppTheme.placeColor,
      AppTheme.noteColor,
    ];
    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      final surface = theme.colorScheme.surfaceContainerLow;
      for (final color in accents) {
        final accent = AppTheme.accent(color, theme.brightness);
        // WCAG minimum for graphical objects.
        expect(_contrast(accent, surface), greaterThanOrEqualTo(3));
      }
    }
  });
}

double _contrast(Color a, Color b) {
  final luminances = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (luminances.last + 0.05) / (luminances.first + 0.05);
}

TextSpan _link(WidgetTester tester) {
  TextSpan? link;
  tester.widget<RichText>(find.byType(RichText)).text.visitChildren((span) {
    if (span is TextSpan && span.recognizer != null) link = span;
    return link == null;
  });
  return link!;
}

Widget _app(Widget child, {ThemeData? theme, double textScale = 1}) {
  return MaterialApp(
    theme: theme ?? AppTheme.lightTheme,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: child),
      ),
    ),
  );
}

TextContainer _text() => TextContainer(
      ops: [
        TextOps(insert: 'Remember the '),
        TextOps(insert: 'tickets', attributes: {'bold': true}),
        TextOps(
          insert: 'here',
          attributes: <String, dynamic>{'link': 'https://example.com'},
        ),
      ],
    );

GooglePlace _googlePlace(String name) => GooglePlace(
      formattedAddress: 'Bahnhofstrasse 1, 8001 Zürich, Switzerland',
      name: name,
      photos: null,
      url: null,
      placeId: name,
    );

PlaceBlock _place() => PlaceBlock(
      place: _googlePlace('A museum with quite a long name'),
      hotel: Hotel(
        checkIn: '2026-05-18',
        checkOut: '2026-05-20',
        confirmationNumber: 'ABCDEFGH-1234567890',
      ),
      startTime: '10:00 AM',
      endTime: '11:30 AM',
      description: 'A long description. ' * 12,
    );

FlightBlock _flight({String departTime = '21:40'}) {
  Airport airport(String iata) =>
      Airport(iata: iata, name: '$iata International Airport', cityName: iata);
  return FlightBlock(
    flightInfo: FlightInfo(
      airline: Airline(
        iata: 'LX',
        icao: null,
        name: 'Swiss International Air Lines',
        localizedName: null,
      ),
      number: 160,
    ),
    depart: DepartArrive(
      date: '2026-05-18',
      time: departTime,
      airport: airport('ZRH'),
    ),
    arrive: DepartArrive(
      date: '2026-05-19',
      time: '06:15',
      airport: airport('NRT'),
    ),
    confirmationNumber: 'ABCDEFGH-1234567890',
  );
}

TransitBlock _transit() => TransitBlock(
      type: 'train',
      carrier: 'Schweizerische Bundesbahnen',
      confirmationNumber: 'ABCDEFGH-1234567890',
      depart: DepartArrivePlace(
        date: '2026-05-18',
        time: '09:00',
        place: _googlePlace('Zürich Hauptbahnhof'),
      ),
      arrive: DepartArrivePlace(
        date: '2026-05-18',
        time: null,
        place: _googlePlace('Bern'),
      ),
    );
