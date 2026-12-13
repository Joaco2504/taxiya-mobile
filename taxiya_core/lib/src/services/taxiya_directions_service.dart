import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/taxiya_env.dart';
import '../utils/postgis_utils.dart';

/// Resultado de una consulta de ruta por calles en Mapbox Directions API
/// (o su respaldo en línea recta por Haversine si falla la señal).
@immutable
class TaxiyaRouteInfo {
  const TaxiyaRouteInfo({
    required this.points,
    required this.distanceKm,
    required this.durationMinutes,
    this.isFallbackStraightLine = false,
  });

  final List<GeoPoint> points;
  final double distanceKm;
  final double durationMinutes;
  final bool isFallbackStraightLine;

  String get distanceLabel {
    final meters = (distanceKm * 1000).round();
    if (meters < 1000) return '$meters m';
    return '${distanceKm.toStringAsFixed(1)} km';
  }

  String get etaLabel {
    final mins = durationMinutes.round().clamp(1, 999);
    return '~$mins min';
  }
}

/// Cliente liviano para trazar rutas reales usando Mapbox Directions API v5
/// (`mapbox/driving` con `geometries=geojson&overview=full`).
class TaxiyaDirectionsService {
  TaxiyaDirectionsService({
    http.Client? client,
    this.accessTokenOverride,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String? accessTokenOverride;

  String get _effectiveToken =>
      (accessTokenOverride ?? TaxiyaEnv.mapboxAccessToken).trim();

  static Uri buildDirectionsUri({
    required GeoPoint origin,
    required GeoPoint destination,
    required String accessToken,
  }) {
    final coords =
        '${origin.lng},${origin.lat};${destination.lng},${destination.lat}';
    return Uri(
      scheme: 'https',
      host: 'api.mapbox.com',
      path: '/directions/v5/mapbox/driving/$coords',
      queryParameters: <String, String>{
        'geometries': 'geojson',
        'overview': 'full',
        'access_token': accessToken,
      },
    );
  }

  static TaxiyaRouteInfo buildStraightLineFallback({
    required GeoPoint origin,
    required GeoPoint destination,
  }) {
    final meters = haversineDistanceMeters(
      origin.lat,
      origin.lng,
      destination.lat,
      destination.lng,
    );
    final km = meters / 1000.0;
    // Estimación urbana referencial (25 km/h promedio en Catamarca).
    final mins = ((km / 25.0) * 60.0).clamp(1.0, 999.0);
    return TaxiyaRouteInfo(
      points: <GeoPoint>[origin, destination],
      distanceKm: km,
      durationMinutes: mins,
      isFallbackStraightLine: true,
    );
  }

  Future<TaxiyaRouteInfo> fetchDrivingRoute({
    required GeoPoint origin,
    required GeoPoint destination,
  }) async {
    final token = _effectiveToken;
    if (token.isEmpty) {
      return buildStraightLineFallback(
        origin: origin,
        destination: destination,
      );
    }

    try {
      final uri = buildDirectionsUri(
        origin: origin,
        destination: destination,
        accessToken: token,
      );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) {
        return buildStraightLineFallback(
          origin: origin,
          destination: destination,
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        return buildStraightLineFallback(
          origin: origin,
          destination: destination,
        );
      }
      final routes = decoded['routes'];
      if (routes is! List || routes.isEmpty) {
        return buildStraightLineFallback(
          origin: origin,
          destination: destination,
        );
      }

      final firstRoute = routes.first;
      if (firstRoute is! Map) {
        return buildStraightLineFallback(
          origin: origin,
          destination: destination,
        );
      }

      final geometry = firstRoute['geometry'];
      final rawCoords = geometry is Map ? geometry['coordinates'] : null;
      final points = <GeoPoint>[];
      if (rawCoords is List) {
        for (final entry in rawCoords) {
          if (entry is List && entry.length >= 2) {
            final lng = (entry[0] as num?)?.toDouble();
            final lat = (entry[1] as num?)?.toDouble();
            if (lat != null && lng != null) {
              points.add(GeoPoint(lat: lat, lng: lng));
            }
          }
        }
      }

      if (points.length < 2) {
        return buildStraightLineFallback(
          origin: origin,
          destination: destination,
        );
      }

      final distanceMeters = (firstRoute['distance'] as num?)?.toDouble();
      final durationSeconds = (firstRoute['duration'] as num?)?.toDouble();
      final fallback = buildStraightLineFallback(
        origin: origin,
        destination: destination,
      );

      return TaxiyaRouteInfo(
        points: points,
        distanceKm: distanceMeters != null
            ? (distanceMeters / 1000.0)
            : fallback.distanceKm,
        durationMinutes: durationSeconds != null
            ? (durationSeconds / 60.0).clamp(1.0, 999.0)
            : fallback.durationMinutes,
        isFallbackStraightLine: false,
      );
    } catch (_) {
      return buildStraightLineFallback(
        origin: origin,
        destination: destination,
      );
    }
  }
}
