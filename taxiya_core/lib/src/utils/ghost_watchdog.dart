import 'postgis_utils.dart';

/// Resultado de evaluar un ciclo del watchdog anti-cancelación fantasma.
class DriverGhostWatchdogDecision {
  const DriverGhostWatchdogDecision({
    required this.hasRecentConnection,
    required this.pausedByOfflineSignal,
    required this.shouldWarn3Min,
    required this.shouldAutoRelease,
    required this.connectedStagnantSeconds,
  });

  final bool hasRecentConnection;
  final bool pausedByOfflineSignal;
  final bool shouldWarn3Min;
  final bool shouldAutoRelease;
  final int connectedStagnantSeconds;
}

/// Evaluador seguro del umbral de 4 minutos sin avance hacia el pasajero.
///
/// Regla de blindaje contra cortes de 4G (Fase 6A):
/// - Solo cuenta segundos de inactividad mientras exista conexión reciente
///   (`last_location_at < 45 s` y sin error reciente de sincronización GPS).
/// - Si el chofer pierde señal 4G en camino, congela el contador y extiende un
///   margen de recuperación de 30 s al volver la señal para evitar liberaciones
///   falsas antes de que el móvil sincronice su posición real.
class DriverGhostWatchdogEvaluator {
  static const int maxConnectionStaleSeconds = 45;
  static const int warnThresholdSeconds = 180;
  static const int releaseThresholdSeconds = 240;
  static const int recoveryGraceMarginSeconds = 30;
  static const double minApproachAdvanceMeters = 30.0;
  static const double arrivalZoneMeters = 120.0;

  String? trackedTripId;
  double? bestDistanceMeters;
  int _connectedStagnantMs = 0;
  DateTime? _lastEvaluatedAt;
  bool _warned3MinForTrackedTrip = false;
  bool _pausedOfflineOnTrackedTrip = false;

  void reset() {
    trackedTripId = null;
    bestDistanceMeters = null;
    _connectedStagnantMs = 0;
    _lastEvaluatedAt = null;
    _warned3MinForTrackedTrip = false;
    _pausedOfflineOnTrackedTrip = false;
  }

  int get connectedStagnantSeconds => _connectedStagnantMs ~/ 1000;

  DriverGhostWatchdogDecision evaluate({
    required String tripId,
    required GeoPoint origin,
    required GeoPoint driverLocation,
    required DateTime? lastLocationAt,
    required bool gpsSyncError,
    DateTime? now,
  }) {
    final currentNow = now ?? DateTime.now();
    final hasRecentConnection =
        !gpsSyncError &&
        lastLocationAt != null &&
        currentNow.difference(lastLocationAt).inSeconds <
            maxConnectionStaleSeconds;

    final dist = haversineDistanceMeters(
      driverLocation.lat,
      driverLocation.lng,
      origin.lat,
      origin.lng,
    );

    if (trackedTripId != tripId) {
      trackedTripId = tripId;
      bestDistanceMeters = dist;
      _connectedStagnantMs = 0;
      _lastEvaluatedAt = currentNow;
      _warned3MinForTrackedTrip = false;
      _pausedOfflineOnTrackedTrip = false;
      return DriverGhostWatchdogDecision(
        hasRecentConnection: hasRecentConnection,
        pausedByOfflineSignal: !hasRecentConnection,
        shouldWarn3Min: false,
        shouldAutoRelease: false,
        connectedStagnantSeconds: 0,
      );
    }

    final deltaMs = _lastEvaluatedAt == null
        ? 0
        : currentNow
              .difference(_lastEvaluatedAt!)
              .inMilliseconds
              .clamp(0, 10000);
    _lastEvaluatedAt = currentNow;

    final best = bestDistanceMeters ?? dist;
    if (dist < best - minApproachAdvanceMeters || dist <= arrivalZoneMeters) {
      bestDistanceMeters = dist < best ? dist : best;
      _connectedStagnantMs = 0;
      _warned3MinForTrackedTrip = false;
      _pausedOfflineOnTrackedTrip = false;
      return DriverGhostWatchdogDecision(
        hasRecentConnection: hasRecentConnection,
        pausedByOfflineSignal: false,
        shouldWarn3Min: false,
        shouldAutoRelease: false,
        connectedStagnantSeconds: 0,
      );
    }

    if (!hasRecentConnection) {
      _pausedOfflineOnTrackedTrip = true;
      // Si el corte ocurrió estando cerca del límite, asegura al menos 30 s de
      // margen extra al recuperar señal 4G para que sincronice avance antes de liberar.
      const maxHeldMs =
          (releaseThresholdSeconds - recoveryGraceMarginSeconds) * 1000;
      if (_connectedStagnantMs > maxHeldMs) {
        _connectedStagnantMs = maxHeldMs;
      }
      return DriverGhostWatchdogDecision(
        hasRecentConnection: false,
        pausedByOfflineSignal: true,
        shouldWarn3Min: false,
        shouldAutoRelease: false,
        connectedStagnantSeconds: connectedStagnantSeconds,
      );
    }

    _connectedStagnantMs += deltaMs;
    _pausedOfflineOnTrackedTrip = false;
    final stagnantSec = connectedStagnantSeconds;

    var warnNow = false;
    if (stagnantSec >= warnThresholdSeconds &&
        stagnantSec < releaseThresholdSeconds &&
        !_warned3MinForTrackedTrip) {
      _warned3MinForTrackedTrip = true;
      warnNow = true;
    }

    final releaseNow = stagnantSec >= releaseThresholdSeconds;

    return DriverGhostWatchdogDecision(
      hasRecentConnection: true,
      pausedByOfflineSignal: _pausedOfflineOnTrackedTrip,
      shouldWarn3Min: warnNow,
      shouldAutoRelease: releaseNow,
      connectedStagnantSeconds: stagnantSec,
    );
  }
}
