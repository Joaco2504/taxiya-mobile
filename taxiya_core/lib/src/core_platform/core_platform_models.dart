import 'package:flutter/foundation.dart';

import 'core_platform_helpers.dart';

/// Literales estrictos aceptados por `core.track_ad_event`.
abstract final class CoreAdEventType {
  static const String impression = 'impression';
  static const String click = 'click';

  static bool isValid(String eventType) =>
      eventType == impression || eventType == click;
}

/// Ubicaciones soportadas por `core.get_active_banner`.
abstract final class CoreAdPlacement {
  static const String homeBanner = 'home_banner';
  static const String interstitial = 'interstitial';
}

/// Respuesta estructurada del RPC `core.record_activity`.
@immutable
class CoreActivitySnapshot {
  const CoreActivitySnapshot({
    required this.appStatus,
    this.minVersion,
    this.maintenanceMessage,
    required this.membershipStatus,
    this.subscriptionTier,
    required this.globalStatus,
  });

  final String appStatus;
  final String? minVersion;
  final String? maintenanceMessage;
  final String membershipStatus;
  final String? subscriptionTier;
  final String globalStatus;

  static CoreActivitySnapshot? tryParse(dynamic raw) {
    Map<String, dynamic>? map;
    if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    } else if (raw is List && raw.isNotEmpty && raw.first is Map) {
      map = Map<String, dynamic>.from(raw.first as Map);
    }
    if (map == null) return null;

    if (map['ok'] == false && map['app_status'] == null) {
      return null;
    }

    String? cleanOptional(dynamic value) {
      final text = value?.toString().trim();
      return (text == null || text.isEmpty) ? null : text;
    }

    return CoreActivitySnapshot(
      appStatus: cleanOptional(map['app_status']) ?? 'active',
      minVersion: cleanOptional(map['min_version']),
      maintenanceMessage: cleanOptional(map['maintenance_message']),
      membershipStatus: cleanOptional(map['membership_status']) ?? 'active',
      subscriptionTier: cleanOptional(map['subscription_tier']),
      globalStatus: cleanOptional(map['global_status']) ?? 'active',
    );
  }
}

/// Prioridad de gates remotos controlados desde `platform-admin`.
enum CoreGateReason { allowed, maintenance, updateRequired, accountBlocked }

/// Estado evaluado del acceso remoto para la app actual.
@immutable
class CoreAppGateState {
  const CoreAppGateState({
    required this.reason,
    this.message,
    this.minVersion,
    this.currentVersion,
    this.isDisabled = false,
    this.isGlobalBan = false,
    this.membershipStatus = 'active',
  });

  const CoreAppGateState.allowed()
    : reason = CoreGateReason.allowed,
      message = null,
      minVersion = null,
      currentVersion = null,
      isDisabled = false,
      isGlobalBan = false,
      membershipStatus = 'active';

  final CoreGateReason reason;
  final String? message;
  final String? minVersion;
  final String? currentVersion;
  final bool isDisabled;
  final bool isGlobalBan;
  final String membershipStatus;

  bool get isBlocked => reason != CoreGateReason.allowed;

  /// Mantenimiento y actualización obligatoria se difieren si hay viaje activo.
  bool get deferDuringActiveTrip =>
      reason == CoreGateReason.maintenance ||
      reason == CoreGateReason.updateRequired;

  /// Evalúa la prioridad exacta de gates a partir de `core.record_activity`:
  /// 1) `app_status == 'disabled' || 'maintenance'`
  /// 2) `min_version > currentVersion`
  /// 3) `global_status == 'banned' || membership_status == 'suspended'`
  ///    (en `taxiya_conductores`, `pending_verification` NO se trata como suspensión).
  factory CoreAppGateState.fromActivity(
    CoreActivitySnapshot snapshot, {
    required String currentVersion,
    required String appId,
  }) {
    final appStatus = snapshot.appStatus.trim().toLowerCase();
    if (appStatus == 'disabled' || appStatus == 'maintenance') {
      return CoreAppGateState(
        reason: CoreGateReason.maintenance,
        message: snapshot.maintenanceMessage,
        isDisabled: appStatus == 'disabled',
        membershipStatus: snapshot.membershipStatus,
      );
    }

    if (CoreSemverHelper.isUpdateRequired(
      installedVersion: currentVersion,
      minVersion: snapshot.minVersion,
    )) {
      return CoreAppGateState(
        reason: CoreGateReason.updateRequired,
        minVersion: CoreSemverHelper.extractSemanticVersion(
          snapshot.minVersion,
        ),
        currentVersion: CoreSemverHelper.extractSemanticVersion(currentVersion),
        membershipStatus: snapshot.membershipStatus,
      );
    }

    final globalStatus = snapshot.globalStatus.trim().toLowerCase();
    final membershipStatus = snapshot.membershipStatus.trim().toLowerCase();
    final isBanned = globalStatus == 'banned';
    final isSuspended = membershipStatus == 'suspended';

    if (isBanned || isSuspended) {
      return CoreAppGateState(
        reason: CoreGateReason.accountBlocked,
        isGlobalBan: isBanned,
        membershipStatus: membershipStatus,
      );
    }

    // En `taxiya_conductores`, `pending_verification` mantiene el flujo propio
    // de legajo pendiente de revisión sin confundirlo con suspensión.
    if (appId == CoreAppIds.conductores &&
        membershipStatus == 'pending_verification') {
      return const CoreAppGateState(
        reason: CoreGateReason.allowed,
        membershipStatus: 'pending_verification',
      );
    }

    return CoreAppGateState(
      reason: CoreGateReason.allowed,
      membershipStatus: membershipStatus,
    );
  }
}

/// Resultado de ejecutar `CorePlatformService.recordActivity`.
@immutable
class CoreActivityCheckResult {
  const CoreActivityCheckResult({
    required this.gateState,
    this.snapshot,
    this.skippedByThrottle = false,
  });

  final CoreAppGateState gateState;
  final CoreActivitySnapshot? snapshot;
  final bool skippedByThrottle;
}

/// Campaña publicitaria unificada devuelta por `core.get_active_banner`.
@immutable
class CoreBannerAd {
  const CoreBannerAd({
    required this.campaignId,
    required this.title,
    required this.imageUrl,
    required this.actionType,
    required this.actionValue,
    required this.isHouseAd,
    required this.placement,
    this.advertiserName,
  });

  final String campaignId;
  final String title;
  final String? imageUrl;
  final String actionType;
  final String actionValue;
  final bool isHouseAd;
  final String placement;
  final String? advertiserName;

  bool get hasAction => CoreAdActionResolver.hasExecutableAction(
    actionType: actionType,
    actionValue: actionValue,
  );

  String get displayTitle {
    if (title.trim().isNotEmpty) return title.trim();
    if (advertiserName != null && advertiserName!.trim().isNotEmpty) {
      return advertiserName!.trim();
    }
    return isHouseAd ? 'TaxiYa' : 'Aviso local';
  }

  String? get actionLabelAr {
    switch (CoreAdActionResolver.normalizeActionType(actionType)) {
      case CoreAdActionResolver.typeWhatsApp:
        return 'WhatsApp';
      case CoreAdActionResolver.typeUrl:
        return 'Sitio web';
      case CoreAdActionResolver.typeDeepLink:
        return 'Ver en TaxiYa';
      default:
        return null;
    }
  }

  static CoreBannerAd? tryParse(
    dynamic rawResponse, {
    String placement = CoreAdPlacement.homeBanner,
  }) {
    Map<String, dynamic>? row;
    if (rawResponse is Map) {
      row = Map<String, dynamic>.from(rawResponse);
    } else if (rawResponse is List && rawResponse.isNotEmpty) {
      final first = rawResponse.first;
      if (first is Map) {
        row = Map<String, dynamic>.from(first);
      }
    }
    if (row == null) return null;

    final campaignId =
        (row['campaign_id'] ?? row['id'])?.toString().trim() ?? '';
    final title = row['title']?.toString().trim() ?? '';
    final rawImageUrl = row['image_url']?.toString().trim();
    final safeImageUrl = CoreAdActionResolver.isSafeImageUrl(rawImageUrl)
        ? rawImageUrl
        : null;
    final advertiserName = row['advertiser_name']?.toString().trim();

    if (campaignId.isEmpty || (title.isEmpty && safeImageUrl == null)) {
      return null;
    }

    return CoreBannerAd(
      campaignId: campaignId,
      title: title,
      imageUrl: safeImageUrl,
      actionType: CoreAdActionResolver.normalizeActionType(
        row['action_type']?.toString(),
      ),
      actionValue: row['action_value']?.toString().trim() ?? '',
      isHouseAd: row['is_house_ad'] == true,
      placement: row['placement']?.toString().trim().isNotEmpty == true
          ? row['placement'].toString().trim()
          : placement,
      advertiserName: (advertiserName != null && advertiserName.isNotEmpty)
          ? advertiserName
          : null,
    );
  }

  Map<String, dynamic> toCacheJson() => <String, dynamic>{
    'campaign_id': campaignId,
    'title': title,
    'image_url': imageUrl,
    'action_type': actionType,
    'action_value': actionValue,
    'is_house_ad': isHouseAd,
    'placement': placement,
    'advertiser_name': advertiserName,
  };
}

/// Resultado de consultar `core.get_active_banner`.
@immutable
class CoreBannerFetchResult {
  const CoreBannerFetchResult.success(this.banner) : succeeded = true;
  const CoreBannerFetchResult.failure({this.banner}) : succeeded = false;

  final bool succeeded;
  final CoreBannerAd? banner;
}

/// Clave inmutable para consultar anuncios por localidad/placement en Riverpod.
@immutable
class CoreBannerQuery {
  const CoreBannerQuery({
    required this.localitySlug,
    this.placement = CoreAdPlacement.homeBanner,
    this.userId,
  });

  final String? localitySlug;
  final String placement;
  final String? userId;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is CoreBannerQuery &&
            other.localitySlug == localitySlug &&
            other.placement == placement &&
            other.userId == userId);
  }

  @override
  int get hashCode => Object.hash(localitySlug, placement, userId);
}
