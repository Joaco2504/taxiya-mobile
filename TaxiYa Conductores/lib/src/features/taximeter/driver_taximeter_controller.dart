import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:taxiya_core/taxiya_core.dart';

/// Estado local privado del taxímetro de referencia (exclusivo del conductor, nunca sincronizado).
@immutable
class DriverTaximeterState {
  const DriverTaximeterState({
    this.baseFareArs = 0.0,
    this.per100mArs = 0.0,
    this.perWaitMinuteArs = 0.0,
    this.isRunning = false,
    this.isPaused = false,
    this.isWaitingManual = false,
    this.distanceMeters = 0.0,
    this.waitSeconds = 0,
    this.elapsedSeconds = 0,
    this.gpsActive = false,
    this.lastError,
  });

  final double baseFareArs;
  final double per100mArs;
  final double perWaitMinuteArs;
  final bool isRunning;
  final bool isPaused;
  final bool isWaitingManual;
  final double distanceMeters;
  final int waitSeconds;
  final int elapsedSeconds;
  final bool gpsActive;
  final String? lastError;

  int get fichasCount => (distanceMeters / 100.0).floor();
  int get billableWaitMinutes => (waitSeconds / 60.0).floor();

  double get totalArs =>
      baseFareArs +
      (fichasCount * per100mArs) +
      (billableWaitMinutes * perWaitMinuteArs);

  DriverTaximeterState copyWith({
    double? baseFareArs,
    double? per100mArs,
    double? perWaitMinuteArs,
    bool? isRunning,
    bool? isPaused,
    bool? isWaitingManual,
    double? distanceMeters,
    int? waitSeconds,
    int? elapsedSeconds,
    bool? gpsActive,
    String? lastError,
    bool clearError = false,
  }) {
    return DriverTaximeterState(
      baseFareArs: baseFareArs ?? this.baseFareArs,
      per100mArs: per100mArs ?? this.per100mArs,
      perWaitMinuteArs: perWaitMinuteArs ?? this.perWaitMinuteArs,
      isRunning: isRunning ?? this.isRunning,
      isPaused: isPaused ?? this.isPaused,
      isWaitingManual: isWaitingManual ?? this.isWaitingManual,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      waitSeconds: waitSeconds ?? this.waitSeconds,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      gpsActive: gpsActive ?? this.gpsActive,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }

  /// Formato monetario argentino (`$ 1.500,00`).
  static String formatArs(double value) {
    final safe = value.isFinite && value >= 0 ? value : 0.0;
    final fixed = safe.toStringAsFixed(2);
    final parts = fixed.split('.');
    final intDigits = parts[0];
    final decDigits = parts[1];
    final buf = StringBuffer();
    for (var i = 0; i < intDigits.length; i++) {
      if (i > 0 && (intDigits.length - i) % 3 == 0) {
        buf.write('.');
      }
      buf.write(intDigits[i]);
    }
    return '\$ ${buf.toString()},$decDigits';
  }

  static String formatDuration(int totalSeconds) {
    final s = totalSeconds < 0 ? 0 : totalSeconds;
    final hours = s ~/ 3600;
    final minutes = (s % 3600) ~/ 60;
    final secs = s % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:$mm:$ss';
    }
    return '$mm:$ss';
  }
}

class DriverTaximeterNotifier extends Notifier<DriverTaximeterState> {
  Timer? _clockTimer;
  StreamSubscription<Position>? _posSub;
  Position? _lastAcceptedPos;
  DateTime? _lastMoveAt;

  @override
  DriverTaximeterState build() {
    ref.onDispose(_stopTimersAndStream);
    try {
      final cfg = ref.watch(hiveCacheProvider).loadTaximeterConfig();
      return DriverTaximeterState(
        baseFareArs: cfg['base_fare'] ?? 0.0,
        per100mArs: cfg['per_100m'] ?? 0.0,
        perWaitMinuteArs: cfg['per_wait_min'] ?? 0.0,
      );
    } catch (_) {
      return const DriverTaximeterState();
    }
  }

  Future<void> updateRates({
    required double baseFare,
    required double per100m,
    required double perWaitMinute,
  }) async {
    final safeBase = baseFare < 0 ? 0.0 : baseFare;
    final safe100m = per100m < 0 ? 0.0 : per100m;
    final safeWait = perWaitMinute < 0 ? 0.0 : perWaitMinute;

    try {
      await ref
          .read(hiveCacheProvider)
          .saveTaximeterConfig(
            baseFare: safeBase,
            per100m: safe100m,
            perWaitMinute: safeWait,
          );
    } catch (_) {
      // Tolerante en pruebas sin caja Hive abierta.
    }

    state = state.copyWith(
      baseFareArs: safeBase,
      per100mArs: safe100m,
      perWaitMinuteArs: safeWait,
      clearError: true,
    );
  }

  Future<void> start() async {
    _stopTimersAndStream();
    _lastAcceptedPos = null;
    _lastMoveAt = null;

    state = state.copyWith(
      isRunning: true,
      isPaused: false,
      isWaitingManual: false,
      distanceMeters: 0.0,
      waitSeconds: 0,
      elapsedSeconds: 0,
      gpsActive: false,
      clearError: true,
    );

    _startClock();
    await _startGpsTracking();
  }

  void pause() {
    if (!state.isRunning || state.isPaused) return;
    _stopTimersAndStream();
    _lastAcceptedPos = null;
    state = state.copyWith(isPaused: true, gpsActive: false);
  }

  Future<void> resume() async {
    if (!state.isRunning || !state.isPaused) return;
    state = state.copyWith(isPaused: false, clearError: true);
    _startClock();
    await _startGpsTracking();
  }

  void toggleManualWait() {
    state = state.copyWith(isWaitingManual: !state.isWaitingManual);
  }

  void reset() {
    _stopTimersAndStream();
    _lastAcceptedPos = null;
    _lastMoveAt = null;
    state = state.copyWith(
      isRunning: false,
      isPaused: false,
      isWaitingManual: false,
      distanceMeters: 0.0,
      waitSeconds: 0,
      elapsedSeconds: 0,
      gpsActive: false,
      clearError: true,
    );
  }

  @visibleForTesting
  void addSampleMeters(double meters) {
    if (meters <= 0) return;
    state = state.copyWith(distanceMeters: state.distanceMeters + meters);
  }

  @visibleForTesting
  void addWaitSeconds(int seconds) {
    if (seconds <= 0) return;
    state = state.copyWith(waitSeconds: state.waitSeconds + seconds);
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!state.isRunning || state.isPaused) return;
      final now = DateTime.now();
      final stalledByGps =
          _lastMoveAt != null && now.difference(_lastMoveAt!).inSeconds >= 8;
      final lowSpeed =
          _lastAcceptedPos != null &&
          _lastAcceptedPos!.speed >= 0 &&
          _lastAcceptedPos!.speed < 1.2;
      final shouldCountWait =
          state.isWaitingManual || (state.gpsActive && (stalledByGps || lowSpeed));

      state = state.copyWith(
        elapsedSeconds: state.elapsedSeconds + 1,
        waitSeconds: shouldCountWait ? state.waitSeconds + 1 : state.waitSeconds,
      );
    });
  }

  Future<void> _startGpsTracking() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        state = state.copyWith(
          gpsActive: false,
          lastError: 'El GPS está apagado. Encendelo para medir distancia.',
        );
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        state = state.copyWith(
          gpsActive: false,
          lastError: 'Falta permiso de ubicación para medir cuadras por GPS.',
        );
        return;
      }

      _posSub?.cancel();
      _posSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 5,
        ),
      ).listen(
        _onGpsPosition,
        onError: (_) {
          state = state.copyWith(
            gpsActive: false,
            lastError: 'Señal GPS inestable. Usá Contar espera si estás frenado.',
          );
        },
      );
      state = state.copyWith(gpsActive: true, clearError: true);
    } catch (_) {
      state = state.copyWith(
        gpsActive: false,
        lastError: 'No pudimos conectar con el GPS del teléfono.',
      );
    }
  }

  void _onGpsPosition(Position pos) {
    if (!state.isRunning || state.isPaused) return;
    if (pos.accuracy > 35.0) return;

    final now = DateTime.now();
    final prev = _lastAcceptedPos;
    if (prev == null) {
      _lastAcceptedPos = pos;
      _lastMoveAt = now;
      state = state.copyWith(gpsActive: true, clearError: true);
      return;
    }

    final deltaMeters = haversineDistanceMeters(
      prev.latitude,
      prev.longitude,
      pos.latitude,
      pos.longitude,
    );
    if (deltaMeters < 6.0) return;

    final elapsedSec = pos.timestamp
        .difference(prev.timestamp)
        .inMilliseconds
        .abs() /
        1000.0;
    if (elapsedSec > 0 && (deltaMeters / elapsedSec) > 250.0) {
      // Descarta saltos imposibles por rebote de antena.
      return;
    }

    _lastAcceptedPos = pos;
    _lastMoveAt = now;
    state = state.copyWith(
      distanceMeters: state.distanceMeters + deltaMeters,
      gpsActive: true,
      clearError: true,
    );
  }

  void _stopTimersAndStream() {
    _clockTimer?.cancel();
    _clockTimer = null;
    unawaited(_posSub?.cancel());
    _posSub = null;
  }
}

final driverTaximeterProvider =
    NotifierProvider<DriverTaximeterNotifier, DriverTaximeterState>(
      DriverTaximeterNotifier.new,
    );
