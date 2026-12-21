import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:trip_viewer/models/saved_trip.dart';
import 'package:trip_viewer/services/trip_parser.dart';

class TripImportReference {
  final TripProvider provider;
  final String tripId;

  const TripImportReference({required this.provider, required this.tripId});
}

/// A failed fetch, with a [message] that can be shown to the user.
class TripFetchException implements Exception {
  final String message;
  final Object? cause;

  const TripFetchException(this.message, [this.cause]);

  @override
  String toString() =>
      'TripFetchException: $message${cause == null ? '' : ' ($cause)'}';
}

abstract class TripProviderClient {
  TripProvider get provider;
  String get displayName;
  String parseTripId(String input);
  Future<TripPayload> fetchTrip(String tripId);
}

class WanderlogTripProviderClient implements TripProviderClient {
  static const _apiUrl = 'https://wanderlog.com/api/tripPlans/';
  static const _proxyUrl = 'https://whateverorigin.org/get?url=';
  static const _timeout = Duration(seconds: 20);

  @override
  TripProvider get provider => TripProvider.wanderlog;

  @override
  String get displayName => provider.displayName;

  @override
  String parseTripId(String input) {
    final trimmed = input.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.host.contains('wanderlog.com')) {
      final segments = uri.pathSegments;
      if (segments.length >= 2) {
        return segments[1];
      }
    }
    return trimmed;
  }

  @override
  Future<TripPayload> fetchTrip(String tripId) async {
    final url = Uri.parse('$_apiUrl$tripId?clientSchemaVersion=2');
    final requestUrl = kIsWeb
        ? Uri.parse('$_proxyUrl${Uri.encodeComponent(url.toString())}')
        : url;

    final client = http.Client();
    try {
      final response = await client.get(requestUrl).timeout(_timeout);
      final status = response.statusCode;
      if (status == 401 || status == 403 || status == 404) {
        throw TripFetchException(
          'Trip not found. Check that it exists and is shared.',
          'HTTP $status',
        );
      }
      if (status < 200 || status >= 300) {
        throw TripFetchException(
          '$displayName is having problems. Try again later.',
          'HTTP $status',
        );
      }
      return await parseTripResponse(response.bodyBytes);
    } on TimeoutException catch (e) {
      throw TripFetchException(
        '$displayName took too long to respond. Try again.',
        e,
      );
    } on http.ClientException catch (e) {
      throw TripFetchException(
        'Could not reach $displayName. Check your connection.',
        e,
      );
    } on FormatException catch (e) {
      throw TripFetchException(
        '$displayName returned a trip that could not be read.',
        e,
      );
    } finally {
      client.close();
    }
  }
}

class TripProviderService {
  static final List<TripProviderClient> providers = [
    WanderlogTripProviderClient(),
  ];

  static TripProviderClient clientFor(TripProvider provider) {
    return providers.firstWhere((client) => client.provider == provider);
  }

  static TripImportReference parseImport({
    required TripProvider provider,
    required String input,
  }) {
    final client = clientFor(provider);
    return TripImportReference(
      provider: provider,
      tripId: client.parseTripId(input),
    );
  }

  static Future<TripPayload> fetchTrip({
    required TripProvider provider,
    required String tripId,
  }) {
    return clientFor(provider).fetchTrip(tripId);
  }
}
