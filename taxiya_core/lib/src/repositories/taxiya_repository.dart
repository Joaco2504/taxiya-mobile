import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/taxiya_env.dart';
import '../models/taxiya_models.dart';
import '../services/hive_cache_service.dart';
import '../utils/postgis_utils.dart';

/// Metadatos públicos del chofer asociados a `driver_details`.
@immutable
class DriverPublicMeta {
  const DriverPublicMeta({
    required this.userId,
    required this.fullName,
    required this.avatarUrl,
    required this.localityId,
    required this.accountStatus,
  });

  final String userId;
  final String? fullName;
  final String? avatarUrl;
  final String? localityId;
  final TaxiyaAccountStatus accountStatus;
}

/// Vista combinada de un taxi en línea para el mapa en tiempo real.
@immutable
class OnlineDriverView {
  const OnlineDriverView({
    required this.details,
    this.driverName,
    this.avatarUrl,
    this.localityId,
    this.company,
  });

  final DriverDetails details;
  final String? driverName;
  final String? avatarUrl;
  final String? localityId;
  final TaxiCompany? company;

  bool get isPrivateCompany => company != null;
  bool get isGpsStale => details.isGpsStale;
  GeoPoint? get location => details.currentLocation;

  String get displayTitle {
    final trimmed = driverName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    if (details.carModel != null && details.carModel!.isNotEmpty) {
      return '${details.carBrand ?? ''} ${details.carModel}'.trim();
    }
    return 'Taxi habilitado';
  }
}

/// Repositorio central para operaciones Supabase (`taxiya`) + respaldo offline en Hive.
class TaxiyaRepository {
  TaxiyaRepository({
    required this.client,
    required this.cache,
    @visibleForTesting this.rpcCaller,
  });

  final SupabaseClient client;
  final HiveCacheService cache;

  @visibleForTesting
  final Future<dynamic> Function(String fnName, Map<String, dynamic> params)?
  rpcCaller;

  final Map<String, DriverPublicMeta> _driverMetaCache = {};

  SupabaseClient get _client => client;
  HiveCacheService get _cache => cache;

  // ---- Localidades y Empresas ----

  Future<List<Locality>> fetchLocalities() async {
    try {
      final rows = await _client
          .from('localities')
          .select()
          .eq('is_active', true)
          .order('name', ascending: true);
      final items = (rows as List<dynamic>)
          .map((e) => Locality.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      await _cache.saveLocalities(items);
      return items;
    } catch (_) {
      return _cache.loadLocalities();
    }
  }

  Future<List<TaxiCompany>> fetchCompanies({String? localityId}) async {
    try {
      final rows = await _client
          .from('taxi_companies')
          .select()
          .eq('is_active', true)
          .order('name', ascending: true);
      final all = (rows as List<dynamic>)
          .map((e) => TaxiCompany.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      await _cache.saveCompanies(all);
      if (localityId == null) return all;
      return all.where((c) => c.localityId == localityId).toList();
    } catch (_) {
      final cached = _cache.loadCompanies();
      if (localityId == null) return cached;
      return cached.where((c) => c.localityId == localityId).toList();
    }
  }

  // ---- Perfiles y Autenticación ----

  Future<Profile?> fetchProfile(String userId) async {
    try {
      final row = await _client
          .from('profiles')
          .select()
          .eq('id', userId)
          .maybeSingle();
      if (row == null) return null;
      final profile = Profile.fromJson(Map<String, dynamic>.from(row));
      await _cache.saveProfile(profile);
      return profile;
    } catch (_) {
      final cached = _cache.loadProfile();
      if (cached != null && cached.id == userId) return cached;
      rethrow;
    }
  }

  Stream<Profile?> watchProfile(String userId) {
    return _client
        .from('profiles')
        .stream(primaryKey: const <String>['id'])
        .eq('id', userId)
        .map((List<Map<String, dynamic>> rows) {
          if (rows.isEmpty) return null;
          final profile = Profile.fromJson(rows.first);
          unawaited(_cache.saveProfile(profile));
          return profile;
        });
  }

  Future<Profile> upsertProfile({
    required String userId,
    required TaxiyaRole role,
    String? fullName,
    String? phone,
    String? email,
    String? localityId,
    String? avatarUrl,
    TaxiyaAccountStatus? accountStatus,
    String? themeMode,
    bool? notifyPromos,
  }) async {
    final payload = <String, dynamic>{
      'id': userId,
      'role': role.name,
      'full_name': ?fullName?.trim(),
      'phone': ?phone?.trim(),
      'email': ?email?.trim(),
      'locality_id': ?localityId,
      'avatar_url': ?avatarUrl,
      'account_status': ?accountStatus?.name,
      'theme_mode': ?themeMode,
      'notify_promos': ?notifyPromos,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    final row = await _client
        .from('profiles')
        .upsert(payload, onConflict: 'id')
        .select()
        .single();
    final profile = Profile.fromJson(Map<String, dynamic>.from(row));
    await _cache.saveProfile(profile);
    return profile;
  }

  Future<Profile> updateProfileFields(
    String userId,
    Map<String, dynamic> fields,
  ) async {
    final payload = <String, dynamic>{
      ...fields,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final row = await _client
        .from('profiles')
        .update(payload)
        .eq('id', userId)
        .select()
        .single();
    final profile = Profile.fromJson(Map<String, dynamic>.from(row));
    await _cache.saveProfile(profile);
    return profile;
  }

  /// Lee nombre, teléfono y avatar de un pasajero sin pisar `current_profile` en Hive.
  Future<Profile?> fetchPublicProfileReadOnly(String userId) async {
    try {
      final row = await _client
          .from('profiles')
          .select()
          .eq('id', userId)
          .maybeSingle();
      if (row == null) return null;
      return Profile.fromJson(Map<String, dynamic>.from(row));
    } catch (_) {
      return null;
    }
  }

  Future<void> updateAuthEmail(String email) async {
    await _client.auth.updateUser(UserAttributes(email: email.trim()));
  }

  // ---- Legajo y Ubicación de Taxistas ----

  Future<DriverDetails?> fetchDriverDetails(String userId) async {
    try {
      final row = await _client
          .from('driver_details')
          .select()
          .eq('user_id', userId)
          .maybeSingle();
      if (row == null) return null;
      final details = DriverDetails.fromJson(Map<String, dynamic>.from(row));
      await _cache.saveDriverDetails(details);
      return details;
    } catch (_) {
      final cached = _cache.loadDriverDetails();
      if (cached != null && cached.userId == userId) return cached;
      rethrow;
    }
  }

  Stream<DriverDetails?> watchDriverDetails(String userId) {
    return _client
        .from('driver_details')
        .stream(primaryKey: const <String>['user_id'])
        .eq('user_id', userId)
        .map((List<Map<String, dynamic>> rows) {
          if (rows.isEmpty) return null;
          final details = DriverDetails.fromJson(rows.first);
          unawaited(_cache.saveDriverDetails(details));
          return details;
        });
  }

  Future<DriverDetails> upsertDriverDetails(Map<String, dynamic> fields) async {
    final payload = <String, dynamic>{
      ...fields,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final row = await _client
        .from('driver_details')
        .upsert(payload, onConflict: 'user_id')
        .select()
        .single();
    final details = DriverDetails.fromJson(Map<String, dynamic>.from(row));
    await _cache.saveDriverDetails(details);
    return details;
  }

  Future<DriverDetails> updateDriverPrivacy({
    required String userId,
    bool? showPlatePublic,
    bool? showPermitPublic,
  }) async {
    final fields = <String, dynamic>{
      'show_plate_public': ?showPlatePublic,
      'show_permit_public': ?showPermitPublic,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final row = await _client
        .from('driver_details')
        .update(fields)
        .eq('user_id', userId)
        .select()
        .single();
    final details = DriverDetails.fromJson(Map<String, dynamic>.from(row));
    await _cache.saveDriverDetails(details);
    return details;
  }

  Future<void> setDriverOnlineStatus({
    required String userId,
    required bool isOnline,
    GeoPoint? location,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final payload = <String, dynamic>{
      'is_online': isOnline,
      if (!isOnline) 'is_street_busy': false,
      'updated_at': nowIso,
      if (location != null)
        'current_location': toPostGisEwkt(location.lat, location.lng),
      if (location != null) 'last_location_at': nowIso,
    };
    await _client.from('driver_details').update(payload).eq('user_id', userId);
    if (isOnline) {
      await _cache.recordOnlineSessionStart();
    } else {
      await _cache.recordOnlineSessionStop();
    }
    if (location != null) {
      await _cache.clearPendingGps();
    }
  }

  /// Activa o desactiva "Ocupado (viaje de la calle)" sin cortar la sesión En línea.
  Future<void> setDriverStreetBusy({
    required String userId,
    required bool isStreetBusy,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await _client
        .from('driver_details')
        .update(<String, dynamic>{
          'is_street_busy': isStreetBusy,
          'updated_at': nowIso,
        })
        .eq('user_id', userId);
  }

  /// Actualiza fechas de vencimiento de documentación del chofer en `taxiya.driver_details`.
  Future<DriverDetails> updateDriverDocumentExpiries({
    required String userId,
    DateTime? permitExpiryDate,
    DateTime? licenseExpiryDate,
    DateTime? insuranceExpiryDate,
    DateTime? rtvExpiryDate,
  }) async {
    String? fmt(DateTime? d) => d?.toIso8601String().split('T').first;
    final payload = <String, dynamic>{
      if (permitExpiryDate != null) 'permit_expiry_date': fmt(permitExpiryDate),
      if (licenseExpiryDate != null)
        'license_expiry_date': fmt(licenseExpiryDate),
      if (insuranceExpiryDate != null)
        'insurance_expiry_date': fmt(insuranceExpiryDate),
      if (rtvExpiryDate != null) 'rtv_expiry_date': fmt(rtvExpiryDate),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final row = await _client
        .from('driver_details')
        .update(payload)
        .eq('user_id', userId)
        .select()
        .single();
    final details = DriverDetails.fromJson(Map<String, dynamic>.from(row));
    await _cache.saveDriverDetails(details);
    return details;
  }

  Future<void> pushDriverLocation({
    required String userId,
    required GeoPoint point,
  }) async {
    await _cache.saveLastKnownGps(point);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    try {
      await _client
          .from('driver_details')
          .update(<String, dynamic>{
            'current_location': toPostGisEwkt(point.lat, point.lng),
            'last_location_at': nowIso,
            'updated_at': nowIso,
          })
          .eq('user_id', userId);
      await _cache.clearPendingGps();
    } catch (_) {
      await _cache.savePendingGps(point);
      rethrow;
    }
  }

  /// Flujo en tiempo real de taxis en línea filtrados por localidad.
  Stream<List<OnlineDriverView>> watchOnlineDrivers({
    required String localityId,
    Locality? locality,
    List<TaxiCompany> companies = const [],
  }) {
    final companyById = <String, TaxiCompany>{
      for (final c in companies) c.id: c,
    };

    return _client
        .from('driver_details')
        .stream(primaryKey: const <String>['user_id'])
        .eq('is_online', true)
        .asyncMap((List<Map<String, dynamic>> rows) async {
          final drivers = rows
              .map((r) => DriverDetails.fromJson(r))
              .where((d) => d.currentLocation != null && !d.isStreetBusy)
              .toList();
          if (drivers.isEmpty) return const <OnlineDriverView>[];

          await _ensureDriverMetaLoaded(drivers.map((d) => d.userId));

          final filtered = <OnlineDriverView>[];
          for (final driver in drivers) {
            final meta = _driverMetaCache[driver.userId];
            final company = driver.companyId != null
                ? companyById[driver.companyId!]
                : null;

            if (meta != null) {
              if (meta.accountStatus != TaxiyaAccountStatus.active) continue;
              if (meta.localityId != null && meta.localityId != localityId) {
                continue;
              }
            } else if (company != null) {
              if (company.localityId != localityId) continue;
            } else if (locality != null && driver.currentLocation != null) {
              final maxMeters = (locality.radiusKm + 15.0) * 1000.0;
              final dist = haversineDistanceMeters(
                locality.center.lat,
                locality.center.lng,
                driver.currentLocation!.lat,
                driver.currentLocation!.lng,
              );
              if (dist > maxMeters) continue;
            }

            filtered.add(
              OnlineDriverView(
                details: driver,
                driverName: meta?.fullName,
                avatarUrl: meta?.avatarUrl,
                localityId: meta?.localityId ?? company?.localityId,
                company: company,
              ),
            );
          }
          return filtered;
        });
  }

  Future<void> _ensureDriverMetaLoaded(Iterable<String> userIds) async {
    final missing = userIds
        .where((id) => !_driverMetaCache.containsKey(id))
        .toList();
    if (missing.isEmpty) return;
    try {
      final rows = await _client
          .from('profiles')
          .select('id, full_name, avatar_url, locality_id, account_status')
          .inFilter('id', missing);
      for (final raw in rows as List<dynamic>) {
        final map = Map<String, dynamic>.from(raw as Map);
        final id = map['id'] as String;
        _driverMetaCache[id] = DriverPublicMeta(
          userId: id,
          fullName: map['full_name'] as String?,
          avatarUrl: map['avatar_url'] as String?,
          localityId: map['locality_id'] as String?,
          accountStatus: TaxiyaAccountStatus.fromString(
            map['account_status'] as String?,
          ),
        );
      }
    } catch (_) {
      // Si RLS restringe lectura cruzada de perfiles, continuamos con el filtrado espacial y de empresa.
    }
  }

  // ---- Puntos de referencia públicos y privados ----

  Future<List<Landmark>> fetchLandmarks({
    required String localityId,
    String? userId,
  }) async {
    try {
      final rows = await _client
          .from('landmarks')
          .select()
          .eq('locality_id', localityId)
          .order('name', ascending: true);
      final items = (rows as List<dynamic>)
          .map((e) => Landmark.fromJson(Map<String, dynamic>.from(e as Map)))
          .where(
            (l) =>
                (l.isPublic && l.status == 'approved') ||
                (userId != null && !l.isPublic && l.createdBy == userId),
          )
          .toList();
      await _cache.saveLandmarks(localityId, items);
      return items;
    } catch (_) {
      return _cache.loadLandmarks(localityId);
    }
  }

  Future<Landmark> createLandmark({
    required String localityId,
    required String name,
    required String category,
    required GeoPoint location,
    required bool isPublic,
    required String createdBy,
  }) async {
    final payload = <String, dynamic>{
      'locality_id': localityId,
      'name': name.trim(),
      'category': category.trim(),
      'location': toPostGisEwkt(location.lat, location.lng),
      'is_public': isPublic,
      'status': isPublic ? 'pending' : 'approved',
      'created_by': createdBy,
    };
    final row = await _client
        .from('landmarks')
        .insert(payload)
        .select()
        .single();
    return Landmark.fromJson(Map<String, dynamic>.from(row));
  }

  Future<void> deletePersonalLandmark(String landmarkId) async {
    await _client
        .from('landmarks')
        .delete()
        .eq('id', landmarkId)
        .eq('is_public', false);
  }

  // ---- Storage (taxiya_private / taxiya_public) ----

  Future<String> uploadPrivateImage({
    required String userId,
    required String docKey,
    required Uint8List jpegBytes,
  }) async {
    final path = '$userId/$docKey.jpg';
    await _client.storage
        .from(TaxiyaEnv.bucketPrivate)
        .uploadBinary(
          path,
          jpegBytes,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: true,
          ),
        );
    return path;
  }

  Future<String> uploadPublicImage({
    required String userId,
    required String folder,
    required Uint8List jpegBytes,
  }) async {
    final path = '$folder/$userId.jpg';
    await _client.storage
        .from(TaxiyaEnv.bucketPublic)
        .uploadBinary(
          path,
          jpegBytes,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: true,
          ),
        );
    final publicUrl = _client.storage
        .from(TaxiyaEnv.bucketPublic)
        .getPublicUrl(path);
    return '$publicUrl?v=${DateTime.now().millisecondsSinceEpoch}';
  }

  Future<String> resolvePrivateSignedUrl(
    String pathOrUrl, {
    int expiresInSeconds = 300,
  }) async {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return pathOrUrl;
    }
    return _client.storage
        .from(TaxiyaEnv.bucketPrivate)
        .createSignedUrl(pathOrUrl, expiresInSeconds);
  }

  // ---- Motor de Viajes en Tiempo Real (Fase 4) ----

  /// Crea un pedido nuevo (`searching`) en `taxiya.trips`.
  Future<Trip> createTrip({
    required String passengerId,
    required String localityId,
    required String originAddress,
    required GeoPoint originPoint,
    String? destAddress,
    GeoPoint? destPoint,
    bool isRoundTrip = false,
    int? waitMinutes,
    DateTime? scheduledFor,
    List<String> preferredDriverIds = const <String>[],
    List<String> tripNeeds = const <String>[],
    String? riderName,
    String? riderPhone,
  }) async {
    final preferredTag = TaxiyaTripPriorityUtils.encodePreferredDrivers(
      preferredDriverIds,
    );
    final cleanNeeds = tripNeeds
        .map((String e) => e.trim())
        .where((String e) => e.isNotEmpty)
        .toSet()
        .toList();
    final cleanRiderName = riderName?.trim();
    final cleanRiderPhone = riderPhone?.trim();
    final nowUtc = DateTime.now().toUtc();
    final nowIso = nowUtc.toIso8601String();
    final initialEvent = TripEventEntry(
      status: TripStatus.searching.dbValue,
      actor: 'passenger',
      timestamp: nowUtc,
      note: preferredTag != null ? 'preferred_drivers' : null,
    );
    final payload = <String, dynamic>{
      'passenger_id': passengerId,
      'locality_id': localityId,
      'status': TripStatus.searching.dbValue,
      'origin_address': originAddress.trim(),
      'origin_point': toPostGisEwkt(originPoint.lat, originPoint.lng),
      if (destAddress != null && destAddress.trim().isNotEmpty)
        'dest_address': destAddress.trim(),
      if (destPoint != null)
        'dest_point': toPostGisEwkt(destPoint.lat, destPoint.lng),
      'is_round_trip': isRoundTrip,
      'wait_minutes': ?waitMinutes,
      if (scheduledFor != null)
        'scheduled_for': scheduledFor.toUtc().toIso8601String(),
      'cancel_reason': ?preferredTag,
      'trip_needs': cleanNeeds,
      if (cleanRiderName != null && cleanRiderName.isNotEmpty)
        'rider_name': cleanRiderName,
      if (cleanRiderPhone != null && cleanRiderPhone.isNotEmpty)
        'rider_phone': cleanRiderPhone,
      'updated_at': nowIso,
      'event_log': <Map<String, dynamic>>[initialEvent.toJson()],
    };
    final row = await _client.from('trips').insert(payload).select().single();
    final trip = Trip.fromJson(Map<String, dynamic>.from(row));
    await _cache.saveActiveTrip(trip);
    return trip;
  }

  /// Repite el último viaje o crea el viaje de regreso prioritario desde uno liberado.
  Future<Trip> createPriorityReturnTrip({
    required String passengerId,
    required Trip previousTrip,
    GeoPoint? currentOriginPoint,
  }) async {
    final originPoint =
        currentOriginPoint ??
        previousTrip.destPoint ??
        previousTrip.originPoint;
    if (originPoint == null) {
      throw StateError('Falta la ubicación de salida para pedir el regreso.');
    }
    final originLabel =
        (previousTrip.destAddress != null &&
            previousTrip.destAddress!.trim().isNotEmpty)
        ? previousTrip.destAddress!.trim()
        : 'Punto actual de regreso';
    final destLabel = previousTrip.originAddress?.trim();

    final trip = await createTrip(
      passengerId: passengerId,
      localityId: previousTrip.localityId ?? '',
      originAddress: '$originLabel (Regreso prioritario)',
      originPoint: originPoint,
      destAddress: destLabel,
      destPoint: previousTrip.originPoint,
      isRoundTrip: false,
      tripNeeds: previousTrip.tripNeeds,
      riderName: previousTrip.riderName,
      riderPhone: previousTrip.riderPhone,
    );
    await _cache.savePendingReturnBaseTrip(null);
    return trip;
  }

  /// Escucha el último viaje del pasajero en tiempo real.
  Stream<Trip?> watchLatestPassengerTrip(String passengerId) {
    return _client
        .from('trips')
        .stream(primaryKey: const <String>['id'])
        .eq('passenger_id', passengerId)
        .order('created_at', ascending: false)
        .map((List<Map<String, dynamic>> rows) {
          if (rows.isEmpty) return null;
          final trips = rows.map((r) => Trip.fromJson(r)).toList()
            ..sort((a, b) {
              final da = a.createdAt ?? DateTime(2000);
              final db = b.createdAt ?? DateTime(2000);
              return db.compareTo(da);
            });
          final latest = trips.first;
          unawaited(_cache.saveActiveTrip(latest));
          if (latest.status == TripStatus.completed) {
            unawaited(_cache.saveLastCompletedTrip(latest));
          }
          return latest;
        });
  }

  Future<Trip?> fetchLastCompletedPassengerTrip(String passengerId) async {
    try {
      final row = await _client
          .from('trips')
          .select()
          .eq('passenger_id', passengerId)
          .eq('status', TripStatus.completed.dbValue)
          .order('completed_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (row == null) return _cache.loadLastCompletedTrip();
      final trip = Trip.fromJson(Map<String, dynamic>.from(row));
      await _cache.saveLastCompletedTrip(trip);
      return trip;
    } catch (_) {
      return _cache.loadLastCompletedTrip();
    }
  }

  /// Lista los viajes completados del pasajero con respaldo offline en Hive.
  Future<List<Trip>> fetchPassengerCompletedTrips(
    String passengerId, {
    int limit = 30,
  }) async {
    try {
      final rows = await _client
          .from('trips')
          .select()
          .eq('passenger_id', passengerId)
          .eq('status', TripStatus.completed.dbValue)
          .order('completed_at', ascending: false)
          .limit(limit);
      final list = (rows as List<dynamic>)
          .map((e) => Trip.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      await _cache.savePassengerTripHistory(passengerId, list);
      return list;
    } catch (_) {
      return _cache.loadPassengerTripHistory(passengerId);
    }
  }

  /// Escucha un viaje específico por ID en tiempo real.
  Stream<Trip?> watchTripById(String tripId) {
    return _client
        .from('trips')
        .stream(primaryKey: const <String>['id'])
        .eq('id', tripId)
        .map((List<Map<String, dynamic>> rows) {
          if (rows.isEmpty) return null;
          final trip = Trip.fromJson(rows.first);
          unawaited(_cache.saveActiveTrip(trip));
          return trip;
        });
  }

  /// Escucha pedidos disponibles (`searching` / `requested`) de una localidad listos para despachar.
  Stream<List<Trip>> watchSearchingTrips({required String localityId}) {
    return _client
        .from('trips')
        .stream(primaryKey: const <String>['id'])
        .eq('status', TripStatus.searching.dbValue)
        .order('created_at', ascending: true)
        .map((List<Map<String, dynamic>> rows) {
          final now = DateTime.now();
          return rows
              .map((r) => Trip.fromJson(r))
              .where(
                (t) =>
                    t.localityId == localityId &&
                    t.driverId == null &&
                    t.isReadyForDriverDispatch(now),
              )
              .toList();
        });
  }

  /// Escucha el viaje activo asignado al chofer (si tiene uno).
  Stream<Trip?> watchActiveDriverTrip(String driverId) {
    return _client
        .from('trips')
        .stream(primaryKey: const <String>['id'])
        .eq('driver_id', driverId)
        .order('created_at', ascending: false)
        .map((List<Map<String, dynamic>> rows) {
          if (rows.isEmpty) return null;
          final parsed = rows.map((r) => Trip.fromJson(r)).toList()
            ..sort((a, b) {
              final da = a.createdAt ?? DateTime(2000);
              final db = b.createdAt ?? DateTime(2000);
              return db.compareTo(da);
            });
          final active = parsed.where((t) => !t.status.isTerminal).toList();
          if (active.isNotEmpty) {
            unawaited(_cache.saveActiveTrip(active.first));
            return active.first;
          }
          unawaited(_cache.saveActiveTrip(null));
          return null;
        });
  }

  @visibleForTesting
  static Trip? parseClaimTripResponse(dynamic raw) {
    if (raw == null) return null;
    if (raw is List) {
      if (raw.isEmpty) return null;
      final first = raw.first;
      if (first is Map) {
        return Trip.fromJson(Map<String, dynamic>.from(first));
      }
      return null;
    }
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      if (map['id'] == null) return null;
      return Trip.fromJson(map);
    }
    return null;
  }

  /// Toma atómicamente un viaje libre mediante la RPC `taxiya.claim_trip(p_trip_id, p_driver_id)`.
  /// Retorna `null` si otro chofer lo tomó milisegundos antes.
  Future<Trip?> acceptTripAtomically({
    required String tripId,
    required String driverId,
  }) async {
    final params = <String, dynamic>{
      'p_trip_id': tripId,
      'p_driver_id': driverId,
    };
    final dynamic raw = rpcCaller != null
        ? await rpcCaller!('claim_trip', params)
        : await _client.rpc<dynamic>('claim_trip', params: params);
    final trip = parseClaimTripResponse(raw);
    if (trip == null) return null;
    await _cache.saveActiveTrip(trip);
    return trip;
  }

  @visibleForTesting
  static List<Map<String, dynamic>> sortMutationsChronologically(
    List<Map<String, dynamic>> queue,
  ) {
    final indexed = queue.asMap().entries.toList();
    DateTime parseEntryTs(Map<String, dynamic> entry) {
      final event = entry['event'];
      if (event is Map) {
        final rawTs = event['timestamp']?.toString();
        final parsed = rawTs != null ? DateTime.tryParse(rawTs) : null;
        if (parsed != null) return parsed.toUtc();
      }
      final rawCreated = entry['created_at']?.toString();
      final fallback = rawCreated != null ? DateTime.tryParse(rawCreated) : null;
      if (fallback != null) return fallback.toUtc();
      final payload = entry['payload'];
      if (payload is Map) {
        final upd = payload['updated_at']?.toString();
        final parsedUpd = upd != null ? DateTime.tryParse(upd) : null;
        if (parsedUpd != null) return parsedUpd.toUtc();
      }
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }

    indexed.sort((a, b) {
      final cmp = parseEntryTs(a.value).compareTo(parseEntryTs(b.value));
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });
    return indexed.map((e) => Map<String, dynamic>.from(e.value)).toList();
  }

  /// Actualiza el estado del viaje enviando timestamps (`updated_at`, `arrived_at`,
  /// `started_at`, `completed_at`) y el historial cronológico `event_log`.
  /// Si falla por falta de 4G y `queueOffline == true`, guarda evento y mutación en Hive.
  Future<bool> updateTripStatus({
    required String tripId,
    required TripStatus nextStatus,
    String actor = 'driver',
    String? note,
    String? cancelReason,
    String? cancelledBy,
    List<TripEventEntry>? knownEventLog,
    bool queueOffline = true,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    final nowIso = nowUtc.toIso8601String();
    final eventEntry = TripEventEntry(
      status: nextStatus.dbValue,
      actor: actor,
      timestamp: nowUtc,
      offline: false,
      note: note ?? cancelReason,
    );

    final payload = <String, dynamic>{
      'status': nextStatus.dbValue,
      'updated_at': nowIso,
      if (nextStatus == TripStatus.inDoor) 'arrived_at': nowIso,
      if (nextStatus == TripStatus.inProgress) 'started_at': nowIso,
      if (nextStatus == TripStatus.completed) 'completed_at': nowIso,
      if (cancelReason != null)
        'cancel_reason': cancelReason
      else if (nextStatus == TripStatus.cancelled)
        'cancel_reason': null,
      'cancelled_by': ?cancelledBy,
    };

    final cachedActive = _cache.loadActiveTrip();
    final baseLog =
        knownEventLog ??
        (cachedActive != null && cachedActive.id == tripId
            ? cachedActive.eventLog
            : const <TripEventEntry>[]);

    try {
      List<TripEventEntry> serverLog = baseLog;
      try {
        final existingRow = await _client
            .from('trips')
            .select('event_log')
            .eq('id', tripId)
            .maybeSingle();
        if (existingRow != null) {
          serverLog = TripEventEntry.mergeChronologicalLogs(
            baseLog,
            TripEventEntry.parseList(existingRow['event_log']),
          );
        }
      } catch (_) {
        // Si falla la lectura previa, continúa con el historial local acumulado.
      }

      final merged = TripEventEntry.mergeChronologicalLogs(
        serverLog,
        <TripEventEntry>[eventEntry],
      );
      payload['event_log'] = merged.map((e) => e.toJson()).toList();

      final updatedRow = await _client
          .from('trips')
          .update(payload)
          .eq('id', tripId)
          .select()
          .maybeSingle();
      if (nextStatus.isTerminal) {
        await _cache.saveActiveTrip(null);
      } else if (updatedRow != null) {
        await _cache.saveActiveTrip(
          Trip.fromJson(Map<String, dynamic>.from(updatedRow)),
        );
      }
      return true;
    } catch (_) {
      if (!queueOffline) rethrow;
      final offlineEvent = eventEntry.copyWith(offline: true);
      if (cachedActive != null && cachedActive.id == tripId) {
        final nextLog = TripEventEntry.mergeChronologicalLogs(
          cachedActive.eventLog,
          <TripEventEntry>[offlineEvent],
        );
        if (nextStatus.isTerminal) {
          await _cache.saveActiveTrip(null);
        } else {
          await _cache.saveActiveTrip(
            cachedActive.copyWith(
              status: nextStatus,
              updatedAt: nowUtc,
              arrivedAt: nextStatus == TripStatus.inDoor
                  ? nowUtc
                  : cachedActive.arrivedAt,
              startedAt: nextStatus == TripStatus.inProgress
                  ? nowUtc
                  : cachedActive.startedAt,
              completedAt: nextStatus == TripStatus.completed
                  ? nowUtc
                  : cachedActive.completedAt,
              eventLog: nextLog,
            ),
          );
        }
      }
      await _cache.enqueueTripMutation(<String, dynamic>{
        'trip_id': tripId,
        'created_at': nowIso,
        'payload': payload,
        'event': offlineEvent.toJson(),
      });
      return false;
    }
  }

  /// Sincroniza en orden cronológico todos los cambios y eventos acumulados en Hive sin señal 4G.
  Future<int> flushPendingTripMutations() async {
    final rawQueue = _cache.loadPendingTripMutations();
    if (rawQueue.isEmpty) return 0;

    final queue = sortMutationsChronologically(rawQueue);
    final remaining = <Map<String, dynamic>>[];
    final cachedLogsByTrip = <String, List<TripEventEntry>>{};
    final failedTripIds = <String>{};
    var syncedCount = 0;

    for (final entry in queue) {
      final tripId = entry['trip_id'] as String?;
      final rawPayload = entry['payload'];
      if (tripId == null || rawPayload is! Map) continue;

      if (failedTripIds.contains(tripId)) {
        remaining.add(entry);
        continue;
      }

      final payload = Map<String, dynamic>.from(rawPayload);
      payload['updated_at'] ??=
          (entry['created_at'] as String?) ??
          DateTime.now().toUtc().toIso8601String();

      try {
        var currentLog = cachedLogsByTrip[tripId];
        if (currentLog == null) {
          final existingRow = await _client
              .from('trips')
              .select('event_log')
              .eq('id', tripId)
              .maybeSingle();
          currentLog = existingRow != null
              ? TripEventEntry.parseList(existingRow['event_log'])
              : <TripEventEntry>[];
          cachedLogsByTrip[tripId] = currentLog;
        }

        final rawEvent = entry['event'];
        if (rawEvent is Map) {
          final offlineEvent = TripEventEntry.fromJson(
            Map<String, dynamic>.from(rawEvent),
          );
          currentLog = TripEventEntry.mergeChronologicalLogs(
            currentLog,
            <TripEventEntry>[offlineEvent],
          );
          cachedLogsByTrip[tripId] = currentLog;
          payload['event_log'] = currentLog.map((e) => e.toJson()).toList();
        } else if (currentLog.isNotEmpty) {
          payload['event_log'] = currentLog.map((e) => e.toJson()).toList();
        }

        await _client.from('trips').update(payload).eq('id', tripId);
        syncedCount++;
      } catch (_) {
        failedTripIds.add(tripId);
        remaining.add(entry);
      }
    }

    await _cache.replacePendingTripMutations(remaining);
    return syncedCount;
  }

  /// Libera automáticamente un viaje tras 4 minutos sin acercamiento real con conexión activa.
  Future<void> releaseTripToSearching({
    required String tripId,
    required String driverId,
    required String reason,
  }) async {
    final nowUtc = DateTime.now().toUtc();
    final nowIso = nowUtc.toIso8601String();
    List<TripEventEntry> nextLog = <TripEventEntry>[];
    try {
      final existing = await _client
          .from('trips')
          .select('event_log')
          .eq('id', tripId)
          .maybeSingle();
      if (existing != null) {
        nextLog = TripEventEntry.parseList(existing['event_log']);
      }
    } catch (_) {}
    nextLog = TripEventEntry.mergeChronologicalLogs(nextLog, <TripEventEntry>[
      TripEventEntry(
        status: 'released_to_searching',
        actor: 'system',
        timestamp: nowUtc,
        note: reason,
      ),
    ]);

    await _client
        .from('trips')
        .update(<String, dynamic>{
          'status': TripStatus.searching.dbValue,
          'driver_id': null,
          'accepted_at': null,
          'arrived_at': null,
          'updated_at': nowIso,
          'cancel_reason': reason,
          'cancelled_by': driverId,
          'event_log': nextLog.map((e) => e.toJson()).toList(),
        })
        .eq('id', tripId)
        .eq('driver_id', driverId);
    await _cache.saveActiveTrip(null);
  }

  /// Carga datos públicos del chofer asignado, empresa, foto del auto e insignias activas.
  Future<DriverPublicSummary?> fetchDriverAssignedSummary(
    String driverId,
  ) async {
    final results = await Future.wait<dynamic>([
      _client.from('profiles').select().eq('id', driverId).maybeSingle(),
      _client
          .from('driver_details')
          .select()
          .eq('user_id', driverId)
          .maybeSingle(),
      fetchDriverBadges(driverId),
      fetchCompanies(),
    ]);

    final profileRow = results[0] as Map<String, dynamic>?;
    final detailsRow = results[1] as Map<String, dynamic>?;
    final badges = results[2] as List<DriverBadge>;
    final companies = results[3] as List<TaxiCompany>;

    if (detailsRow == null && profileRow == null) return null;

    final profile = profileRow != null ? Profile.fromJson(profileRow) : null;
    final details = detailsRow != null
        ? DriverDetails.fromJson(detailsRow)
        : null;
    TaxiCompany? company;
    if (details?.companyId != null) {
      for (final c in companies) {
        if (c.id == details!.companyId) {
          company = c;
          break;
        }
      }
    }

    return DriverPublicSummary(
      driverId: driverId,
      fullName: profile?.fullName,
      phone: profile?.phone,
      avatarUrl: profile?.avatarUrl,
      companyName: company?.name,
      companyBadgeColor: company?.badgeColor,
      carBrand: details?.carBrand,
      carModel: details?.carModel,
      carColor: details?.carColor,
      carType: details?.carType,
      carPhotoUrl: details?.carPhotoUrl,
      plateNumber: details?.plateNumber,
      municipalMobileNum: details?.municipalMobileNum,
      showPlatePublic: details?.showPlatePublic ?? true,
      showPermitPublic: details?.showPermitPublic ?? true,
      ratingAvg: details?.ratingAvg,
      totalTrips: details?.totalTrips ?? 0,
      currentLocation: details?.currentLocation,
      lastLocationAt: details?.lastLocationAt,
      activeBadges: badges.where((b) => b.isActive).toList(),
    );
  }

  // ---- Chat en viaje (`taxiya.trip_messages`) ----

  Stream<List<TripMessage>> watchTripMessages(String tripId) {
    return _client
        .from('trip_messages')
        .stream(primaryKey: const <String>['id'])
        .eq('trip_id', tripId)
        .order('created_at', ascending: true)
        .map((List<Map<String, dynamic>> rows) {
          final msgs = rows.map((r) => TripMessage.fromJson(r)).toList()
            ..sort((a, b) {
              final da = a.createdAt ?? DateTime(2000);
              final db = b.createdAt ?? DateTime(2000);
              return da.compareTo(db);
            });
          return msgs;
        });
  }

  Future<TripMessage> sendTripMessage({
    required String tripId,
    required String senderId,
    required String message,
  }) async {
    final row = await _client
        .from('trip_messages')
        .insert(<String, dynamic>{
          'trip_id': tripId,
          'sender_id': senderId,
          'message': message.trim(),
        })
        .select()
        .single();
    return TripMessage.fromJson(Map<String, dynamic>.from(row));
  }

  // ---- Calificaciones (`taxiya.ratings`) ----

  Future<TripRating?> fetchRatingForTrip(String tripId) async {
    final row = await _client
        .from('ratings')
        .select()
        .eq('trip_id', tripId)
        .maybeSingle();
    if (row == null) return null;
    return TripRating.fromJson(Map<String, dynamic>.from(row));
  }

  Future<TripRating> submitRating({
    required String tripId,
    required String passengerId,
    required String driverId,
    required int stars,
    String? comment,
  }) async {
    final clamped = stars.clamp(1, 5);
    final row = await _client
        .from('ratings')
        .insert(<String, dynamic>{
          'trip_id': tripId,
          'passenger_id': passengerId,
          'driver_id': driverId,
          'stars': clamped,
          if (comment != null && comment.trim().isNotEmpty)
            'comment': comment.trim(),
        })
        .select()
        .single();

    // Intentamos recalcular el promedio del chofer si las políticas RLS lo habilitan.
    try {
      final ratingRows = await _client
          .from('ratings')
          .select('stars')
          .eq('driver_id', driverId);
      final list = (ratingRows as List<dynamic>)
          .map((e) => (e as Map)['stars'] as num?)
          .whereType<num>()
          .toList();
      if (list.isNotEmpty) {
        final avg =
            list.fold<double>(0, (acc, v) => acc + v.toDouble()) / list.length;
        await _client
            .from('driver_details')
            .update(<String, dynamic>{
              'rating_avg': double.parse(avg.toStringAsFixed(2)),
            })
            .eq('user_id', driverId);
      }
    } catch (_) {}

    return TripRating.fromJson(Map<String, dynamic>.from(row));
  }

  // ---- Insignias Progresivas y Rendimiento del Chofer ----

  /// Carga los requisitos numéricos de las 5 categorías para la localidad, con respaldo offline y valores por defecto.
  Future<Map<DriverBadgeCode, BadgeConfig>> fetchBadgeConfigs(
    String? localityId,
  ) async {
    final key = (localityId != null && localityId.isNotEmpty)
        ? localityId
        : 'default';
    final defaults = BadgeConfig.defaultsMap(localityId: key);
    if (localityId == null || localityId.isEmpty) return defaults;

    try {
      final rows = await _client
          .from('badge_configs')
          .select()
          .eq('locality_id', localityId);
      final parsed = (rows as List<dynamic>)
          .map((e) => BadgeConfig.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      await _cache.saveBadgeConfigs(localityId, parsed);
      for (final cfg in parsed) {
        defaults[cfg.badgeCode] = cfg;
      }
      return defaults;
    } catch (_) {
      for (final cfg in _cache.loadBadgeConfigs(localityId)) {
        defaults[cfg.badgeCode] = cfg;
      }
      return defaults;
    }
  }

  Future<List<DriverBadge>> fetchDriverBadges(String driverId) async {
    try {
      final rows = await _client
          .from('driver_badges')
          .select()
          .eq('driver_id', driverId)
          .order('level', ascending: false);
      final rawItems = (rows as List<dynamic>)
          .map((e) => DriverBadge.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      // Conservamos el nivel más alto activo por categoría para que reemplace al nivel anterior.
      final dedup = <String, DriverBadge>{};
      for (final badge in rawItems) {
        final prev = dedup[badge.rawCode];
        if (prev == null || badge.level.level > prev.level.level) {
          dedup[badge.rawCode] = badge;
        }
      }
      final result = dedup.values.toList();
      await _cache.saveDriverBadges(driverId, result);
      return result;
    } catch (_) {
      return _cache.loadDriverBadges(driverId);
    }
  }

  /// Sincroniza el nivel progresivo alcanzado por el chofer en `taxiya.driver_badges` y detecta ascensos de nivel.
  Future<({List<DriverBadge> badges, List<DriverBadgeLevelUpEvent> levelUps})>
  syncProgressiveDriverBadges({
    required String driverId,
    required Map<DriverBadgeCode, DriverBadgeProgress> progressByCode,
  }) async {
    final existing = await fetchDriverBadges(driverId);
    final existingByCode = <DriverBadgeCode, DriverBadge>{
      for (final b in existing)
        if (b.badgeCode != null) b.badgeCode!: b,
    };

    final knownLevels = _cache.loadKnownBadgeLevels(driverId);
    // Si es la primera instalación en este teléfono, sembramos con el nivel ya guardado en BD
    // para evitar notificaciones repetidas de niveles ganados anteriormente.
    final isFirstLocalSeed = knownLevels.isEmpty && existingByCode.isNotEmpty;
    if (isFirstLocalSeed) {
      for (final entry in existingByCode.entries) {
        knownLevels[entry.key.code] = entry.value.level.level;
      }
    }

    final levelUps = <DriverBadgeLevelUpEvent>[];
    final now = DateTime.now().toUtc();
    var touchedDb = false;

    for (final entry in progressByCode.entries) {
      final code = entry.key;
      final achieved = entry.value.currentLevel;
      if (!achieved.isEarned) continue;

      final currentDb = existingByCode[code];
      final expiresAt = now
          .add(
            Duration(days: achieved.grantsPremiumZoneStatsFor15Days ? 15 : 30),
          )
          .toIso8601String();

      if (currentDb == null) {
        try {
          await _client.from('driver_badges').insert(<String, dynamic>{
            'driver_id': driverId,
            'badge_code': code.code,
            'level': achieved.level,
            'awarded_at': now.toIso8601String(),
            'expires_at': expiresAt,
          });
          touchedDb = true;
        } catch (_) {}
      } else if (currentDb.level.level < achieved.level ||
          !currentDb.isActive) {
        try {
          await _client
              .from('driver_badges')
              .update(<String, dynamic>{
                'level': achieved.level,
                'awarded_at': now.toIso8601String(),
                'expires_at': expiresAt,
              })
              .eq('id', currentDb.id);
          touchedDb = true;
        } catch (_) {}
      }

      final prevKnown = knownLevels[code.code] ?? (currentDb?.level.level ?? 0);
      if (achieved.level > prevKnown) {
        levelUps.add(
          DriverBadgeLevelUpEvent(
            badgeCode: code,
            previousLevel: BadgeLevel.fromLevelInt(prevKnown),
            newLevel: achieved,
          ),
        );
      }
      if (achieved.level >= prevKnown) {
        knownLevels[code.code] = achieved.level;
      }
    }

    await _cache.saveKnownBadgeLevels(driverId, knownLevels);
    final updatedBadges = touchedDb
        ? await fetchDriverBadges(driverId)
        : existing;

    // Si las políticas RLS restringen escritura directa en `driver_badges`, reflejamos igual el progreso local.
    final fallbackMerged = <DriverBadge>[...updatedBadges];
    for (final entry in progressByCode.entries) {
      final achieved = entry.value.currentLevel;
      if (!achieved.isEarned) continue;
      final idx = fallbackMerged.indexWhere((b) => b.badgeCode == entry.key);
      if (idx == -1) {
        fallbackMerged.add(
          DriverBadge(
            id: 'local-${entry.key.code}',
            driverId: driverId,
            rawCode: entry.key.code,
            badgeCode: entry.key,
            level: achieved,
            awardedAt: now,
            expiresAt: now.add(const Duration(days: 15)),
          ),
        );
      } else if (fallbackMerged[idx].level.level < achieved.level) {
        fallbackMerged[idx] = DriverBadge(
          id: fallbackMerged[idx].id,
          driverId: driverId,
          rawCode: entry.key.code,
          badgeCode: entry.key,
          level: achieved,
          awardedAt: now,
          expiresAt: fallbackMerged[idx].expiresAt,
        );
      }
    }
    await _cache.saveDriverBadges(driverId, fallbackMerged);
    return (badges: fallbackMerged, levelUps: levelUps);
  }

  Future<List<Trip>> fetchDriverTripsHistory(String driverId) async {
    try {
      final rows = await _client
          .from('trips')
          .select()
          .eq('driver_id', driverId)
          .order('created_at', ascending: false)
          .limit(200);
      final trips = (rows as List<dynamic>)
          .map((e) => Trip.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      await _cache.saveDriverTripsHistory(driverId, trips);
      return trips;
    } catch (_) {
      return _cache.loadDriverTripsHistory(driverId);
    }
  }

  Future<List<TripRating>> fetchDriverRatings(String driverId) async {
    try {
      final rows = await _client
          .from('ratings')
          .select()
          .eq('driver_id', driverId)
          .order('created_at', ascending: false)
          .limit(200);
      return (rows as List<dynamic>)
          .map((e) => TripRating.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  // ---- Soporte y Botón de Pánico (`taxiya.support_tickets`) ----

  Future<SupportTicket> createSupportTicket({
    required String userId,
    String? tripId,
    String? localityId,
    required String category,
    required String description,
    bool isEmergency = false,
  }) async {
    final row = await _client
        .from('support_tickets')
        .insert(<String, dynamic>{
          'user_id': userId,
          'trip_id': ?tripId,
          'locality_id': ?localityId,
          'category': category.trim(),
          'description': description.trim(),
          'is_emergency': isEmergency,
          'status': SupportTicketStatus.open.dbValue,
        })
        .select()
        .single()
        .timeout(const Duration(seconds: 6));
    return SupportTicket.fromJson(Map<String, dynamic>.from(row));
  }

  Future<List<SupportTicket>> fetchMySupportTickets(String userId) async {
    final rows = await _client
        .from('support_tickets')
        .select()
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(25);
    return (rows as List<dynamic>)
        .map((e) => SupportTicket.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  // ---- Suscripciones y Analítica Premium ----

  Future<Profile> updateMySubscriptionTier({
    required String userId,
    required SubscriptionTier tier,
    DateTime? expiresAt,
  }) async {
    await _cache.saveSubscriptionOverride(userId, tier, expiresAt);
    final payload = <String, dynamic>{
      'subscription_tier': tier.dbValue,
      'subscription_expires_at': expiresAt?.toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final row = await _client
        .from('profiles')
        .update(payload)
        .eq('id', userId)
        .select()
        .single();
    final profile = Profile.fromJson(Map<String, dynamic>.from(row));
    await _cache.saveProfile(profile);
    return profile;
  }

  Future<List<FavoriteDriverEntry>> fetchFavoriteDrivers(
    String passengerId,
  ) async {
    final cached = _cache.loadFavoriteDrivers(passengerId);
    try {
      final rows = await _client
          .from('favorite_drivers')
          .select()
          .eq('passenger_id', passengerId)
          .order('created_at', ascending: false);
      final list = (rows as List<dynamic>)
          .map(
            (e) => FavoriteDriverEntry.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .where((e) => e.driverId.isNotEmpty)
          .toList();
      await _cache.saveFavoriteDrivers(passengerId, list);
      return list;
    } catch (_) {
      return cached;
    }
  }

  Future<bool> toggleFavoriteDriver({
    required String passengerId,
    required FavoriteDriverEntry driver,
  }) async {
    final current = List<FavoriteDriverEntry>.from(
      _cache.loadFavoriteDrivers(passengerId),
    );
    final idx = current.indexWhere((e) => e.driverId == driver.driverId);
    final bool isNowFavorite;
    if (idx >= 0) {
      current.removeAt(idx);
      isNowFavorite = false;
    } else {
      current.insert(0, driver);
      isNowFavorite = true;
    }
    await _cache.saveFavoriteDrivers(passengerId, current);

    try {
      if (isNowFavorite) {
        await _client.from('favorite_drivers').upsert(<String, dynamic>{
          'passenger_id': passengerId,
          'driver_id': driver.driverId,
          'full_name': driver.fullName,
          'vehicle_label': driver.vehicleLabel,
          'plate_number': driver.plateNumber,
          'company_name': driver.companyName,
          'avatar_url': driver.avatarUrl,
        }, onConflict: 'passenger_id,driver_id');
      } else {
        await _client
            .from('favorite_drivers')
            .delete()
            .eq('passenger_id', passengerId)
            .eq('driver_id', driver.driverId);
      }
    } catch (_) {
      // Respaldo persistente en Hive activo aunque aún no exista la tabla dedicada en PostgreSQL.
    }
    return isNowFavorite;
  }

  Future<DriverHeatAnalytics> fetchLocalityDemandAnalytics(
    String localityId,
  ) async {
    final landmarks = await fetchLandmarks(localityId: localityId);
    try {
      final rows = await _client
          .from('trips')
          .select()
          .eq('locality_id', localityId)
          .order('created_at', ascending: false)
          .limit(250);
      final trips = (rows as List<dynamic>)
          .map((e) => Trip.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      return DriverHeatAnalytics.fromTrips(trips: trips, landmarks: landmarks);
    } catch (_) {
      return DriverHeatAnalytics.fromTrips(
        trips: const <Trip>[],
        landmarks: landmarks,
      );
    }
  }

  Future<int> countActiveScheduledTrips(String passengerId) async {
    try {
      final rows = await _client
          .from('trips')
          .select('id')
          .eq('passenger_id', passengerId)
          .not('scheduled_for', 'is', null)
          .inFilter('status', <String>[
            TripStatus.searching.dbValue,
            TripStatus.requested.dbValue,
            TripStatus.accepted.dbValue,
          ]);
      return (rows as List<dynamic>).length;
    } catch (_) {
      return 0;
    }
  }
}
