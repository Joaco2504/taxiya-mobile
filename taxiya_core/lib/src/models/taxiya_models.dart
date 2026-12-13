import 'dart:convert';

import '../utils/postgis_utils.dart';

enum TaxiyaRole {
  admin,
  driver,
  passenger;

  static TaxiyaRole fromString(String? value) {
    switch (value) {
      case 'admin':
        return TaxiyaRole.admin;
      case 'driver':
        return TaxiyaRole.driver;
      case 'passenger':
      default:
        return TaxiyaRole.passenger;
    }
  }
}

enum TaxiyaAccountStatus {
  pending,
  active,
  suspended,
  revoked;

  static TaxiyaAccountStatus fromString(String? value) {
    switch (value) {
      case 'active':
        return TaxiyaAccountStatus.active;
      case 'suspended':
        return TaxiyaAccountStatus.suspended;
      case 'revoked':
        return TaxiyaAccountStatus.revoked;
      case 'pending':
      default:
        return TaxiyaAccountStatus.pending;
    }
  }

  String get labelAr {
    switch (this) {
      case TaxiyaAccountStatus.pending:
        return 'Pendiente de revisión';
      case TaxiyaAccountStatus.active:
        return 'Activo';
      case TaxiyaAccountStatus.suspended:
        return 'Suspendido temporalmente';
      case TaxiyaAccountStatus.revoked:
        return 'Permiso revocado';
    }
  }
}

enum SubscriptionTier {
  free,
  noAds,
  premium;

  static SubscriptionTier fromString(String? value) {
    switch (value) {
      case 'no_ads':
        return SubscriptionTier.noAds;
      case 'premium':
        return SubscriptionTier.premium;
      case 'free':
      default:
        return SubscriptionTier.free;
    }
  }

  String get dbValue {
    switch (this) {
      case SubscriptionTier.free:
        return 'free';
      case SubscriptionTier.noAds:
        return 'no_ads';
      case SubscriptionTier.premium:
        return 'premium';
    }
  }

  String get labelAr {
    switch (this) {
      case SubscriptionTier.free:
        return 'Plan Gratuito (\$ 0)';
      case SubscriptionTier.noAds:
        return 'Sin publicidad (\$ 2 USD/mes)';
      case SubscriptionTier.premium:
        return 'Plan Premium (\$ 3 USD/mes)';
    }
  }

  bool get isFree => this == SubscriptionTier.free;
  bool get hidesAds =>
      this == SubscriptionTier.noAds || this == SubscriptionTier.premium;
  bool get isPremium => this == SubscriptionTier.premium;

  String get shortTitleAr {
    switch (this) {
      case SubscriptionTier.free:
        return 'Plan Gratuito';
      case SubscriptionTier.noAds:
        return 'Sin Publicidad';
      case SubscriptionTier.premium:
        return 'Plan Premium';
    }
  }

  String get priceLabelAr {
    switch (this) {
      case SubscriptionTier.free:
        return r'$ 0';
      case SubscriptionTier.noAds:
        return r'$ 2 USD / mes';
      case SubscriptionTier.premium:
        return r'$ 3 USD / mes';
    }
  }

  String get productId {
    switch (this) {
      case SubscriptionTier.free:
        return '';
      case SubscriptionTier.noAds:
        return 'taxiya_no_ads_monthly';
      case SubscriptionTier.premium:
        return 'taxiya_premium_monthly';
    }
  }
}

class Locality {
  const Locality({
    required this.id,
    required this.name,
    required this.province,
    required this.center,
    required this.radiusKm,
    required this.isActive,
  });

  final String id;
  final String name;
  final String province;
  final GeoPoint center;
  final double radiusKm;
  final bool isActive;

  factory Locality.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String?) ?? 'Belén';
    return Locality(
      id: json['id'] as String,
      name: name,
      province: (json['province'] as String?) ?? 'Catamarca',
      center:
          parsePostGisPoint(json['center_location']) ??
          CatamarcaDefaults.forLocalityName(name),
      radiusKm: (json['radius_km'] as num?)?.toDouble() ?? 12.0,
      isActive: (json['is_active'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'id': id,
    'name': name,
    'province': province,
    'center_location': {'lat': center.lat, 'lng': center.lng},
    'radius_km': radiusKm,
    'is_active': isActive,
  };
}

class TaxiCompany {
  const TaxiCompany({
    required this.id,
    required this.localityId,
    required this.name,
    required this.badgeColor,
    required this.logoUrl,
    required this.isActive,
    this.phone,
    this.whatsapp,
  });

  final String id;
  final String localityId;
  final String name;
  final String badgeColor;
  final String? logoUrl;
  final bool isActive;
  final String? phone;
  final String? whatsapp;

  String? get bestWhatsAppDigits {
    final w = whatsapp?.trim();
    if (w != null && w.isNotEmpty) return w;
    final p = phone?.trim();
    return (p != null && p.isNotEmpty) ? p : null;
  }

  factory TaxiCompany.fromJson(Map<String, dynamic> json) {
    return TaxiCompany(
      id: json['id'] as String,
      localityId: json['locality_id'] as String,
      name: (json['name'] as String?) ?? 'Empresa privada',
      badgeColor: (json['badge_color'] as String?) ?? '#0284C7',
      logoUrl: json['logo_url'] as String?,
      isActive: (json['is_active'] as bool?) ?? true,
      phone: _nonEmptyString(json['phone'] ?? json['contact_phone']),
      whatsapp: _nonEmptyString(json['whatsapp'] ?? json['whatsapp_number']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'id': id,
    'locality_id': localityId,
    'name': name,
    'badge_color': badgeColor,
    'logo_url': logoUrl,
    'is_active': isActive,
    'phone': phone,
    'whatsapp': whatsapp,
  };
}

class Profile {
  const Profile({
    required this.id,
    required this.fullName,
    required this.phone,
    required this.email,
    required this.role,
    required this.accountStatus,
    required this.localityId,
    required this.avatarUrl,
    required this.subscriptionTier,
    required this.subscriptionExpiresAt,
    required this.fcmToken,
    required this.themeMode,
    required this.notifyPromos,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String? fullName;
  final String? phone;
  final String? email;
  final TaxiyaRole role;
  final TaxiyaAccountStatus accountStatus;
  final String? localityId;
  final String? avatarUrl;
  final SubscriptionTier subscriptionTier;
  final DateTime? subscriptionExpiresAt;
  final String? fcmToken;
  final String themeMode;
  final bool notifyPromos;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory Profile.fromJson(Map<String, dynamic> json) {
    return Profile(
      id: json['id'] as String,
      fullName: json['full_name'] as String?,
      phone: json['phone'] as String?,
      email: json['email'] as String?,
      role: TaxiyaRole.fromString(json['role'] as String?),
      accountStatus: TaxiyaAccountStatus.fromString(
        json['account_status'] as String?,
      ),
      localityId: json['locality_id'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      subscriptionTier: SubscriptionTier.fromString(
        json['subscription_tier'] as String?,
      ),
      subscriptionExpiresAt: _parseDate(json['subscription_expires_at']),
      fcmToken: json['fcm_token'] as String?,
      themeMode: (json['theme_mode'] as String?) ?? 'system',
      notifyPromos: (json['notify_promos'] as bool?) ?? true,
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'id': id,
    'full_name': fullName,
    'phone': phone,
    'email': email,
    'role': role.name,
    'account_status': accountStatus.name,
    'locality_id': localityId,
    'avatar_url': avatarUrl,
    'subscription_tier': subscriptionTier.dbValue,
    'subscription_expires_at': subscriptionExpiresAt?.toIso8601String(),
    'fcm_token': fcmToken,
    'theme_mode': themeMode,
    'notify_promos': notifyPromos,
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };

  bool get showsAds => !subscriptionTier.hidesAds;
  bool get isPremium => subscriptionTier.isPremium;

  Profile copyWith({
    String? fullName,
    String? phone,
    String? email,
    TaxiyaAccountStatus? accountStatus,
    String? localityId,
    String? avatarUrl,
    SubscriptionTier? subscriptionTier,
    DateTime? subscriptionExpiresAt,
    bool clearSubscriptionExpiresAt = false,
    String? fcmToken,
    String? themeMode,
    bool? notifyPromos,
  }) {
    return Profile(
      id: id,
      fullName: fullName ?? this.fullName,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      role: role,
      accountStatus: accountStatus ?? this.accountStatus,
      localityId: localityId ?? this.localityId,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      subscriptionTier: subscriptionTier ?? this.subscriptionTier,
      subscriptionExpiresAt: clearSubscriptionExpiresAt
          ? null
          : (subscriptionExpiresAt ?? this.subscriptionExpiresAt),
      fcmToken: fcmToken ?? this.fcmToken,
      themeMode: themeMode ?? this.themeMode,
      notifyPromos: notifyPromos ?? this.notifyPromos,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

class DriverDetails {
  const DriverDetails({
    required this.userId,
    required this.companyId,
    this.dni,
    this.municipalMobileNum,
    required this.carBrand,
    required this.carModel,
    required this.carColor,
    required this.carType,
    required this.carPhotoUrl,
    required this.plateNumber,
    required this.selfieUrl,
    required this.licenseFrontUrl,
    required this.licenseBackUrl,
    required this.municipalPermitUrl,
    required this.permitExpiryDate,
    this.licenseExpiryDate,
    this.insuranceExpiryDate,
    this.rtvExpiryDate,
    required this.showPlatePublic,
    required this.showPermitPublic,
    required this.isOnline,
    this.isStreetBusy = false,
    required this.currentLocation,
    required this.lastLocationAt,
    required this.ratingAvg,
    required this.totalTrips,
  });

  final String userId;
  final String? companyId;
  final String? dni;
  final String? municipalMobileNum;
  final String? carBrand;
  final String? carModel;
  final String? carColor;
  final String? carType;
  final String? carPhotoUrl;
  final String? plateNumber;
  final String? selfieUrl;
  final String? licenseFrontUrl;
  final String? licenseBackUrl;
  final String? municipalPermitUrl;
  final DateTime? permitExpiryDate;
  final DateTime? licenseExpiryDate;
  final DateTime? insuranceExpiryDate;
  final DateTime? rtvExpiryDate;
  final bool showPlatePublic;
  final bool showPermitPublic;
  final bool isOnline;
  final bool isStreetBusy;
  final GeoPoint? currentLocation;
  final DateTime? lastLocationAt;
  final double? ratingAvg;
  final int totalTrips;

  bool get isMunicipalPermitExpired {
    final expiry = permitExpiryDate?.toLocal();
    if (expiry == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expiryDay = DateTime(expiry.year, expiry.month, expiry.day);
    return expiryDay.isBefore(today);
  }

  bool get hasCompleteDossier =>
      (dni?.trim().isNotEmpty ?? false) &&
      (selfieUrl?.isNotEmpty ?? false) &&
      (licenseFrontUrl?.isNotEmpty ?? false) &&
      (licenseBackUrl?.isNotEmpty ?? false) &&
      (municipalPermitUrl?.isNotEmpty ?? false) &&
      (carPhotoUrl?.isNotEmpty ?? false) &&
      (plateNumber?.isNotEmpty ?? false) &&
      permitExpiryDate != null;

  bool get isGpsStale {
    if (lastLocationAt == null) return true;
    return DateTime.now().difference(lastLocationAt!.toLocal()).inSeconds > 15;
  }

  factory DriverDetails.fromJson(Map<String, dynamic> json) {
    return DriverDetails(
      userId: json['user_id'] as String,
      companyId: json['company_id'] as String?,
      dni: json['dni'] as String?,
      municipalMobileNum: json['municipal_mobile_num'] as String?,
      carBrand: json['car_brand'] as String?,
      carModel: json['car_model'] as String?,
      carColor: json['car_color'] as String?,
      carType: json['car_type'] as String?,
      carPhotoUrl: json['car_photo_url'] as String?,
      plateNumber: json['plate_number'] as String?,
      selfieUrl: json['selfie_url'] as String?,
      licenseFrontUrl: json['license_front_url'] as String?,
      licenseBackUrl: json['license_back_url'] as String?,
      municipalPermitUrl: json['municipal_permit_url'] as String?,
      permitExpiryDate: _parseDate(json['permit_expiry_date']),
      licenseExpiryDate: _parseDate(json['license_expiry_date']),
      insuranceExpiryDate: _parseDate(json['insurance_expiry_date']),
      rtvExpiryDate: _parseDate(json['rtv_expiry_date']),
      showPlatePublic: (json['show_plate_public'] as bool?) ?? true,
      showPermitPublic: (json['show_permit_public'] as bool?) ?? true,
      isOnline: (json['is_online'] as bool?) ?? false,
      isStreetBusy: (json['is_street_busy'] as bool?) ?? false,
      currentLocation: parsePostGisPoint(json['current_location']),
      lastLocationAt: _parseDate(json['last_location_at']),
      ratingAvg: (json['rating_avg'] as num?)?.toDouble(),
      totalTrips: (json['total_trips'] as int?) ?? 0,
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'user_id': userId,
    'company_id': companyId,
    'dni': dni,
    'municipal_mobile_num': municipalMobileNum,
    'car_brand': carBrand,
    'car_model': carModel,
    'car_color': carColor,
    'car_type': carType,
    'car_photo_url': carPhotoUrl,
    'plate_number': plateNumber,
    'selfie_url': selfieUrl,
    'license_front_url': licenseFrontUrl,
    'license_back_url': licenseBackUrl,
    'municipal_permit_url': municipalPermitUrl,
    'permit_expiry_date': permitExpiryDate?.toIso8601String(),
    'license_expiry_date': licenseExpiryDate?.toIso8601String(),
    'insurance_expiry_date': insuranceExpiryDate?.toIso8601String(),
    'rtv_expiry_date': rtvExpiryDate?.toIso8601String(),
    'show_plate_public': showPlatePublic,
    'show_permit_public': showPermitPublic,
    'is_online': isOnline,
    'is_street_busy': isStreetBusy,
    'current_location': currentLocation == null
        ? null
        : {'lat': currentLocation!.lat, 'lng': currentLocation!.lng},
    'last_location_at': lastLocationAt?.toIso8601String(),
    'rating_avg': ratingAvg,
    'total_trips': totalTrips,
  };
}

class Landmark {
  const Landmark({
    required this.id,
    required this.localityId,
    required this.name,
    required this.category,
    required this.location,
    required this.isPublic,
    required this.status,
    required this.createdBy,
    required this.createdAt,
  });

  final String id;
  final String localityId;
  final String name;
  final String? category;
  final GeoPoint? location;
  final bool isPublic;
  final String status;
  final String? createdBy;
  final DateTime? createdAt;

  factory Landmark.fromJson(Map<String, dynamic> json) {
    return Landmark(
      id: json['id'] as String,
      localityId: json['locality_id'] as String,
      name: (json['name'] as String?) ?? 'Punto sin nombre',
      category: json['category'] as String?,
      location: parsePostGisPoint(json['location']),
      isPublic: (json['is_public'] as bool?) ?? false,
      status: (json['status'] as String?) ?? 'pending',
      createdBy: json['created_by'] as String?,
      createdAt: _parseDate(json['created_at']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'id': id,
    'locality_id': localityId,
    'name': name,
    'category': category,
    'location': location == null
        ? null
        : {'lat': location!.lat, 'lng': location!.lng},
    'is_public': isPublic,
    'status': status,
    'created_by': createdBy,
    'created_at': createdAt?.toIso8601String(),
  };
}

DateTime? _parseDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw;
  if (raw is String && raw.isNotEmpty) {
    return DateTime.tryParse(raw);
  }
  return null;
}

String? _nonEmptyString(dynamic raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

/// Etiquetas de necesidades especiales del traslado almacenadas en `taxiya.trips.trip_needs`.
enum TripNeed {
  largeLuggage('large_luggage', 'Equipaje grande'),
  wheelchair('wheelchair', 'Silla de ruedas'),
  pet('pet', 'Viajo con mascota');

  const TripNeed(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static TripNeed? fromCode(String? raw) {
    final clean = raw?.trim();
    if (clean == null || clean.isEmpty) return null;
    for (final value in TripNeed.values) {
      if (value.code == clean) return value;
    }
    return null;
  }

  static List<String> parseCodes(dynamic raw) {
    if (raw == null) return const <String>[];
    final items = <String>[];
    if (raw is List) {
      for (final item in raw) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) items.add(s);
      }
    } else if (raw is String) {
      final cleaned = raw.trim();
      if (cleaned.startsWith('{') && cleaned.endsWith('}')) {
        final inner = cleaned.substring(1, cleaned.length - 1);
        for (final part in inner.split(',')) {
          final s = part.replaceAll('"', '').trim();
          if (s.isNotEmpty) items.add(s);
        }
      } else if (cleaned.isNotEmpty) {
        for (final part in cleaned.split(',')) {
          final s = part.trim();
          if (s.isNotEmpty) items.add(s);
        }
      }
    }
    final seen = <String>{};
    return items.where((String c) => seen.add(c)).toList();
  }
}

/// Estado del ciclo de vida de un viaje en `taxiya.trips`.
enum TripStatus {
  searching('searching', 'Buscando taxi'),
  requested('requested', 'Solicitado'),
  accepted('accepted', 'Taxi asignado'),
  arriving('arriving', 'En camino a buscarte'),
  inDoor('in_door', 'Taxi en la puerta'),
  inProgress('in_progress', 'Viaje en curso'),
  waiting('waiting', 'En espera (ida y vuelta)'),
  waitingReturn('waiting_return', 'En espera (ida y vuelta)'),
  completed('completed', 'Viaje finalizado'),
  cancelled('cancelled', 'Viaje cancelado');

  const TripStatus(this.dbValue, this.labelAr);

  final String dbValue;
  final String labelAr;

  static TripStatus fromString(String? raw) {
    for (final value in TripStatus.values) {
      if (value.dbValue == raw) return value;
    }
    return TripStatus.searching;
  }

  bool get isTerminal =>
      this == TripStatus.completed || this == TripStatus.cancelled;

  bool get isSearching =>
      this == TripStatus.searching || this == TripStatus.requested;

  bool get isWaitingState =>
      this == TripStatus.waiting || this == TripStatus.waitingReturn;

  bool get isDriverAssigned => !isSearching && !isTerminal;
}

/// Evento individual en la línea de tiempo auditada `taxiya.trips.event_log`.
class TripEventEntry {
  const TripEventEntry({
    required this.status,
    required this.actor,
    required this.timestamp,
    this.offline = false,
    this.note,
  });

  final String status;
  final String actor;
  final DateTime timestamp;
  final bool offline;
  final String? note;

  TripEventEntry copyWith({
    String? status,
    String? actor,
    DateTime? timestamp,
    bool? offline,
    String? note,
  }) {
    return TripEventEntry(
      status: status ?? this.status,
      actor: actor ?? this.actor,
      timestamp: timestamp ?? this.timestamp,
      offline: offline ?? this.offline,
      note: note ?? this.note,
    );
  }

  factory TripEventEntry.fromJson(Map<String, dynamic> json) {
    final ts =
        _parseDate(json['timestamp'] ?? json['at'] ?? json['ts']) ??
        DateTime.now().toUtc();
    return TripEventEntry(
      status: (json['status'] ?? json['event'] ?? '').toString().trim(),
      actor: (json['actor'] ?? 'system').toString().trim(),
      timestamp: ts.toUtc(),
      offline: json['offline'] == true,
      note: json['note']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'status': status,
    'actor': actor,
    'timestamp': timestamp.toUtc().toIso8601String(),
    if (offline) 'offline': true,
    if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
  };

  static List<TripEventEntry> parseList(dynamic raw) {
    if (raw == null) return const <TripEventEntry>[];
    List<dynamic>? list;
    if (raw is List) {
      list = raw;
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) list = decoded;
      } catch (_) {}
    }
    if (list == null) return const <TripEventEntry>[];
    final items = <TripEventEntry>[];
    for (final item in list) {
      if (item is Map) {
        final entry = TripEventEntry.fromJson(Map<String, dynamic>.from(item));
        if (entry.status.isNotEmpty) items.add(entry);
      }
    }
    items.sort(
      (TripEventEntry a, TripEventEntry b) => a.timestamp.compareTo(b.timestamp),
    );
    return items;
  }

  /// Combina listas eliminando duplicados exactos y ordenando cronológicamente.
  static List<TripEventEntry> mergeChronologicalLogs(
    List<TripEventEntry> base,
    List<TripEventEntry> incoming,
  ) {
    final seen = <String>{};
    final merged = <TripEventEntry>[];
    for (final entry in <TripEventEntry>[...base, ...incoming]) {
      if (entry.status.trim().isEmpty) continue;
      final key =
          '${entry.status}|${entry.actor}|${entry.timestamp.toUtc().millisecondsSinceEpoch}';
      if (seen.add(key)) {
        merged.add(entry);
      }
    }
    merged.sort(
      (TripEventEntry a, TripEventEntry b) => a.timestamp.compareTo(b.timestamp),
    );
    return merged;
  }
}

/// Registro de traslado en `taxiya.trips`.
class Trip {
  const Trip({
    required this.id,
    required this.passengerId,
    required this.driverId,
    required this.localityId,
    required this.status,
    required this.originAddress,
    required this.originPoint,
    required this.destAddress,
    required this.destPoint,
    required this.isRoundTrip,
    required this.waitMinutes,
    required this.scheduledFor,
    required this.cancelReason,
    required this.cancelledBy,
    required this.acceptedAt,
    required this.startedAt,
    required this.completedAt,
    required this.createdAt,
    this.arrivedAt,
    this.updatedAt,
    this.eventLog = const <TripEventEntry>[],
    this.tripNeeds = const <String>[],
    this.riderName,
    this.riderPhone,
  });

  final String id;
  final String passengerId;
  final String? driverId;
  final String? localityId;
  final TripStatus status;
  final String? originAddress;
  final GeoPoint? originPoint;
  final String? destAddress;
  final GeoPoint? destPoint;
  final bool isRoundTrip;
  final int? waitMinutes;
  final DateTime? scheduledFor;
  final String? cancelReason;
  final String? cancelledBy;
  final DateTime? acceptedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? createdAt;
  final DateTime? arrivedAt;
  final DateTime? updatedAt;
  final List<TripEventEntry> eventLog;
  final List<String> tripNeeds;
  final String? riderName;
  final String? riderPhone;

  List<TripNeed> get parsedTripNeeds =>
      tripNeeds.map(TripNeed.fromCode).whereType<TripNeed>().toList();

  bool get hasThirdPartyRider =>
      riderName != null && riderName!.trim().isNotEmpty;

  /// Habilita "Olvidé algo en este auto" en viajes finalizados dentro de las últimas 24 hs.
  bool isEligibleForLostItemReport([DateTime? now]) {
    if (status != TripStatus.completed) return false;
    final ref = (completedAt ?? updatedAt ?? createdAt)?.toLocal();
    if (ref == null) return false;
    final diff = (now ?? DateTime.now()).difference(ref);
    return !diff.isNegative && diff <= const Duration(hours: 24);
  }

  /// Momento desde el cual comienza a correr la búsqueda activa para el fallback de 2 min.
  DateTime? get searchingAnchorTime {
    final scheduled = scheduledFor?.toLocal();
    final created = createdAt?.toLocal();
    if (scheduled != null) {
      final windowStart = scheduled.subtract(const Duration(minutes: 30));
      if (created == null || windowStart.isAfter(created)) {
        return windowStart;
      }
    }
    return created;
  }

  /// Determina si el traslado ocurrió o inició dentro del Turno Nocturno (00:00 a 06:00).
  bool get isNightShiftTrip {
    final ref = (startedAt ?? acceptedAt ?? createdAt)?.toLocal();
    if (ref == null) return false;
    return ref.hour >= 0 && ref.hour < 6;
  }

  /// El chat permite lectura y escritura durante el viaje y hasta 15 minutos después de finalizar o cancelar.
  bool get isChatWritable {
    if (!status.isTerminal) return true;
    final ref = (completedAt ?? updatedAt ?? acceptedAt ?? createdAt)?.toLocal();
    if (ref == null) return false;
    return DateTime.now().difference(ref) <= const Duration(minutes: 15);
  }

  /// Tiempo restante (en minutos enteros hacia arriba) para que cierre el chat post-viaje.
  int get remainingChatMinutes {
    if (!status.isTerminal) return 15;
    final ref = (completedAt ?? updatedAt ?? acceptedAt ?? createdAt)?.toLocal();
    if (ref == null) return 0;
    final left = const Duration(minutes: 15) - DateTime.now().difference(ref);
    if (left.isNegative || left.inSeconds == 0) return 0;
    return (left.inSeconds / 60).ceil();
  }

  /// Indica si una reserva programada todavía espera llegar a la ventana de despacho (30 min antes).
  bool isScheduledStillDormant([DateTime? now]) {
    final scheduled = scheduledFor?.toLocal();
    if (scheduled == null) return false;
    final current = now ?? DateTime.now();
    return scheduled.difference(current) > const Duration(minutes: 30);
  }

  bool isReadyForDriverDispatch([DateTime? now]) {
    final scheduled = scheduledFor?.toLocal();
    if (scheduled == null) return true;
    final current = now ?? DateTime.now();
    return !current.isBefore(scheduled.subtract(const Duration(minutes: 30)));
  }

  factory Trip.fromJson(Map<String, dynamic> json) {
    return Trip(
      id: json['id'] as String,
      passengerId: json['passenger_id'] as String,
      driverId: json['driver_id'] as String?,
      localityId: json['locality_id'] as String?,
      status: TripStatus.fromString(json['status'] as String?),
      originAddress: json['origin_address'] as String?,
      originPoint: parsePostGisPoint(json['origin_point']),
      destAddress: json['dest_address'] as String?,
      destPoint: parsePostGisPoint(json['dest_point']),
      isRoundTrip: (json['is_round_trip'] as bool?) ?? false,
      waitMinutes: (json['wait_minutes'] as num?)?.toInt(),
      scheduledFor: _parseDate(json['scheduled_for']),
      cancelReason: json['cancel_reason'] as String?,
      cancelledBy: json['cancelled_by'] as String?,
      acceptedAt: _parseDate(json['accepted_at']),
      startedAt: _parseDate(json['started_at']),
      completedAt: _parseDate(json['completed_at']),
      createdAt: _parseDate(json['created_at']),
      arrivedAt: _parseDate(json['arrived_at']),
      updatedAt: _parseDate(json['updated_at']),
      eventLog: TripEventEntry.parseList(json['event_log']),
      tripNeeds: TripNeed.parseCodes(json['trip_needs']),
      riderName: _nonEmptyString(json['rider_name']),
      riderPhone: _nonEmptyString(json['rider_phone']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'id': id,
    'passenger_id': passengerId,
    'driver_id': driverId,
    'locality_id': localityId,
    'status': status.dbValue,
    'origin_address': originAddress,
    'origin_point': originPoint == null
        ? null
        : {'lat': originPoint!.lat, 'lng': originPoint!.lng},
    'dest_address': destAddress,
    'dest_point': destPoint == null
        ? null
        : {'lat': destPoint!.lat, 'lng': destPoint!.lng},
    'is_round_trip': isRoundTrip,
    'wait_minutes': waitMinutes,
    'scheduled_for': scheduledFor?.toIso8601String(),
    'cancel_reason': cancelReason,
    'cancelled_by': cancelledBy,
    'accepted_at': acceptedAt?.toIso8601String(),
    'started_at': startedAt?.toIso8601String(),
    'completed_at': completedAt?.toIso8601String(),
    'created_at': createdAt?.toIso8601String(),
    'arrived_at': arrivedAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
    'event_log': eventLog.map((e) => e.toJson()).toList(),
    'trip_needs': tripNeeds,
    'rider_name': riderName,
    'rider_phone': riderPhone,
  };

  /// Identificadores de choferes favoritos priorizados 10 s antes cuando un pasajero Premium solicita el viaje.
  List<String> get preferredDriverIds =>
      TaxiyaTripPriorityUtils.parsePreferredDrivers(cancelReason);

  Trip copyWith({
    String? driverId,
    bool clearDriverId = false,
    TripStatus? status,
    String? cancelReason,
    bool clearCancelReason = false,
    String? cancelledBy,
    DateTime? acceptedAt,
    DateTime? arrivedAt,
    DateTime? startedAt,
    DateTime? completedAt,
    DateTime? updatedAt,
    List<TripEventEntry>? eventLog,
    List<String>? tripNeeds,
    String? riderName,
    String? riderPhone,
  }) {
    return Trip(
      id: id,
      passengerId: passengerId,
      driverId: clearDriverId ? null : (driverId ?? this.driverId),
      localityId: localityId,
      status: status ?? this.status,
      originAddress: originAddress,
      originPoint: originPoint,
      destAddress: destAddress,
      destPoint: destPoint,
      isRoundTrip: isRoundTrip,
      waitMinutes: waitMinutes,
      scheduledFor: scheduledFor,
      cancelReason: clearCancelReason
          ? null
          : (cancelReason ?? this.cancelReason),
      cancelledBy: cancelledBy ?? this.cancelledBy,
      acceptedAt: acceptedAt ?? this.acceptedAt,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
      createdAt: createdAt,
      arrivedAt: arrivedAt ?? this.arrivedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      eventLog: eventLog ?? this.eventLog,
      tripNeeds: tripNeeds ?? this.tripNeeds,
      riderName: riderName ?? this.riderName,
      riderPhone: riderPhone ?? this.riderPhone,
    );
  }
}

/// Mensaje de chat dentro de un viaje (`taxiya.trip_messages`).
class TripMessage {
  const TripMessage({
    required this.id,
    required this.tripId,
    required this.senderId,
    required this.message,
    required this.createdAt,
  });

  final String id;
  final String tripId;
  final String senderId;
  final String message;
  final DateTime? createdAt;

  factory TripMessage.fromJson(Map<String, dynamic> json) {
    return TripMessage(
      id: json['id'] as String,
      tripId: json['trip_id'] as String,
      senderId: json['sender_id'] as String,
      message: (json['message'] as String?) ?? '',
      createdAt: _parseDate(json['created_at']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'id': id,
    'trip_id': tripId,
    'sender_id': senderId,
    'message': message,
    'created_at': createdAt?.toIso8601String(),
  };
}

/// Calificación de 1 a 5 estrellas emitida por un pasajero (`taxiya.ratings`).
class TripRating {
  const TripRating({
    required this.id,
    required this.tripId,
    required this.passengerId,
    required this.driverId,
    required this.stars,
    required this.comment,
    required this.createdAt,
  });

  final String id;
  final String tripId;
  final String passengerId;
  final String driverId;
  final int stars;
  final String? comment;
  final DateTime? createdAt;

  factory TripRating.fromJson(Map<String, dynamic> json) {
    return TripRating(
      id: json['id'] as String,
      tripId: json['trip_id'] as String,
      passengerId: json['passenger_id'] as String,
      driverId: json['driver_id'] as String,
      stars: (json['stars'] as num?)?.toInt() ?? 5,
      comment: json['comment'] as String?,
      createdAt: _parseDate(json['created_at']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'id': id,
    'trip_id': tripId,
    'passenger_id': passengerId,
    'driver_id': driverId,
    'stars': stars,
    'comment': comment,
    'created_at': createdAt?.toIso8601String(),
  };
}

/// Niveles evolutivos de las insignias de TaxiYa (Nivel 0 = sin insignia, 1 a 6 = Madera a Obsidiana).
enum BadgeLevel {
  none(
    level: 0,
    fileSuffix: '',
    labelAr: 'Sin nivel',
    colorHex: 0xFF64748B,
    priorityAdvantageSeconds: 0,
  ),
  madera(
    level: 1,
    fileSuffix: '1_madera',
    labelAr: 'Madera',
    colorHex: 0xFF8B5A2B,
    priorityAdvantageSeconds: 2,
  ),
  cobre(
    level: 2,
    fileSuffix: '2_cobre',
    labelAr: 'Cobre',
    colorHex: 0xFFB87333,
    priorityAdvantageSeconds: 2,
  ),
  plata(
    level: 3,
    fileSuffix: '3_plata',
    labelAr: 'Plata',
    colorHex: 0xFF94A3B8,
    priorityAdvantageSeconds: 5,
  ),
  oro(
    level: 4,
    fileSuffix: '4_oro',
    labelAr: 'Oro',
    colorHex: 0xFFF59E0B,
    priorityAdvantageSeconds: 5,
  ),
  diamante(
    level: 5,
    fileSuffix: '5_diamante',
    labelAr: 'Diamante',
    colorHex: 0xFF38BDF8,
    priorityAdvantageSeconds: 8,
  ),
  obsidiana(
    level: 6,
    fileSuffix: '6_obsidiana',
    labelAr: 'Obsidiana',
    colorHex: 0xFF312E81,
    priorityAdvantageSeconds: 8,
  );

  const BadgeLevel({
    required this.level,
    required this.fileSuffix,
    required this.labelAr,
    required this.colorHex,
    required this.priorityAdvantageSeconds,
  });

  final int level;
  final String fileSuffix;
  final String labelAr;
  final int colorHex;
  final int priorityAdvantageSeconds;

  static const List<BadgeLevel> unlockableLevels = <BadgeLevel>[
    madera,
    cobre,
    plata,
    oro,
    diamante,
    obsidiana,
  ];

  static BadgeLevel fromLevelInt(int? raw) {
    if (raw == null || raw <= 0) return BadgeLevel.none;
    final clamped = raw.clamp(1, 6);
    for (final value in unlockableLevels) {
      if (value.level == clamped) return value;
    }
    return BadgeLevel.madera;
  }

  bool get isEarned => level >= 1;
  bool get grantsVisiblePassengerBadge => level >= 1;
  bool get grantsPassengerCardBorder => level >= 3;
  bool get grantsSpecialBorder => level >= 5;
  bool get grantsPremiumZoneStatsFor15Days => level >= 5;

  String get rewardSummaryAr {
    switch (this) {
      case BadgeLevel.none:
        return 'Alcanzá el primer objetivo para desbloquear Madera.';
      case BadgeLevel.madera:
      case BadgeLevel.cobre:
        return 'Insignia visible al pasajero y +2 s de prioridad en pedidos cercanos.';
      case BadgeLevel.plata:
      case BadgeLevel.oro:
        return 'Borde $labelAr en tu tarjeta del pasajero y +5 s de prioridad en pedidos.';
      case BadgeLevel.diamante:
      case BadgeLevel.obsidiana:
        return 'Borde especial $labelAr, +8 s de prioridad y estadísticas por zona (Premium) por 15 días.';
    }
  }
}

/// Categorías oficiales de insignias progresivas del chofer en `taxiya.driver_badges`.
enum DriverBadgeCode {
  punctual(
    code: 'punctual',
    filePrefix: 'puntual',
    labelAr: 'Conductor Puntual',
    unitAr: 'viajes puntuales',
    descriptionAr:
        'Viajes completados sin demoras ni cancelaciones al llegar al origen.',
    defaultThresholds: <int>[5, 15, 35, 70, 120, 200],
  ),
  localFav(
    code: 'local_fav',
    filePrefix: 'favorito',
    labelAr: 'Favorito del Pueblo',
    unitAr: 'votos positivos (4-5 ★)',
    descriptionAr: 'Calificaciones de 4 o 5 estrellas recibidas de pasajeros.',
    defaultThresholds: <int>[3, 10, 25, 50, 100, 200],
  ),
  impeccable(
    code: 'impeccable',
    filePrefix: 'impecable',
    labelAr: 'Servicio Impecable',
    unitAr: 'viajes sin cancelar',
    descriptionAr:
        'Racha de viajes completados sin cancelar desde tu cuenta de chofer.',
    defaultThresholds: <int>[5, 15, 30, 60, 100, 180],
  ),
  nightShift(
    code: 'night_shift',
    filePrefix: 'nocturno',
    labelAr: 'Turno Nocturno',
    unitAr: 'viajes nocturnos',
    descriptionAr: 'Viajes realizados entre las 00:00 y las 06:00 hs.',
    defaultThresholds: <int>[3, 8, 20, 40, 75, 120],
  ),
  veteran(
    code: 'veteran',
    filePrefix: 'veterano',
    labelAr: 'Veterano Local',
    unitAr: 'viajes completados',
    descriptionAr: 'Historial total de viajes completados en tu localidad.',
    defaultThresholds: <int>[10, 30, 75, 150, 300, 500],
  );

  const DriverBadgeCode({
    required this.code,
    required this.filePrefix,
    required this.labelAr,
    required this.unitAr,
    required this.descriptionAr,
    required this.defaultThresholds,
  });

  final String code;
  final String filePrefix;
  final String labelAr;
  final String unitAr;
  final String descriptionAr;
  final List<int> defaultThresholds;

  String assetFileName(BadgeLevel level) {
    final target = level.isEarned ? level : BadgeLevel.madera;
    return '${filePrefix}_${target.fileSuffix}.png';
  }

  String assetPath(BadgeLevel level) =>
      'packages/taxiya_core/assets/badges/${assetFileName(level)}';

  static DriverBadgeCode? fromString(String? raw) {
    for (final value in DriverBadgeCode.values) {
      if (value.code == raw) return value;
    }
    return null;
  }
}

/// Configuración editable de metas por categoría y localidad (`taxiya.badge_configs`).
class BadgeConfig {
  const BadgeConfig({
    required this.id,
    required this.localityId,
    required this.badgeCode,
    required this.thresholds,
    this.updatedAt,
  });

  final String id;
  final String localityId;
  final DriverBadgeCode badgeCode;
  final List<int> thresholds; // 6 enteros [Madera..Obsidiana]
  final DateTime? updatedAt;

  BadgeLevel levelForCount(int value) {
    var achieved = BadgeLevel.none;
    for (var i = 0; i < BadgeLevel.unlockableLevels.length; i++) {
      final threshold = i < thresholds.length
          ? thresholds[i]
          : badgeCode.defaultThresholds[i];
      if (value >= threshold) {
        achieved = BadgeLevel.unlockableLevels[i];
      }
    }
    return achieved;
  }

  int thresholdFor(BadgeLevel lvl) {
    if (!lvl.isEarned) return 0;
    final idx = lvl.level - 1;
    return idx < thresholds.length
        ? thresholds[idx]
        : badgeCode.defaultThresholds[idx];
  }

  int? nextThresholdFor(BadgeLevel current) {
    if (current.level >= 6) return null;
    final nextIdx =
        current.level; // 0 -> índice 0 (Madera), ..., 5 -> índice 5 (Obsidiana)
    return nextIdx < thresholds.length
        ? thresholds[nextIdx]
        : badgeCode.defaultThresholds[nextIdx];
  }

  factory BadgeConfig.forDefault(
    DriverBadgeCode code, {
    String localityId = 'default',
  }) {
    return BadgeConfig(
      id: 'default-${code.code}',
      localityId: localityId,
      badgeCode: code,
      thresholds: List<int>.from(code.defaultThresholds),
    );
  }

  static Map<DriverBadgeCode, BadgeConfig> defaultsMap({
    String localityId = 'default',
  }) {
    return <DriverBadgeCode, BadgeConfig>{
      for (final code in DriverBadgeCode.values)
        code: BadgeConfig.forDefault(code, localityId: localityId),
    };
  }

  factory BadgeConfig.fromJson(Map<String, dynamic> json) {
    final code =
        DriverBadgeCode.fromString(json['badge_code'] as String?) ??
        DriverBadgeCode.punctual;
    final rawList = json['thresholds'];
    final parsed = <int>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is num) parsed.add(item.toInt());
      }
    }
    final normalized = List<int>.generate(6, (int idx) {
      final candidate = idx < parsed.length
          ? parsed[idx]
          : code.defaultThresholds[idx];
      return candidate > 0 ? candidate : code.defaultThresholds[idx];
    });
    return BadgeConfig(
      id: (json['id'] as String?) ?? 'cfg-${code.code}',
      localityId: (json['locality_id'] as String?) ?? '',
      badgeCode: code,
      thresholds: normalized,
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  Map<String, dynamic> toCacheJson() => <String, dynamic>{
    'id': id,
    'locality_id': localityId,
    'badge_code': badgeCode.code,
    'thresholds': thresholds,
    'updated_at': updatedAt?.toIso8601String(),
  };
}

/// Insignia obtenida por un chofer (`taxiya.driver_badges`).
class DriverBadge {
  const DriverBadge({
    required this.id,
    required this.driverId,
    required this.rawCode,
    required this.badgeCode,
    required this.level,
    required this.awardedAt,
    required this.expiresAt,
  });

  final String id;
  final String driverId;
  final String rawCode;
  final DriverBadgeCode? badgeCode;
  final BadgeLevel level;
  final DateTime? awardedAt;
  final DateTime? expiresAt;

  bool get isActive {
    if (!level.isEarned) return false;
    if (expiresAt == null) return true;
    return expiresAt!.toLocal().isAfter(DateTime.now());
  }

  String get displayLabel => badgeCode?.labelAr ?? rawCode;

  String get fullLabelAr =>
      level.isEarned ? '$displayLabel · Nivel ${level.labelAr}' : displayLabel;

  String? get assetPath =>
      badgeCode != null && level.isEarned ? badgeCode!.assetPath(level) : null;

  factory DriverBadge.fromJson(Map<String, dynamic> json) {
    final rawCode = (json['badge_code'] as String?) ?? 'punctual';
    final levelInt = (json['level'] as num?)?.toInt() ?? 1;
    return DriverBadge(
      id: (json['id'] as String?) ?? rawCode,
      driverId: json['driver_id'] as String,
      rawCode: rawCode,
      badgeCode: DriverBadgeCode.fromString(rawCode),
      level: BadgeLevel.fromLevelInt(levelInt),
      awardedAt: _parseDate(json['awarded_at']),
      expiresAt: _parseDate(json['expires_at']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'id': id,
    'driver_id': driverId,
    'badge_code': rawCode,
    'level': level.level,
    'awarded_at': awardedAt?.toIso8601String(),
    'expires_at': expiresAt?.toIso8601String(),
  };
}

/// Evento emitido cuando un chofer sube a un nivel superior en una categoría.
class DriverBadgeLevelUpEvent {
  const DriverBadgeLevelUpEvent({
    required this.badgeCode,
    required this.previousLevel,
    required this.newLevel,
  });

  final DriverBadgeCode badgeCode;
  final BadgeLevel previousLevel;
  final BadgeLevel newLevel;
}

/// Progreso actual de un chofer en una categoría específica hacia los 6 niveles.
class DriverBadgeProgress {
  const DriverBadgeProgress({
    required this.badgeCode,
    required this.currentCount,
    required this.currentLevel,
    required this.thresholds,
    required this.nextTargetCount,
  });

  final DriverBadgeCode badgeCode;
  final int currentCount;
  final BadgeLevel currentLevel;
  final List<int> thresholds;
  final int? nextTargetCount;

  double get progressFraction {
    if (nextTargetCount == null) return 1.0;
    final prevTarget = currentLevel.level >= 2
        ? thresholds[currentLevel.level - 2]
        : 0;
    final span = nextTargetCount! - prevTarget;
    if (span <= 0) return 1.0;
    return ((currentCount - prevTarget) / span).clamp(0.0, 1.0);
  }
}

enum SupportTicketStatus {
  open('open', 'Abierto'),
  inReview('in_review', 'En revisión'),
  inProgress('in_progress', 'En proceso'),
  resolved('resolved', 'Resuelto'),
  closed('closed', 'Cerrado');

  const SupportTicketStatus(this.dbValue, this.labelAr);

  final String dbValue;
  final String labelAr;

  static SupportTicketStatus fromString(String? raw) {
    for (final value in SupportTicketStatus.values) {
      if (value.dbValue == raw) return value;
    }
    return SupportTicketStatus.open;
  }
}

/// Ticket de soporte o alerta de emergencia (`taxiya.support_tickets`).
class SupportTicket {
  const SupportTicket({
    required this.id,
    required this.userId,
    required this.tripId,
    required this.localityId,
    required this.category,
    required this.description,
    required this.isEmergency,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String? tripId;
  final String? localityId;
  final String? category;
  final String? description;
  final bool isEmergency;
  final SupportTicketStatus status;
  final DateTime? createdAt;

  factory SupportTicket.fromJson(Map<String, dynamic> json) {
    return SupportTicket(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      tripId: json['trip_id'] as String?,
      localityId: json['locality_id'] as String?,
      category: json['category'] as String?,
      description: json['description'] as String?,
      isEmergency: (json['is_emergency'] as bool?) ?? false,
      status: SupportTicketStatus.fromString(json['status'] as String?),
      createdAt: _parseDate(json['created_at']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'id': id,
    'user_id': userId,
    'trip_id': tripId,
    'locality_id': localityId,
    'category': category,
    'description': description,
    'is_emergency': isEmergency,
    'status': status.dbValue,
    'created_at': createdAt?.toIso8601String(),
  };
}

/// Información pública del chofer asignado que se muestra en la tarjeta del pasajero.
class DriverPublicSummary {
  const DriverPublicSummary({
    required this.driverId,
    required this.fullName,
    required this.phone,
    required this.avatarUrl,
    required this.companyName,
    required this.companyBadgeColor,
    required this.carBrand,
    required this.carModel,
    required this.carColor,
    required this.carType,
    required this.carPhotoUrl,
    required this.plateNumber,
    required this.municipalMobileNum,
    required this.showPlatePublic,
    required this.showPermitPublic,
    required this.ratingAvg,
    required this.totalTrips,
    required this.currentLocation,
    required this.lastLocationAt,
    required this.activeBadges,
  });

  final String driverId;
  final String? fullName;
  final String? phone;
  final String? avatarUrl;
  final String? companyName;
  final String? companyBadgeColor;
  final String? carBrand;
  final String? carModel;
  final String? carColor;
  final String? carType;
  final String? carPhotoUrl;
  final String? plateNumber;
  final String? municipalMobileNum;
  final bool showPlatePublic;
  final bool showPermitPublic;
  final double? ratingAvg;
  final int totalTrips;
  final GeoPoint? currentLocation;
  final DateTime? lastLocationAt;
  final List<DriverBadge> activeBadges;

  bool get isGpsStale {
    if (lastLocationAt == null) return true;
    return DateTime.now().difference(lastLocationAt!.toLocal()).inSeconds > 15;
  }

  BadgeLevel get highestBorderLevel {
    var best = BadgeLevel.none;
    for (final badge in activeBadges) {
      if (badge.isActive &&
          badge.level.grantsPassengerCardBorder &&
          badge.level.level > best.level) {
        best = badge.level;
      }
    }
    return best;
  }

  bool get hasHighlightedBorder => highestBorderLevel.grantsPassengerCardBorder;

  bool get hasGoldCardReward => hasHighlightedBorder;

  String get displayName => (fullName != null && fullName!.trim().isNotEmpty)
      ? fullName!.trim()
      : 'Chofer habilitado';

  String get vehicleDescription {
    final parts = <String>[
      if (carBrand != null && carBrand!.trim().isNotEmpty) carBrand!.trim(),
      if (carModel != null && carModel!.trim().isNotEmpty) carModel!.trim(),
      if (carColor != null && carColor!.trim().isNotEmpty) carColor!.trim(),
    ];
    return parts.isEmpty ? 'Taxi habilitado' : parts.join(' ');
  }

  String get visiblePlateLabel => showPlatePublic
      ? (plateNumber?.trim().isNotEmpty == true
            ? plateNumber!.trim().toUpperCase()
            : 'No informada')
      : 'Patente oculta por privacidad';

  String get visiblePermitLabel {
    if (!showPermitPublic) return 'Habilitación verificada (oculta)';
    final mobile = municipalMobileNum?.trim();
    if (mobile != null && mobile.isNotEmpty) {
      return 'Móvil municipal $mobile (verificado)';
    }
    return 'Habilitación municipal verificada';
  }
}

/// Período de filtro para la pantalla de rendimiento y gamificación del chofer.
enum StatsPeriod {
  day('Día'),
  week('Semana'),
  month('Mes');

  const StatsPeriod(this.labelAr);
  final String labelAr;
}

/// Resumen calculado de rendimiento, metas progresivas (6 niveles) e insignias del chofer.
class DriverStatsSnapshot {
  const DriverStatsSnapshot({
    required this.period,
    required this.completedTrips,
    required this.nightShiftTrips,
    required this.onlineHours,
    required this.averageRating,
    required this.weeklyCompletedTrips,
    required this.weeklyNightTrips,
    required this.evaluatedTripsCount,
    required this.positiveRatingsCount,
    required this.noCancelStreak,
    required this.badgeProgress,
  });

  final StatsPeriod period;
  final int completedTrips;
  final int nightShiftTrips;
  final double onlineHours;
  final double? averageRating;
  final int weeklyCompletedTrips;
  final int weeklyNightTrips;
  final int evaluatedTripsCount;
  final int positiveRatingsCount;
  final int noCancelStreak;
  final Map<DriverBadgeCode, DriverBadgeProgress> badgeProgress;

  Set<DriverBadgeCode> get earnedBadgeCodes => <DriverBadgeCode>{
    for (final entry in badgeProgress.entries)
      if (entry.value.currentLevel.isEarned) entry.key,
  };

  BadgeLevel get highestBadgeLevel {
    var best = BadgeLevel.none;
    for (final p in badgeProgress.values) {
      if (p.currentLevel.level > best.level) {
        best = p.currentLevel;
      }
    }
    return best;
  }

  int get maxPriorityAdvantageSeconds =>
      highestBadgeLevel.priorityAdvantageSeconds;

  /// Espera aplicada frente a choferes de nivel máximo (+8 s = 0 s, +5 s = 3 s, +2 s = 6 s, Nivel 0 = 8 s).
  int get orderHoldDelaySeconds =>
      (8 - maxPriorityAdvantageSeconds).clamp(0, 8);

  bool get hasOrderPriorityReward => maxPriorityAdvantageSeconds > 0;

  bool get hasGoldBorderReward => highestBadgeLevel.grantsPassengerCardBorder;

  bool get hasZoneStatsReward =>
      highestBadgeLevel.grantsPremiumZoneStatsFor15Days;
}

/// Calcula métricas y progreso de metas locales a partir del historial de viajes, votos y configuración.
abstract final class DriverStatsCalculator {
  static DriverStatsSnapshot compute({
    required String driverId,
    required StatsPeriod period,
    required List<Trip> trips,
    required List<TripRating> ratings,
    required double onlineHoursInPeriod,
    Map<DriverBadgeCode, BadgeConfig>? badgeConfigs,
    double? profileRatingAvg,
    DateTime? now,
  }) {
    final current = (now ?? DateTime.now()).toLocal();
    final periodStart = _startOfPeriod(current, period);
    final weekStart = _startOfPeriod(current, StatsPeriod.week);

    final completedAll = trips
        .where((t) => t.status == TripStatus.completed)
        .toList();

    final inPeriod = completedAll.where((t) {
      final ts = (t.completedAt ?? t.createdAt)?.toLocal();
      return ts != null && !ts.isBefore(periodStart);
    }).toList();

    final inWeek = completedAll.where((t) {
      final ts = (t.completedAt ?? t.createdAt)?.toLocal();
      return ts != null && !ts.isBefore(weekStart);
    }).toList();

    final periodRatings = ratings.where((r) {
      final ts = r.createdAt?.toLocal();
      return ts != null && !ts.isBefore(periodStart);
    }).toList();

    double? avgRating;
    if (periodRatings.isNotEmpty) {
      avgRating =
          periodRatings.fold<int>(0, (acc, r) => acc + r.stars) /
          periodRatings.length;
    } else if (ratings.isNotEmpty) {
      avgRating =
          ratings.fold<int>(0, (acc, r) => acc + r.stars) / ratings.length;
    } else {
      avgRating = profileRatingAvg;
    }

    // Racha sin cancelaciones del chofer ordenando del más reciente al más antiguo
    final sortedByDate = List<Trip>.from(trips)
      ..sort((a, b) {
        final ta = (a.createdAt ?? a.acceptedAt ?? DateTime(2000)).toLocal();
        final tb = (b.createdAt ?? b.acceptedAt ?? DateTime(2000)).toLocal();
        return tb.compareTo(ta);
      });

    var streak = 0;
    for (final trip in sortedByDate) {
      if (trip.status == TripStatus.cancelled && trip.cancelledBy == driverId) {
        break;
      }
      if (trip.status == TripStatus.completed) {
        streak++;
      }
    }

    final totalCompleted = completedAll.length;
    final totalNightTrips = completedAll
        .where((t) => t.isNightShiftTrip)
        .length;
    final positiveRatingsCount = ratings.where((r) => r.stars >= 4).length;

    // Viajes puntuales: aceptados y completados (o tiempo hasta inicio <= 12 min si hay timestamps).
    final punctualTripsCount = completedAll.where((Trip t) {
      if (t.acceptedAt != null && t.startedAt != null) {
        final diffMin = t.startedAt!.difference(t.acceptedAt!).inMinutes;
        return diffMin <= 12;
      }
      return true;
    }).length;

    final metricsByCode = <DriverBadgeCode, int>{
      DriverBadgeCode.punctual: punctualTripsCount,
      DriverBadgeCode.localFav: positiveRatingsCount,
      DriverBadgeCode.impeccable: streak,
      DriverBadgeCode.nightShift: totalNightTrips,
      DriverBadgeCode.veteran: totalCompleted,
    };

    final cfgMap = badgeConfigs ?? BadgeConfig.defaultsMap();
    final badgeProgress = <DriverBadgeCode, DriverBadgeProgress>{};
    for (final code in DriverBadgeCode.values) {
      final cfg = cfgMap[code] ?? BadgeConfig.forDefault(code);
      final count = metricsByCode[code] ?? 0;
      final level = cfg.levelForCount(count);
      badgeProgress[code] = DriverBadgeProgress(
        badgeCode: code,
        currentCount: count,
        currentLevel: level,
        thresholds: cfg.thresholds,
        nextTargetCount: cfg.nextThresholdFor(level),
      );
    }

    return DriverStatsSnapshot(
      period: period,
      completedTrips: inPeriod.length,
      nightShiftTrips: inPeriod.where((t) => t.isNightShiftTrip).length,
      onlineHours: onlineHoursInPeriod,
      averageRating: avgRating,
      weeklyCompletedTrips: inWeek.length,
      weeklyNightTrips: inWeek.where((t) => t.isNightShiftTrip).length,
      evaluatedTripsCount: ratings.isNotEmpty ? ratings.length : totalCompleted,
      positiveRatingsCount: positiveRatingsCount,
      noCancelStreak: streak,
      badgeProgress: badgeProgress,
    );
  }

  static DateTime startOfPeriod(DateTime current, StatsPeriod period) =>
      _startOfPeriod(current, period);

  static DateTime _startOfPeriod(DateTime current, StatsPeriod period) {
    final dayStart = DateTime(
      current.year,
      current.month,
      dayStartValue(current),
    );
    switch (period) {
      case StatsPeriod.day:
        return dayStart;
      case StatsPeriod.week:
        return dayStart.subtract(Duration(days: current.weekday - 1));
      case StatsPeriod.month:
        return DateTime(current.year, current.month, 1);
    }
  }

  static int dayStartValue(DateTime current) => current.day;
}

/// Codifica/decodifica la prioridad de 10 s para Taxistas Favoritos mientras el viaje está `searching`.
abstract final class TaxiyaTripPriorityUtils {
  static const String favoritePrefix = 'fav:';
  static const int favoriteLeadSeconds = 10;

  static String? encodePreferredDrivers(List<String> driverIds) {
    final normalized = driverIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .take(12)
        .toList();
    if (normalized.isEmpty) return null;
    return '$favoritePrefix${normalized.join(',')}';
  }

  static List<String> parsePreferredDrivers(String? cancelReason) {
    if (cancelReason == null || !cancelReason.startsWith(favoritePrefix)) {
      return const <String>[];
    }
    final raw = cancelReason.substring(favoritePrefix.length);
    return raw
        .split(',')
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toList();
  }

  static bool isRealCancelReason(String? cancelReason) {
    return cancelReason != null &&
        cancelReason.trim().isNotEmpty &&
        !cancelReason.startsWith(favoritePrefix);
  }
}

/// Conductor marcado como favorito por un pasajero Premium para recibir sus pedidos +10 s antes.
class FavoriteDriverEntry {
  const FavoriteDriverEntry({
    required this.driverId,
    required this.fullName,
    this.vehicleLabel,
    this.plateNumber,
    this.companyName,
    this.avatarUrl,
    this.addedAt,
  });

  final String driverId;
  final String fullName;
  final String? vehicleLabel;
  final String? plateNumber;
  final String? companyName;
  final String? avatarUrl;
  final DateTime? addedAt;

  factory FavoriteDriverEntry.fromJson(Map<String, dynamic> json) {
    return FavoriteDriverEntry(
      driverId: (json['driver_id'] as String?) ?? '',
      fullName: (json['full_name'] as String?) ?? 'Chofer habilitado',
      vehicleLabel: json['vehicle_label'] as String?,
      plateNumber: json['plate_number'] as String?,
      companyName: json['company_name'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      addedAt: _parseDate(json['added_at']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'driver_id': driverId,
    'full_name': fullName,
    'vehicle_label': vehicleLabel,
    'plate_number': plateNumber,
    'company_name': companyName,
    'avatar_url': avatarUrl,
    'added_at': (addedAt ?? DateTime.now().toUtc()).toIso8601String(),
  };
}

/// Zona o punto con mayor concentración de pedidos en la localidad.
class DriverDemandZoneStat {
  const DriverDemandZoneStat({
    required this.label,
    required this.tripCount,
    required this.shareRatio,
    this.center,
    this.lastTripAt,
  });

  final String label;
  final int tripCount;
  final double shareRatio;
  final GeoPoint? center;
  final DateTime? lastTripAt;
}

/// Franja horaria con mayor cantidad de viajes solicitados.
class DriverHeatHourBucket {
  const DriverHeatHourBucket({
    required this.startHour,
    required this.label,
    required this.tripCount,
  });

  final int startHour;
  final String label;
  final int tripCount;
}

/// Resumen analítico de zonas calientes y horarios pico para Conductores Premium / Diamante / Obsidiana.
class DriverHeatAnalytics {
  const DriverHeatAnalytics({
    required this.totalAnalyzedTrips,
    required this.topZones,
    required this.peakHours,
    required this.generatedAt,
    this.zonesByHour = const <int, List<DriverDemandZoneStat>>{},
  });

  final int totalAnalyzedTrips;
  final List<DriverDemandZoneStat> topZones;
  final List<DriverHeatHourBucket> peakHours;
  final DateTime generatedAt;
  final Map<int, List<DriverDemandZoneStat>> zonesByHour;

  List<DriverDemandZoneStat> zonesForHour(int hour) =>
      zonesByHour[hour] ?? const <DriverDemandZoneStat>[];

  int tripCountForHour(int hour) {
    var total = 0;
    for (final z in zonesForHour(hour)) {
      total += z.tripCount;
    }
    return total;
  }

  factory DriverHeatAnalytics.fromTrips({
    required List<Trip> trips,
    required List<Landmark> landmarks,
    DateTime? now,
  }) {
    final validTrips = trips
        .where((Trip t) => t.status != TripStatus.cancelled)
        .toList();

    final zoneCounts = <String, int>{};
    final zoneCenter = <String, GeoPoint?>{};
    final zoneLatest = <String, DateTime?>{};
    final hourBuckets = <int, int>{0: 0, 4: 0, 8: 0, 12: 0, 16: 0, 20: 0};
    final hourlyZoneCounts = <int, Map<String, int>>{};
    final hourlyZoneCenter = <int, Map<String, GeoPoint?>>{};
    final hourlyTotals = <int, int>{};

    for (final trip in validTrips) {
      var label = 'Zona céntrica';
      GeoPoint? center = trip.originPoint;

      if (trip.originPoint != null && landmarks.isNotEmpty) {
        Landmark? nearest;
        var minDist = double.infinity;
        for (final lm in landmarks) {
          final lmLoc = lm.location;
          if (lmLoc == null) continue;
          final dist = haversineDistanceMeters(
            trip.originPoint!.lat,
            trip.originPoint!.lng,
            lmLoc.lat,
            lmLoc.lng,
          );
          if (dist < minDist) {
            minDist = dist;
            nearest = lm;
          }
        }
        if (nearest != null && minDist <= 1400) {
          label = nearest.name;
          center = nearest.location;
        }
      }

      if (label == 'Zona céntrica' &&
          trip.originAddress != null &&
          trip.originAddress!.trim().isNotEmpty) {
        final rawAddress = trip.originAddress!.trim();
        final commaIdx = rawAddress.indexOf(',');
        label = commaIdx > 2
            ? rawAddress.substring(0, commaIdx).trim()
            : rawAddress;
      }

      zoneCounts[label] = (zoneCounts[label] ?? 0) + 1;
      zoneCenter[label] ??= center;
      final tripTs = (trip.createdAt ?? trip.acceptedAt)?.toLocal();
      if (tripTs != null) {
        final currentLatest = zoneLatest[label];
        if (currentLatest == null || tripTs.isAfter(currentLatest)) {
          zoneLatest[label] = tripTs;
        }
        final bucketHour = (tripTs.hour ~/ 4) * 4;
        hourBuckets[bucketHour] = (hourBuckets[bucketHour] ?? 0) + 1;

        final h = tripTs.hour;
        hourlyTotals[h] = (hourlyTotals[h] ?? 0) + 1;
        final hCounts = hourlyZoneCounts.putIfAbsent(h, () => <String, int>{});
        final hCenters = hourlyZoneCenter.putIfAbsent(
          h,
          () => <String, GeoPoint?>{},
        );
        hCounts[label] = (hCounts[label] ?? 0) + 1;
        hCenters[label] ??= center;
      }
    }

    final totalCount = validTrips.isEmpty ? 1 : validTrips.length;
    final sortedZones = zoneCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final topZones = sortedZones.take(8).map((entry) {
      return DriverDemandZoneStat(
        label: entry.key,
        tripCount: entry.value,
        shareRatio: (entry.value / totalCount).clamp(0.0, 1.0),
        center: zoneCenter[entry.key],
        lastTripAt: zoneLatest[entry.key],
      );
    }).toList();

    final zonesByHour = <int, List<DriverDemandZoneStat>>{};
    for (final entry in hourlyZoneCounts.entries) {
      final h = entry.key;
      final hTotal = (hourlyTotals[h] ?? 1).clamp(1, 999999);
      final sortedHour = entry.value.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      zonesByHour[h] = sortedHour.take(10).map((e) {
        return DriverDemandZoneStat(
          label: e.key,
          tripCount: e.value,
          shareRatio: (e.value / hTotal).clamp(0.0, 1.0),
          center: hourlyZoneCenter[h]?[e.key],
        );
      }).toList();
    }

    const slotLabels = <int, String>{
      0: '00:00 a 04:00',
      4: '04:00 a 08:00',
      8: '08:00 a 12:00',
      12: '12:00 a 16:00',
      16: '16:00 a 20:00',
      20: '20:00 a 00:00',
    };

    final peakHours = hourBuckets.entries.map((entry) {
      return DriverHeatHourBucket(
        startHour: entry.key,
        label: slotLabels[entry.key] ?? '${entry.key}:00',
        tripCount: entry.value,
      );
    }).toList()..sort((a, b) => b.tripCount.compareTo(a.tripCount));

    return DriverHeatAnalytics(
      totalAnalyzedTrips: validTrips.length,
      topZones: topZones,
      peakHours: peakHours,
      generatedAt: now ?? DateTime.now(),
      zonesByHour: zonesByHour,
    );
  }
}
