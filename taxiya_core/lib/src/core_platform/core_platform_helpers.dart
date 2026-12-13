import '../models/taxiya_models.dart';
import '../utils/taxiya_external_launcher.dart';

/// Identificadores oficiales de las aplicaciones de TaxiYa en el esquema `core`.
abstract final class CoreAppIds {
  static const String pasajeros = 'taxiya_pasajeros';
  static const String conductores = 'taxiya_conductores';
}

/// Configuración inmutable de una aplicación móvil de TaxiYa conectada a `core`.
class CoreAppConfig {
  const CoreAppConfig({
    required this.appId,
    required this.androidPackageName,
    required this.displayName,
    required this.role,
  });

  final String appId;
  final String androidPackageName;
  final String displayName;
  final TaxiyaRole role;

  Uri get googlePlayUri => Uri.parse(
    'https://play.google.com/store/apps/details?id=$androidPackageName',
  );

  static const CoreAppConfig pasajeros = CoreAppConfig(
    appId: CoreAppIds.pasajeros,
    androidPackageName: 'ar.com.taxiya.pasajeros',
    displayName: 'TaxiYa Pasajeros',
    role: TaxiyaRole.passenger,
  );

  static const CoreAppConfig conductores = CoreAppConfig(
    appId: CoreAppIds.conductores,
    androidPackageName: 'ar.com.taxiya.conductores',
    displayName: 'TaxiYa Conductores',
    role: TaxiyaRole.driver,
  );

  static CoreAppConfig forRole(TaxiyaRole role) {
    return role == TaxiyaRole.driver ? conductores : pasajeros;
  }
}

/// Normaliza localidades de TaxiYa hacia slugs válidos para el esquema `core`.
///
/// En TaxiYa, `taxiya.profiles.locality_id` guarda un UUID de `taxiya.localities`,
/// pero `core.record_activity` y `core.get_active_banner` requieren un slug de
/// texto (`belen`, `andalgala`) o `null`. Nunca se envía un UUID crudo a `core`.
abstract final class CoreLocalityNormalizer {
  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static const String _accented =
      'áàâäãåéèêëíìîïóòôöõúùûüñçýÿÁÀÂÄÃÅÉÈÊËÍÌÎÏÓÒÔÖÕÚÙÛÜÑÇÝŸ';
  static const String _plain =
      'aaaaaaeeeeiiiiooooouuuuncyyAAAAAAEEEEIIIIOOOOOUUUUNCYY';

  static bool isUuid(String value) => _uuidPattern.hasMatch(value.trim());

  /// Normaliza texto humano a slug (`'Andalgalá'` -> `'andalgala'`,
  /// `'Belén'` -> `'belen'`, `'Santa María'` -> `'santa_maria'`).
  ///
  /// Devuelve `null` si el valor es nulo, vacío o un UUID crudo.
  static String? normalizeSlug(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || isUuid(trimmed)) return null;

    final buffer = StringBuffer();
    for (final rune in trimmed.runes) {
      // Quita marcas diacríticas combinantes Unicode (NFD).
      if (rune >= 0x0300 && rune <= 0x036F) continue;
      final ch = String.fromCharCode(rune);
      final idx = _accented.indexOf(ch);
      buffer.write(idx >= 0 ? _plain[idx] : ch);
    }

    final normalized = buffer
        .toString()
        .toLowerCase()
        .replaceAll(RegExp(r'[\s\-]+'), '_')
        .replaceAll(RegExp(r'[^a-z0-9_]'), '')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');

    return normalized.isEmpty ? null : normalized;
  }

  /// Resuelve un UUID o nombre de localidad usando el catálogo cargado de
  /// `taxiya.localities`. Si recibe un UUID todavía no resuelto, retorna `null`.
  static String? resolveLocalitySlug({
    String? localityIdOrName,
    Iterable<Locality> localities = const <Locality>[],
  }) {
    final trimmed = localityIdOrName?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;

    for (final locality in localities) {
      if (locality.id.trim().toLowerCase() == trimmed.toLowerCase()) {
        return normalizeSlug(locality.name);
      }
    }

    if (isUuid(trimmed)) {
      return null;
    }

    return normalizeSlug(trimmed);
  }
}

/// Utilidades puras de comparación semántica `major.minor.patch`.
abstract final class CoreSemverHelper {
  static const String fallbackVersion = '1.0.0';

  /// Extrae `major.minor.patch` de cadenas como `'1.2.3+15'` o `'2.0.1-beta'`.
  static String extractSemanticVersion(String? rawVersion) {
    if (rawVersion == null) return fallbackVersion;
    final trimmed = rawVersion.trim();
    if (trimmed.isEmpty) return fallbackVersion;
    final clean = trimmed.split('+').first.split('-').first.trim();
    final parts = parseParts(clean);
    if (parts == null) return fallbackVersion;
    return '${parts[0]}.${parts[1]}.${parts[2]}';
  }

  static List<int>? parseParts(String? rawVersion) {
    if (rawVersion == null) return null;
    final clean = rawVersion.trim().split('+').first.split('-').first.trim();
    if (clean.isEmpty) return null;
    final segments = clean.split('.');
    if (segments.isEmpty || segments.length > 4) return null;

    final parsed = <int>[];
    for (final segment in segments) {
      final value = int.tryParse(segment.trim());
      if (value == null || value < 0) return null;
      parsed.add(value);
    }
    while (parsed.length < 3) {
      parsed.add(0);
    }
    return parsed;
  }

  /// Compara dos versiones semánticas (`< 0` si `a < b`, `0` si son iguales, `> 0` si `a > b`).
  static int compareSemver(String a, String b) {
    final partsA = parseParts(a) ?? const <int>[1, 0, 0];
    final partsB = parseParts(b) ?? const <int>[1, 0, 0];
    for (var i = 0; i < 3; i++) {
      if (partsA[i] != partsB[i]) {
        return partsA[i].compareTo(partsB[i]);
      }
    }
    return 0;
  }

  /// Devuelve `true` solo si [installedVersion] es estrictamente menor que [minVersion].
  static bool isUpdateRequired({
    required String installedVersion,
    required String? minVersion,
  }) {
    final installedParts = parseParts(installedVersion);
    final minimumParts = parseParts(minVersion);
    if (installedParts == null || minimumParts == null) return false;
    for (var i = 0; i < 3; i++) {
      if (installedParts[i] != minimumParts[i]) {
        return installedParts[i] < minimumParts[i];
      }
    }
    return false;
  }
}

/// Regla operativa de seguridad para nunca interrumpir un viaje en curso.
abstract final class CoreTripSafetyHelper {
  /// Devuelve `true` cuando el pasajero o el chofer tienen un viaje asignado o
  /// en curso (`accepted`, `arriving`, `in_door`, `in_progress`, `waiting`,
  /// `waiting_return`) y el gate de mantenimiento o actualización debe diferirse.
  static bool shouldDeferGateForTrip(Trip? trip) {
    if (trip == null) return false;
    return trip.status == TripStatus.accepted ||
        trip.status == TripStatus.arriving ||
        trip.status == TripStatus.inDoor ||
        trip.status == TripStatus.inProgress ||
        trip.status == TripStatus.waiting ||
        trip.status == TripStatus.waitingReturn;
  }
}

/// Destinos internos reconocidos para campañas con `action_type = 'deep_link'`.
enum CoreDeepLinkTarget { plans, settings, help }

/// Resolución segura de destinos para anuncios de `core.get_active_banner`.
abstract final class CoreAdActionResolver {
  static const String typeWhatsApp = 'whatsapp';
  static const String typeUrl = 'url';
  static const String typeDeepLink = 'deep_link';
  static const String typeNone = 'none';

  static final RegExp _controlChars = RegExp(r'[\u0000-\u001F\u007F]');

  static String normalizeActionType(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case typeWhatsApp:
        return typeWhatsApp;
      case typeUrl:
      case 'web':
        return typeUrl;
      case typeDeepLink:
        return typeDeepLink;
      case typeNone:
      case null:
      case '':
      default:
        return typeNone;
    }
  }

  static bool isSafeImageUrl(String? rawUrl) {
    final trimmed = rawUrl?.trim() ?? '';
    if (trimmed.isEmpty || _controlChars.hasMatch(trimmed)) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.trim().isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'https' || scheme == 'http';
  }

  static Uri? parseSafeWebUri(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty || _controlChars.hasMatch(trimmed)) return null;

    final hasScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*:').hasMatch(trimmed);
    final candidate = hasScheme ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.trim().isEmpty) return null;

    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') return null;
    return uri;
  }

  /// Resuelve el `Uri` externo para acciones `whatsapp` o `url`.
  /// Normaliza teléfonos, enlaces `wa.me/...` sin esquema y URLs web seguras.
  static Uri? resolveExternalUri({
    required String actionType,
    required String actionValue,
    String? campaignTitle,
  }) {
    final type = normalizeActionType(actionType);
    final value = actionValue.trim();
    if (value.isEmpty || _controlChars.hasMatch(value)) return null;

    if (type == typeWhatsApp) {
      final lower = value.toLowerCase();
      if (lower.startsWith('https://') || lower.startsWith('http://')) {
        return parseSafeWebUri(value);
      }
      if (lower.startsWith('wa.me/') || lower.startsWith('api.whatsapp.com/')) {
        return parseSafeWebUri('https://$value');
      }
      if (lower.startsWith('whatsapp://')) {
        if (RegExp(r'\s').hasMatch(value)) return null;
        return Uri.tryParse(value);
      }

      final digits = TaxiyaExternalLauncher.sanitizeWhatsAppDigits(value);
      if (digits.length < 8 || digits.length > 15) return null;
      final title = campaignTitle?.trim() ?? '';
      return TaxiyaExternalLauncher.buildWhatsAppUri(
        phoneDigits: digits,
        message: title.isNotEmpty
            ? 'Hola, vi el aviso "$title" en TaxiYa y quería consultar.'
            : 'Hola, vi tu aviso en TaxiYa y quería consultar.',
      );
    }

    if (type == typeUrl) {
      return parseSafeWebUri(value);
    }

    return null;
  }

  /// Resuelve una ruta interna de TaxiYa para `action_type == 'deep_link'`.
  static CoreDeepLinkTarget? resolveDeepLink(String actionValue) {
    final trimmed = actionValue.trim().toLowerCase();
    if (trimmed.isEmpty) return null;

    var route = trimmed;
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null &&
        (parsed.scheme == 'taxiya' ||
            parsed.scheme == 'taxiyapasajeros' ||
            parsed.scheme == 'taxiyaconductores')) {
      route = parsed.host.isNotEmpty
          ? parsed.host
          : parsed.path.replaceFirst(RegExp(r'^/+'), '');
    } else {
      route = route.replaceFirst(RegExp(r'^/+'), '');
    }

    switch (route) {
      case 'plans':
      case 'planes':
      case 'premium':
      case 'no_ads':
      case 'suscripcion':
      case 'suscripciones':
      case 'subscription':
      case 'upgrade':
        return CoreDeepLinkTarget.plans;
      case 'settings':
      case 'configuracion':
      case 'ajustes':
      case 'perfil':
        return CoreDeepLinkTarget.settings;
      case 'help':
      case 'ayuda':
      case 'soporte':
      case 'support':
      case 'guia':
        return CoreDeepLinkTarget.help;
      default:
        return null;
    }
  }

  static bool hasExecutableAction({
    required String actionType,
    required String actionValue,
  }) {
    final type = normalizeActionType(actionType);
    if (type == typeNone) return false;
    if (type == typeDeepLink) {
      return resolveDeepLink(actionValue) != null ||
          parseSafeWebUri(actionValue) != null;
    }
    return resolveExternalUri(actionType: type, actionValue: actionValue) !=
        null;
  }
}
