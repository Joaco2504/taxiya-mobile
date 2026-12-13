import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/taxiya_models.dart';
import '../services/hive_cache_service.dart';
import 'core_platform_helpers.dart';
import 'core_platform_models.dart';

typedef CoreRpcExecutor =
    Future<dynamic> Function(String fnName, Map<String, dynamic> params);
typedef CoreDeviceTokenUpserter =
    Future<void> Function(Map<String, dynamic> payload, String onConflict);
typedef CoreDeviceTokenDeleter =
    Future<void> Function({
      required String userId,
      required String appId,
      required String fcmToken,
    });
typedef LegacyProfileTokenSaver =
    Future<void> Function(String userId, String fcmToken);
typedef CoreAppVersionLoader = Future<String> Function();
typedef CoreFcmTokenFetcher = Future<String?> Function();

/// Servicio compartido de integración entre las apps de TaxiYa (`taxiya_pasajeros`
/// y `taxiya_conductores`) y el esquema unificado `core` de Supabase.
///
/// Reglas operativas:
/// - Usa siempre el cliente autenticado del usuario (clave publishable/anon).
/// - Nunca envía un UUID de `taxiya.localities` a los RPC de `core`.
/// - Nunca bloquea el modo offline ni interrumpe viajes activos por fallos de red.
class CorePlatformService {
  CorePlatformService({
    required this.config,
    this.client,
    @visibleForTesting this.rpcExecutor,
    @visibleForTesting this.deviceTokenUpserter,
    @visibleForTesting this.deviceTokenDeleter,
    @visibleForTesting this.legacyProfileTokenSaver,
    @visibleForTesting this.appVersionLoader,
    @visibleForTesting this.fcmTokenFetcher,
    @visibleForTesting this.tokenRefreshStream,
    @visibleForTesting this.platformOverride,
    @visibleForTesting this.hasActiveSessionOverride,
    @visibleForTesting this.currentUserIdOverride,
    @visibleForTesting DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const String coreSchema = 'core';
  static const String deviceTokensTable = 'device_tokens';
  static const String deviceTokensOnConflict = 'user_id,app_id,fcm_token';
  static const Duration activityThrottle = Duration(minutes: 15);
  static const Duration activityTimeout = Duration(seconds: 4);
  static const Duration tokenTimeout = Duration(seconds: 5);
  static const Duration adsTimeout = Duration(seconds: 6);

  final CoreAppConfig config;
  final SupabaseClient? client;

  @visibleForTesting
  final CoreRpcExecutor? rpcExecutor;

  @visibleForTesting
  final CoreDeviceTokenUpserter? deviceTokenUpserter;

  @visibleForTesting
  final CoreDeviceTokenDeleter? deviceTokenDeleter;

  @visibleForTesting
  final LegacyProfileTokenSaver? legacyProfileTokenSaver;

  @visibleForTesting
  final CoreAppVersionLoader? appVersionLoader;

  @visibleForTesting
  final CoreFcmTokenFetcher? fcmTokenFetcher;

  @visibleForTesting
  final Stream<String>? tokenRefreshStream;

  @visibleForTesting
  final String? platformOverride;

  @visibleForTesting
  final bool? hasActiveSessionOverride;

  @visibleForTesting
  final String? currentUserIdOverride;

  final DateTime Function() _clock;

  String? _cachedAppVersion;
  DateTime? _lastActivityRecordedAtUtc;
  CoreAppGateState _lastGateState = const CoreAppGateState.allowed();
  bool _activityInFlight = false;

  bool _firebaseReady = false;
  String? _lastRegisteredToken;
  String? _activeUserId;
  StreamSubscription<String>? _tokenRefreshSub;

  final Set<String> _trackedImpressions = <String>{};

  String get appId => config.appId;

  bool get hasActiveSession =>
      hasActiveSessionOverride ?? (client?.auth.currentSession != null);

  String? get currentUserId =>
      currentUserIdOverride ?? client?.auth.currentUser?.id;

  CoreAppGateState get lastGateState => _lastGateState;

  String? get lastRegisteredToken => _lastRegisteredToken;

  @visibleForTesting
  Set<String> get trackedImpressionIds =>
      Set<String>.unmodifiable(_trackedImpressions);

  String get _currentPlatform {
    final override = platformOverride?.trim().toLowerCase();
    if (override == 'ios' || override == 'android') return override!;
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }

  /// Inicializa Firebase de forma segura sin romper arranques sin Play Services
  /// ni pruebas headless.
  static Future<bool> initializeFirebaseSafely() async {
    if (kIsWeb) return false;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      return true;
    } catch (e) {
      debugPrint('TaxiYa Firebase init omitido en este entorno: $e');
      return false;
    }
  }

  Future<bool> _ensureFirebaseReady() async {
    if (_firebaseReady) return true;
    _firebaseReady = await initializeFirebaseSafely();
    return _firebaseReady;
  }

  /// Obtiene la versión instalada (`major.minor.patch`) y la cachea en memoria.
  Future<String> getInstalledAppVersion() async {
    if (_cachedAppVersion != null) return _cachedAppVersion!;

    if (appVersionLoader != null) {
      try {
        final raw = await appVersionLoader!();
        final semver = CoreSemverHelper.extractSemanticVersion(raw);
        _cachedAppVersion = semver;
        return semver;
      } catch (_) {
        _cachedAppVersion = CoreSemverHelper.fallbackVersion;
        return _cachedAppVersion!;
      }
    }

    try {
      final info = await PackageInfo.fromPlatform().timeout(
        const Duration(seconds: 2),
      );
      final semver = CoreSemverHelper.extractSemanticVersion(info.version);
      _cachedAppVersion = semver;
      return semver;
    } catch (_) {
      return CoreSemverHelper.fallbackVersion;
    }
  }

  /// Invoca `core.record_activity(p_app_id, p_locality_id, p_app_version)` con
  /// throttle mínimo de 15 minutos en memoria (salvo `force: true`).
  ///
  /// Nunca propaga errores de red o timeout para preservar la operación offline.
  Future<CoreActivityCheckResult?> recordActivity({
    String? localityIdOrName,
    Iterable<Locality> localities = const <Locality>[],
    bool force = false,
  }) async {
    if (_activityInFlight && !force) return null;
    if (!hasActiveSession && rpcExecutor == null) return null;
    if (rpcExecutor == null && client == null) return null;

    final nowUtc = _clock().toUtc();
    if (!force &&
        _lastActivityRecordedAtUtc != null &&
        nowUtc.difference(_lastActivityRecordedAtUtc!) < activityThrottle) {
      return CoreActivityCheckResult(
        gateState: _lastGateState,
        skippedByThrottle: true,
      );
    }

    _activityInFlight = true;
    try {
      final localitySlug = CoreLocalityNormalizer.resolveLocalitySlug(
        localityIdOrName: localityIdOrName,
        localities: localities,
      );
      final appVersion = await getInstalledAppVersion();
      final params = <String, dynamic>{
        'p_app_id': config.appId,
        'p_locality_id': localitySlug,
        'p_app_version': appVersion,
      };

      final dynamic rawResponse =
          await (rpcExecutor != null
                  ? rpcExecutor!('record_activity', params)
                  : client!
                        .schema(coreSchema)
                        .rpc<dynamic>('record_activity', params: params))
              .timeout(activityTimeout);

      final snapshot = CoreActivitySnapshot.tryParse(rawResponse);
      if (snapshot == null) return null;

      final gateState = CoreAppGateState.fromActivity(
        snapshot,
        currentVersion: appVersion,
        appId: config.appId,
      );
      _lastActivityRecordedAtUtc = nowUtc;
      _lastGateState = gateState;

      return CoreActivityCheckResult(gateState: gateState, snapshot: snapshot);
    } on TimeoutException {
      debugPrint(
        'TaxiYa (${config.appId}) core.record_activity superó '
        '${activityTimeout.inSeconds}s; continúa normalmente.',
      );
      return null;
    } catch (e) {
      debugPrint('TaxiYa (${config.appId}) core.record_activity omitido: $e');
      return null;
    } finally {
      _activityInFlight = false;
    }
  }

  void _attachTokenRefreshListener() {
    if (_tokenRefreshSub != null) return;

    final Stream<String> stream;
    if (tokenRefreshStream != null) {
      stream = tokenRefreshStream!;
    } else {
      // En firebase_messaging 17.x se usa `onTokenRefresh` (no `onRegistered`,
      // que devuelve un FID incompatible con FCM HTTP v1).
      // ignore: deprecated_member_use
      stream = FirebaseMessaging.instance.onTokenRefresh;
    }

    _tokenRefreshSub = stream.listen((String refreshedToken) {
      final trimmed = refreshedToken.trim();
      if (trimmed.isEmpty) return;
      _lastRegisteredToken = trimmed;
      final uid = (currentUserId ?? _activeUserId ?? '').trim();
      if (uid.isEmpty) return;
      unawaited(upsertDeviceToken(userId: uid, fcmToken: trimmed));
    });
  }

  Future<String?> _fetchFcmToken({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (fcmTokenFetcher != null) {
      try {
        final raw = await fcmTokenFetcher!().timeout(timeout);
        final trimmed = raw?.trim() ?? '';
        return trimmed.isEmpty ? null : trimmed;
      } catch (_) {
        return _lastRegisteredToken;
      }
    }

    if (!await _ensureFirebaseReady()) return _lastRegisteredToken;

    try {
      // `getToken()` devuelve el token FCM real compatible con FCM HTTP v1
      // (`register()` en firebase_messaging 17.x devuelve un FID incompatible).
      // ignore: deprecated_member_use
      final raw = await FirebaseMessaging.instance.getToken().timeout(timeout);
      final trimmed = raw?.trim() ?? '';
      if (trimmed.isNotEmpty) return trimmed;
    } catch (e) {
      debugPrint('TaxiYa (${config.appId}) FCM getToken omitido: $e');
    }

    return _lastRegisteredToken;
  }

  /// Sincroniza el token FCM real del dispositivo al iniciar sesión o al abrir
  /// la app con sesión activa, y suscribe `onTokenRefresh`.
  Future<String?> syncFcmToken({
    required String userId,
    bool requestPermission = false,
  }) async {
    final trimmedUid = userId.trim();
    if (trimmedUid.isEmpty) return null;
    _activeUserId = trimmedUid;

    if (fcmTokenFetcher == null) {
      final ready = await _ensureFirebaseReady();
      if (!ready) return null;

      if (requestPermission) {
        try {
          await FirebaseMessaging.instance
              .requestPermission(alert: true, badge: true, sound: true)
              .timeout(const Duration(seconds: 4));
        } catch (e) {
          debugPrint(
            'TaxiYa (${config.appId}) requestPermission FCM omitido: $e',
          );
        }
      }
    }

    try {
      _attachTokenRefreshListener();
      final token = await _fetchFcmToken();
      if (token == null || token.isEmpty) return _lastRegisteredToken;

      _lastRegisteredToken = token;
      await upsertDeviceToken(userId: trimmedUid, fcmToken: token);
      return token;
    } catch (e) {
      debugPrint('TaxiYa (${config.appId}) syncFcmToken omitido: $e');
      return null;
    }
  }

  /// Inserta o actualiza el token FCM en `core.device_tokens` usando
  /// `onConflict: 'user_id,app_id,fcm_token'` y mantiene `taxiya.profiles.fcm_token`.
  Future<bool> upsertDeviceToken({
    required String userId,
    required String fcmToken,
    String? platform,
  }) async {
    final resolvedUserId = (currentUserId ?? userId).trim();
    final trimmedToken = fcmToken.trim();
    if (resolvedUserId.isEmpty || trimmedToken.isEmpty) return false;
    if (!hasActiveSession && deviceTokenUpserter == null) return false;
    if (deviceTokenUpserter == null && client == null) return false;

    final resolvedPlatform =
        (platform?.trim().toLowerCase() == 'ios' || _currentPlatform == 'ios')
        ? 'ios'
        : 'android';

    final payload = <String, dynamic>{
      'user_id': resolvedUserId,
      'app_id': config.appId,
      'fcm_token': trimmedToken,
      'platform': resolvedPlatform,
      'updated_at': _clock().toUtc().toIso8601String(),
    };

    var coreSaved = false;
    try {
      if (deviceTokenUpserter != null) {
        await deviceTokenUpserter!(
          payload,
          deviceTokensOnConflict,
        ).timeout(tokenTimeout);
      } else {
        await client!
            .schema(coreSchema)
            .from(deviceTokensTable)
            .upsert(payload, onConflict: deviceTokensOnConflict)
            .timeout(tokenTimeout);
      }
      _lastRegisteredToken = trimmedToken;
      coreSaved = true;
    } catch (e) {
      debugPrint(
        'TaxiYa (${config.appId}) upsert core.device_tokens omitido: $e',
      );
    }

    // Mantiene la escritura en `taxiya.profiles.fcm_token` para compatibilidad
    // con notificaciones de despacho de viajes.
    await _saveLegacyTaxiyaProfileToken(resolvedUserId, trimmedToken);

    return coreSaved;
  }

  Future<void> _saveLegacyTaxiyaProfileToken(
    String userId,
    String fcmToken,
  ) async {
    if (legacyProfileTokenSaver != null) {
      try {
        await legacyProfileTokenSaver!(userId, fcmToken).timeout(tokenTimeout);
      } catch (e) {
        debugPrint(
          'TaxiYa (${config.appId}) legacy fcm_token callback omitido: $e',
        );
      }
      return;
    }

    final activeClient = client;
    if (activeClient == null) return;
    try {
      await activeClient
          .from('profiles')
          .update(<String, dynamic>{
            'fcm_token': fcmToken,
            'updated_at': _clock().toUtc().toIso8601String(),
          })
          .eq('id', userId)
          .timeout(tokenTimeout);
    } catch (e) {
      debugPrint(
        'TaxiYa (${config.appId}) update taxiya.profiles.fcm_token omitido: $e',
      );
    }
  }

  /// Elimina de `core.device_tokens` únicamente la fila del `fcm_token` actual
  /// de este dispositivo y este `app_id`. Debe ejecutarse antes de `signOut()`
  /// mientras el JWT sigue vigente para RLS.
  Future<bool> unregisterCurrentDeviceToken({String? userId}) async {
    final resolvedUserId = (userId?.trim().isNotEmpty == true)
        ? userId!.trim()
        : (currentUserId ?? _activeUserId ?? '').trim();
    if (resolvedUserId.isEmpty) return false;
    if (!hasActiveSession && deviceTokenDeleter == null) return false;
    if (deviceTokenDeleter == null && client == null) return false;

    var tokenToDelete = _lastRegisteredToken?.trim();
    if (tokenToDelete == null || tokenToDelete.isEmpty) {
      tokenToDelete = await _fetchFcmToken(timeout: const Duration(seconds: 2));
    }
    if (tokenToDelete == null || tokenToDelete.isEmpty) return false;

    try {
      if (deviceTokenDeleter != null) {
        await deviceTokenDeleter!(
          userId: resolvedUserId,
          appId: config.appId,
          fcmToken: tokenToDelete,
        ).timeout(tokenTimeout);
      } else {
        await client!
            .schema(coreSchema)
            .from(deviceTokensTable)
            .delete()
            .eq('user_id', resolvedUserId)
            .eq('app_id', config.appId)
            .eq('fcm_token', tokenToDelete)
            .timeout(tokenTimeout);
      }
      return true;
    } catch (e) {
      debugPrint(
        'TaxiYa (${config.appId}) delete core.device_tokens omitido: $e',
      );
      return false;
    }
  }

  /// Ejecuta cierre de sesión seguro:
  /// 1) Opcionalmente detiene tareas previas (ej. servicio GPS en conductores).
  /// 2) Borra el token FCM actual de `core.device_tokens` mientras el JWT vale.
  /// 3) Ejecuta `auth.signOut()` y limpia caché local de usuario en Hive.
  /// 4) Reinicia el estado en memoria de gates, throttle e impresiones.
  Future<void> signOutCleanly({
    required HiveCacheService cache,
    Future<void> Function()? beforeSignOut,
  }) async {
    if (beforeSignOut != null) {
      try {
        await beforeSignOut();
      } catch (e) {
        debugPrint('TaxiYa (${config.appId}) beforeSignOut omitido: $e');
      }
    }

    await unregisterCurrentDeviceToken();

    try {
      await client?.auth.signOut();
    } catch (e) {
      debugPrint('TaxiYa (${config.appId}) auth.signOut omitido: $e');
    }

    try {
      await cache.clearUserCache();
    } catch (e) {
      debugPrint('TaxiYa (${config.appId}) clearUserCache omitido: $e');
    }

    resetSessionState();
  }

  /// Consulta `core.get_active_banner(p_app_id, p_locality_id, p_placement)`.
  ///
  /// Si el RPC responde vacío (plan sin anuncios o sin campañas activas), limpia
  /// el caché local de ese espacio y devuelve `banner = null`. Si falla por red,
  /// recurre al caché offline en Hive si existe.
  Future<CoreBannerFetchResult> fetchActiveBanner({
    String? localityIdOrName,
    Iterable<Locality> localities = const <Locality>[],
    String placement = CoreAdPlacement.homeBanner,
    HiveCacheService? cache,
  }) async {
    final localitySlug = CoreLocalityNormalizer.resolveLocalitySlug(
      localityIdOrName: localityIdOrName,
      localities: localities,
    );
    final cacheKey = '${config.appId}_${placement}_${localitySlug ?? 'global'}';

    if (!hasActiveSession && rpcExecutor == null) {
      return const CoreBannerFetchResult.success(null);
    }
    if (rpcExecutor == null && client == null) {
      return const CoreBannerFetchResult.success(null);
    }

    final params = <String, dynamic>{
      'p_app_id': config.appId,
      'p_locality_id': localitySlug,
      'p_placement': placement,
    };

    try {
      final dynamic raw =
          await (rpcExecutor != null
                  ? rpcExecutor!('get_active_banner', params)
                  : client!
                        .schema(coreSchema)
                        .rpc<dynamic>('get_active_banner', params: params))
              .timeout(adsTimeout);

      final banner = CoreBannerAd.tryParse(raw, placement: placement);
      if (cache != null) {
        try {
          await cache.saveCoreBanner(cacheKey, banner?.toCacheJson());
        } catch (_) {
          // Ignora errores de escritura en Hive sin afectar la vista.
        }
      }
      return CoreBannerFetchResult.success(banner);
    } catch (e) {
      debugPrint(
        'TaxiYa (${config.appId}) core.get_active_banner($placement) omitido: $e',
      );
      CoreBannerAd? cachedBanner;
      if (cache != null) {
        try {
          final cachedMap = cache.loadCoreBanner(cacheKey);
          if (cachedMap != null) {
            cachedBanner = CoreBannerAd.tryParse(
              cachedMap,
              placement: placement,
            );
          }
        } catch (_) {
          cachedBanner = null;
        }
      }
      return CoreBannerFetchResult.failure(banner: cachedBanner);
    }
  }

  /// Registra una única impresión por campaña renderizada en memoria mediante
  /// `core.track_ad_event(p_campaign_id, p_app_id, 'impression')`.
  Future<bool> trackAdImpression(String campaignId) async {
    final trimmedId = campaignId.trim();
    if (trimmedId.isEmpty) return false;
    if (_trackedImpressions.contains(trimmedId)) {
      return false;
    }
    _trackedImpressions.add(trimmedId);
    return trackAdEvent(
      campaignId: trimmedId,
      eventType: CoreAdEventType.impression,
    );
  }

  /// Registra un clic mediante `core.track_ad_event(p_campaign_id, p_app_id, 'click')`.
  Future<bool> trackAdClick(String campaignId) {
    return trackAdEvent(
      campaignId: campaignId,
      eventType: CoreAdEventType.click,
    );
  }

  /// Invoca `core.track_ad_event(p_campaign_id, p_app_id, p_event_type)` con
  /// los literales estrictos `'impression'` y `'click'`.
  Future<bool> trackAdEvent({
    required String campaignId,
    required String eventType,
  }) async {
    final trimmedId = campaignId.trim();
    if (trimmedId.isEmpty || !CoreAdEventType.isValid(eventType)) {
      return false;
    }
    if (!hasActiveSession && rpcExecutor == null) return false;
    if (rpcExecutor == null && client == null) return false;

    final params = <String, dynamic>{
      'p_campaign_id': trimmedId,
      'p_app_id': config.appId,
      'p_event_type': eventType,
    };

    try {
      if (rpcExecutor != null) {
        await rpcExecutor!('track_ad_event', params).timeout(adsTimeout);
      } else {
        await client!
            .schema(coreSchema)
            .rpc<dynamic>('track_ad_event', params: params)
            .timeout(adsTimeout);
      }
      return true;
    } catch (e) {
      debugPrint(
        'TaxiYa (${config.appId}) core.track_ad_event($eventType) omitido: $e',
      );
      return false;
    }
  }

  /// Limpia estado en memoria al cerrar sesión o cambiar de usuario.
  void resetSessionState() {
    _lastActivityRecordedAtUtc = null;
    _lastGateState = const CoreAppGateState.allowed();
    _trackedImpressions.clear();
    _activeUserId = null;
  }

  Future<void> dispose() async {
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
  }
}
