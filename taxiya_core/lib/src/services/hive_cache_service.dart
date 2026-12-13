import 'dart:convert';
import 'package:hive_flutter/hive_flutter.dart';
import '../config/taxiya_env.dart';
import '../models/taxiya_models.dart';
import '../utils/postgis_utils.dart';

/// Caché offline con Hive para zonas periféricas con cortes de señal 4G.
class HiveCacheService {
  const HiveCacheService();

  Box<dynamic> get _coreBox => Hive.box<dynamic>(TaxiyaEnv.hiveCoreBox);
  Box<dynamic> get _settingsBox => Hive.box<dynamic>(TaxiyaEnv.hiveSettingsBox);

  // ---- Localidades ----
  Future<void> saveLocalities(List<Locality> items) async {
    final encoded = jsonEncode(items.map((e) => e.toCacheJson()).toList());
    await _coreBox.put('localities', encoded);
  }

  List<Locality> loadLocalities() {
    final raw = _coreBox.get('localities') as String?;
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((e) => Locality.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  // ---- Empresas privadas ----
  Future<void> saveCompanies(List<TaxiCompany> items) async {
    final encoded = jsonEncode(items.map((e) => e.toCacheJson()).toList());
    await _coreBox.put('taxi_companies', encoded);
  }

  List<TaxiCompany> loadCompanies() {
    final raw = _coreBox.get('taxi_companies') as String?;
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((e) => TaxiCompany.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  // ---- Puntos de referencia ----
  Future<void> saveLandmarks(String localityId, List<Landmark> items) async {
    final encoded = jsonEncode(items.map((e) => e.toCacheJson()).toList());
    await _coreBox.put('landmarks_$localityId', encoded);
  }

  List<Landmark> loadLandmarks(String localityId) {
    final raw = _coreBox.get('landmarks_$localityId') as String?;
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((e) => Landmark.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  // ---- Perfil y legajo actual ----
  Future<void> saveProfile(Profile profile) async {
    await _coreBox.put('current_profile', jsonEncode(profile.toCacheJson()));
  }

  Profile? loadProfile() {
    final raw = _coreBox.get('current_profile') as String?;
    if (raw == null || raw.isEmpty) return null;
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return Profile.fromJson(map);
  }

  Future<void> saveDriverDetails(DriverDetails details) async {
    await _coreBox.put('driver_details', jsonEncode(details.toCacheJson()));
  }

  DriverDetails? loadDriverDetails() {
    final raw = _coreBox.get('driver_details') as String?;
    if (raw == null || raw.isEmpty) return null;
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return DriverDetails.fromJson(map);
  }

  Future<void> clearUserCache() async {
    await _coreBox.delete('current_profile');
    await _coreBox.delete('driver_details');
  }

  // ---- Preferencias locales y respaldo sin señal ----
  String get themeMode =>
      (_settingsBox.get('theme_mode') as String?) ?? 'system';
  Future<void> setThemeMode(String value) =>
      _settingsBox.put('theme_mode', value);

  bool get notifyTrips => (_settingsBox.get('notify_trips') as bool?) ?? true;
  Future<void> setNotifyTrips(bool value) =>
      _settingsBox.put('notify_trips', value);

  bool get notifyPromos => (_settingsBox.get('notify_promos') as bool?) ?? true;
  Future<void> setNotifyPromos(bool value) =>
      _settingsBox.put('notify_promos', value);

  bool get simpleMode =>
      (_settingsBox.get('passenger_simple_mode') as bool?) ?? false;
  Future<void> setSimpleMode(bool value) =>
      _settingsBox.put('passenger_simple_mode', value);

  bool get driverTtsEnabled =>
      (_settingsBox.get('driver_tts_enabled') as bool?) ?? true;
  Future<void> setDriverTtsEnabled(bool value) =>
      _settingsBox.put('driver_tts_enabled', value);

  bool get driverWelcomeOnboardingCompleted =>
      (_settingsBox.get('driver_welcome_onboarding_seen') as bool?) ?? false;
  Future<void> setDriverWelcomeOnboardingCompleted(bool value) =>
      _settingsBox.put('driver_welcome_onboarding_seen', value);

  /// Configuración local privada del taxímetro de referencia (nunca se envía a Supabase).
  Map<String, double> loadTaximeterConfig() {
    final raw = _settingsBox.get('driver_taximeter_config');
    if (raw is Map) {
      return <String, double>{
        'base_fare': (raw['base_fare'] as num?)?.toDouble() ?? 0.0,
        'per_100m': (raw['per_100m'] as num?)?.toDouble() ?? 0.0,
        'per_wait_min': (raw['per_wait_min'] as num?)?.toDouble() ?? 0.0,
      };
    }
    return const <String, double>{
      'base_fare': 0.0,
      'per_100m': 0.0,
      'per_wait_min': 0.0,
    };
  }

  Future<void> saveTaximeterConfig({
    required double baseFare,
    required double per100m,
    required double perWaitMinute,
  }) async {
    await _settingsBox.put('driver_taximeter_config', <String, double>{
      'base_fare': baseFare < 0 ? 0 : baseFare,
      'per_100m': per100m < 0 ? 0 : per100m,
      'per_wait_min': perWaitMinute < 0 ? 0 : perWaitMinute,
    });
  }

  String? get driverMobileUnit =>
      _settingsBox.get('driver_mobile_unit') as String?;
  Future<void> setDriverMobileUnit(String? value) async {
    if (value == null || value.trim().isEmpty) {
      await _settingsBox.delete('driver_mobile_unit');
    } else {
      await _settingsBox.put('driver_mobile_unit', value.trim());
    }
  }

  /// Guarda la última coordenada pendiente si falla el 4G para reintentar al volver la señal.
  Future<void> savePendingGps(GeoPoint point) async {
    await saveLastKnownGps(point);
    await _coreBox.put('pending_gps', {
      'lat': point.lat,
      'lng': point.lng,
      'ts': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Guarda siempre la última coordenada GPS real en Hive (no se borra al sincronizar 4G)
  /// para respaldar el SMS de pánico sin internet.
  Future<void> saveLastKnownGps(GeoPoint point) async {
    await _coreBox.put('last_known_gps', <String, dynamic>{
      'lat': point.lat,
      'lng': point.lng,
      'ts': DateTime.now().toUtc().toIso8601String(),
    });
  }

  GeoPoint? loadLastKnownGps() {
    final raw = _coreBox.get('last_known_gps');
    if (raw is Map) {
      final lat = (raw['lat'] as num?)?.toDouble();
      final lng = (raw['lng'] as num?)?.toDouble();
      if (lat != null && lng != null) {
        return GeoPoint(lat: lat, lng: lng);
      }
    }
    return loadPendingGps();
  }

  GeoPoint? loadPendingGps() {
    final raw = _coreBox.get('pending_gps');
    if (raw is Map) {
      final lat = (raw['lat'] as num?)?.toDouble();
      final lng = (raw['lng'] as num?)?.toDouble();
      if (lat != null && lng != null) {
        return GeoPoint(lat: lat, lng: lng);
      }
    }
    return null;
  }

  Future<void> clearPendingGps() => _coreBox.delete('pending_gps');

  // ---- Caché y cola offline de viajes (Fase 4) ----

  Future<void> saveActiveTrip(Trip? trip) async {
    if (trip == null || trip.status.isTerminal) {
      await _coreBox.delete('active_trip');
      return;
    }
    await _coreBox.put('active_trip', jsonEncode(trip.toCacheJson()));
  }

  Trip? loadActiveTrip() {
    final raw = _coreBox.get('active_trip') as String?;
    if (raw == null || raw.isEmpty) return null;
    try {
      return Trip.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLastCompletedTrip(Trip trip) async {
    await _coreBox.put('last_completed_trip', jsonEncode(trip.toCacheJson()));
  }

  Trip? loadLastCompletedTrip() {
    final raw = _coreBox.get('last_completed_trip') as String?;
    if (raw == null || raw.isEmpty) return null;
    try {
      return Trip.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null;
    }
  }

  Future<void> savePassengerTripHistory(
    String passengerId,
    List<Trip> trips,
  ) async {
    final encoded = jsonEncode(trips.map((e) => e.toCacheJson()).toList());
    await _coreBox.put('passenger_trip_history_$passengerId', encoded);
  }

  List<Trip> loadPassengerTripHistory(String passengerId) {
    final raw = _coreBox.get('passenger_trip_history_$passengerId') as String?;
    if (raw == null || raw.isEmpty) return const <Trip>[];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => Trip.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const <Trip>[];
    }
  }

  Future<void> savePendingReturnBaseTrip(Trip? trip) async {
    if (trip == null) {
      await _coreBox.delete('pending_return_trip');
      return;
    }
    await _coreBox.put('pending_return_trip', jsonEncode(trip.toCacheJson()));
  }

  Trip? loadPendingReturnBaseTrip() {
    final raw = _coreBox.get('pending_return_trip') as String?;
    if (raw == null || raw.isEmpty) return null;
    try {
      return Trip.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null;
    }
  }

  Future<void> enqueueTripMutation(Map<String, dynamic> mutation) async {
    final items = loadPendingTripMutations();
    items.add(mutation);
    await _coreBox.put('pending_trip_mutations', jsonEncode(items));
  }

  List<Map<String, dynamic>> loadPendingTripMutations() {
    final raw = _coreBox.get('pending_trip_mutations') as String?;
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> replacePendingTripMutations(
    List<Map<String, dynamic>> items,
  ) async {
    if (items.isEmpty) {
      await _coreBox.delete('pending_trip_mutations');
      return;
    }
    await _coreBox.put('pending_trip_mutations', jsonEncode(items));
  }

  Future<void> saveDriverBadges(
    String driverId,
    List<DriverBadge> badges,
  ) async {
    final encoded = jsonEncode(badges.map((e) => e.toCacheJson()).toList());
    await _coreBox.put('driver_badges_$driverId', encoded);
  }

  List<DriverBadge> loadDriverBadges(String driverId) {
    final raw = _coreBox.get('driver_badges_$driverId') as String?;
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => DriverBadge.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveDriverTripsHistory(String driverId, List<Trip> trips) async {
    final encoded = jsonEncode(trips.map((e) => e.toCacheJson()).toList());
    await _coreBox.put('driver_trips_$driverId', encoded);
  }

  List<Trip> loadDriverTripsHistory(String driverId) {
    final raw = _coreBox.get('driver_trips_$driverId') as String?;
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => Trip.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  // ---- Registro local de horas conectado del chofer ----

  Future<void> recordOnlineSessionStart([DateTime? now]) async {
    final ts = (now ?? DateTime.now()).toUtc().toIso8601String();
    final current = _coreBox.get('driver_online_session_start') as String?;
    if (current == null || current.isEmpty) {
      await _coreBox.put('driver_online_session_start', ts);
    }
  }

  Future<void> recordOnlineSessionStop([DateTime? now]) async {
    final startRaw = _coreBox.get('driver_online_session_start') as String?;
    await _coreBox.delete('driver_online_session_start');
    if (startRaw == null || startRaw.isEmpty) return;
    final start = DateTime.tryParse(startRaw);
    if (start == null) return;
    final end = (now ?? DateTime.now()).toUtc();
    if (!end.isAfter(start)) return;

    final sessions = _loadOnlineSessions();
    sessions.add(<String, String>{
      'start': start.toIso8601String(),
      'end': end.toIso8601String(),
    });
    // Conservamos últimos 45 días para mantener liviano el almacenamiento local.
    final cutoff = end.subtract(const Duration(days: 45));
    final recent = sessions.where((item) {
      final parsedEnd = DateTime.tryParse(item['end'] ?? '');
      return parsedEnd == null || parsedEnd.isAfter(cutoff);
    }).toList();
    await _coreBox.put('driver_online_sessions', jsonEncode(recent));
  }

  double calculateOnlineHoursSince(DateTime since, [DateTime? now]) {
    final sinceUtc = since.toUtc();
    final currentUtc = (now ?? DateTime.now()).toUtc();
    var totalSeconds = 0;

    for (final item in _loadOnlineSessions()) {
      final s = DateTime.tryParse(item['start'] ?? '');
      final e = DateTime.tryParse(item['end'] ?? '');
      if (s == null || e == null) continue;
      final effectiveStart = s.isBefore(sinceUtc) ? sinceUtc : s;
      if (e.isAfter(effectiveStart)) {
        totalSeconds += e.difference(effectiveStart).inSeconds;
      }
    }

    final activeStartRaw =
        _coreBox.get('driver_online_session_start') as String?;
    if (activeStartRaw != null && activeStartRaw.isNotEmpty) {
      final activeStart = DateTime.tryParse(activeStartRaw);
      if (activeStart != null && currentUtc.isAfter(activeStart)) {
        final effectiveStart = activeStart.isBefore(sinceUtc)
            ? sinceUtc
            : activeStart;
        if (currentUtc.isAfter(effectiveStart)) {
          totalSeconds += currentUtc.difference(effectiveStart).inSeconds;
        }
      }
    }

    return totalSeconds / 3600.0;
  }

  List<Map<String, String>> _loadOnlineSessions() {
    final raw = _coreBox.get('driver_online_sessions') as String?;
    if (raw == null || raw.isEmpty) return <Map<String, String>>[];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((e) => Map<String, String>.from(e as Map)).toList();
    } catch (_) {
      return <Map<String, String>>[];
    }
  }

  // ---- Configuración de metas (badge_configs) y niveles conocidos por categoría ----

  Future<void> saveBadgeConfigs(
    String localityId,
    List<BadgeConfig> configs,
  ) async {
    final encoded = jsonEncode(configs.map((e) => e.toCacheJson()).toList());
    await _coreBox.put('badge_configs_$localityId', encoded);
  }

  List<BadgeConfig> loadBadgeConfigs(String localityId) {
    final raw = _coreBox.get('badge_configs_$localityId') as String?;
    if (raw == null || raw.isEmpty) return const <BadgeConfig>[];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => BadgeConfig.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const <BadgeConfig>[];
    }
  }

  Future<void> saveKnownBadgeLevels(
    String driverId,
    Map<String, int> levels,
  ) async {
    await _coreBox.put('known_badge_levels_$driverId', jsonEncode(levels));
  }

  Map<String, int> loadKnownBadgeLevels(String driverId) {
    final raw = _coreBox.get('known_badge_levels_$driverId') as String?;
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (String k, dynamic v) => MapEntry<String, int>(k, (v as num).toInt()),
      );
    } catch (_) {
      return <String, int>{};
    }
  }

  // ---- Publicidad unificada (`core`), Suscripciones y Beneficios Premium ----

  /// Guarda o elimina el último banner unificado recibido desde `core.get_active_banner`.
  Future<void> saveCoreBanner(
    String cacheKey,
    Map<String, dynamic>? bannerJson,
  ) async {
    final key = 'core_banner_$cacheKey';
    if (bannerJson == null) {
      await _coreBox.delete(key);
      return;
    }
    await _coreBox.put(key, jsonEncode(bannerJson));
  }

  /// Carga el último banner de `core` cacheado para respaldo ante falta de señal.
  Map<String, dynamic>? loadCoreBanner(String cacheKey) {
    final raw = _coreBox.get('core_banner_$cacheKey') as String?;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveFavoriteDrivers(
    String passengerId,
    List<FavoriteDriverEntry> items,
  ) async {
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await _coreBox.put('favorite_drivers_$passengerId', encoded);
  }

  List<FavoriteDriverEntry> loadFavoriteDrivers(String passengerId) {
    final raw = _coreBox.get('favorite_drivers_$passengerId') as String?;
    if (raw == null || raw.isEmpty) return const <FavoriteDriverEntry>[];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map(
            (e) => FavoriteDriverEntry.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList();
    } catch (_) {
      return const <FavoriteDriverEntry>[];
    }
  }

  String get driverOrderSoundPreset =>
      (_settingsBox.get('driver_order_sound_preset') as String?) ?? 'classic';

  Future<void> setDriverOrderSoundPreset(String presetCode) =>
      _settingsBox.put('driver_order_sound_preset', presetCode);

  Future<void> saveSubscriptionOverride(
    String userId,
    SubscriptionTier tier,
    DateTime? expiresAt,
  ) async {
    await _coreBox.put(
      'subscription_override_$userId',
      jsonEncode(<String, dynamic>{
        'tier': tier.dbValue,
        'expires_at': expiresAt?.toIso8601String(),
      }),
    );
  }

  SubscriptionTier? loadSubscriptionOverride(String userId) {
    final raw = _coreBox.get('subscription_override_$userId') as String?;
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final expRaw = map['expires_at'] as String?;
      if (expRaw != null && expRaw.isNotEmpty) {
        final exp = DateTime.tryParse(expRaw);
        if (exp != null && exp.isBefore(DateTime.now())) {
          return SubscriptionTier.free;
        }
      }
      return SubscriptionTier.fromString(map['tier'] as String?);
    } catch (_) {
      return null;
    }
  }
}
