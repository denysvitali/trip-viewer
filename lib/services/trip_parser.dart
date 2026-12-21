import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:trip_viewer/models/trip_plan.dart';

/// A parsed trip together with the JSON it came from, so that it can be cached
/// without encoding it again.
typedef TripPayload = ({String json, TripPlanResponse plan});

/// Below this size parsing is cheaper than starting an isolate.
const _isolateThreshold = 64 * 1024;

/// Parses trip JSON, off the UI isolate when it is large.
Future<TripPayload> parseTripJson(String json) async {
  return json.length < _isolateThreshold
      ? _parseJson(json)
      : await compute(_parseJson, json);
}

/// Like [parseTripJson], for a raw response body. Also unwraps the
/// `{"contents": "..."}` envelope added by the web CORS proxy.
Future<TripPayload> parseTripResponse(Uint8List body) async {
  return body.length < _isolateThreshold
      ? _parseBody(body)
      : await compute(_parseBody, body);
}

TripPayload _parseBody(Uint8List body) {
  final json = utf8.decode(body);
  final decoded = jsonDecode(json);
  if (decoded is Map && decoded['contents'] is String) {
    return _parseJson(decoded['contents'] as String);
  }
  return (json: json, plan: _parsePlan(decoded));
}

TripPayload _parseJson(String json) =>
    (json: json, plan: _parsePlan(jsonDecode(json)));

TripPlanResponse _parsePlan(dynamic decoded) {
  // The model tolerates missing fields, so without this check an error body
  // would turn into an empty trip and overwrite the cached one.
  if (decoded is! Map<String, dynamic> || decoded['tripPlan'] is! Map) {
    final shape =
        decoded is Map ? 'keys: ${decoded.keys.toList()}' : 'not an object';
    throw FormatException('Response has no trip plan ($shape)');
  }
  return TripPlanResponse.fromJson(decoded);
}
