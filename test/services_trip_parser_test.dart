import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:trip_viewer/services/trip_parser.dart';

void main() {
  String trip(int sections) => jsonEncode({
        'tripPlan': {
          'title': 'Zürich',
          'itinerary': {
            'sections': [
              for (var i = 0; i < sections; i++)
                {
                  'heading': 'Section $i',
                  'text': {
                    'ops': [
                      {
                        'insert': 'Hi',
                        'attributes': {'bold': true},
                      },
                    ],
                  },
                },
            ],
          },
        },
      });

  for (final (size, sections) in [('small', 1), ('isolate-sized', 2000)]) {
    test('parses a $size response and keeps its JSON', () async {
      final json = trip(sections);
      final result = await parseTripResponse(utf8.encode(json));
      expect(result.json, json);
      expect(result.plan.tripPlan.title, 'Zürich');
      expect(result.plan.tripPlan.itinerary.sections, hasLength(sections));
      expect((await parseTripJson(json)).plan.tripPlan.title, 'Zürich');
    });
  }

  test('unwraps the web proxy envelope', () async {
    final json = trip(1);
    final body = utf8.encode(jsonEncode({'contents': json}));
    expect((await parseTripResponse(body)).json, json);
  });

  test('rejects responses without a trip plan', () {
    expect(parseTripJson('{"error": "nope"}'), throwsFormatException);
    expect(parseTripJson('[]'), throwsFormatException);
  });
}
