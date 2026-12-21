import 'dart:developer';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:trip_viewer/models/saved_trip.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/services/trip_parser.dart';

class CachedTrip {
  final TripPlanResponse plan;
  final DateTime? fetchedAt;

  const CachedTrip({required this.plan, required this.fetchedAt});

  bool get isStale =>
      fetchedAt == null ||
      DateTime.now().difference(fetchedAt!) >= TripCacheService.ttl;
}

class TripCacheService {
  static const String _tripDataKey = 'trip_data_';
  static const String _lastFetchKey = 'last_fetch_';
  static const Duration ttl = Duration(days: 7);

  static String cacheKey(TripProvider provider, String tripId) {
    return '${provider.name}:$tripId';
  }

  static Future<void> cacheTrip(
    TripProvider provider,
    String tripId,
    String tripJson,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = cacheKey(provider, tripId);
    await prefs.setString('$_tripDataKey$key', tripJson);
    await prefs.setInt(
      '$_lastFetchKey$key',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Returns null when the trip is not cached or the entry is unreadable.
  static Future<CachedTrip?> getCachedTrip(
    TripProvider provider,
    String tripId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    var key = cacheKey(provider, tripId);
    if (provider == TripProvider.wanderlog &&
        !prefs.containsKey('$_tripDataKey$key')) {
      key = tripId; // Entries written before providers were introduced
    }
    final json = prefs.getString('$_tripDataKey$key');
    if (json == null) return null;

    final timestamp = prefs.getInt('$_lastFetchKey$key');
    try {
      return CachedTrip(
        plan: (await parseTripJson(json)).plan,
        fetchedAt: timestamp == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(timestamp),
      );
    } catch (e, stackTrace) {
      log('Ignoring unreadable cached trip: $e', stackTrace: stackTrace);
      return null;
    }
  }

  static Future<void> deleteCachedTrip(
    TripProvider provider,
    String tripId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = cacheKey(provider, tripId);
    await prefs.remove('$_tripDataKey$key');
    await prefs.remove('$_lastFetchKey$key');
    if (provider == TripProvider.wanderlog) {
      await prefs.remove('$_tripDataKey$tripId');
      await prefs.remove('$_lastFetchKey$tripId');
    }
  }
}
