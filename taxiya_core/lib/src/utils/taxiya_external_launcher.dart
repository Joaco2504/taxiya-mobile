import 'package:url_launcher/url_launcher.dart';

import '../config/taxiya_env.dart';
import 'postgis_utils.dart';

/// Utilidades compartidas para abrir llamadas telefónicas y mensajes pre-cargados en WhatsApp.
abstract final class TaxiyaExternalLauncher {
  /// Limpia un número argentino para formato internacional `wa.me` (`549...`).
  static String sanitizeWhatsAppDigits(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    if (digits.startsWith('549')) return digits;
    if (digits.startsWith('54')) return '549${digits.substring(2)}';
    if (digits.startsWith('0')) return '549${digits.substring(1)}';
    return '549$digits';
  }

  static Future<bool> openPhoneDialer(String? phone) async {
    final raw = phone?.trim() ?? '';
    if (raw.isEmpty) return false;
    final clean = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return false;
    final uri = Uri(scheme: 'tel', path: clean);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Abre el marcador telefónico listo para llamar a emergencias (`tel:911`).
  static Future<bool> openEmergencyCall([String number = '911']) async {
    final clean = number.replaceAll(RegExp(r'[^0-9+]'), '');
    final target = clean.isEmpty ? '911' : clean;
    final uri = Uri(scheme: 'tel', path: target);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Construye un URI `sms:?body=...` con la ubicación GPS y datos del viaje para respaldo sin internet.
  static Uri buildEmergencySmsUri({required String body}) {
    return Uri(
      scheme: 'sms',
      queryParameters: <String, String>{'body': body},
    );
  }

  /// Abre la app de SMS predeterminada del dispositivo con el mensaje de emergencia precargado.
  static Future<bool> openEmergencySms({required String body}) async {
    final uri = buildEmergencySmsUri(body: body);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Uri buildWhatsAppUri({String? phoneDigits, required String message}) {
    final normalized = phoneDigits != null && phoneDigits.trim().isNotEmpty
        ? sanitizeWhatsAppDigits(phoneDigits)
        : '';
    final path = normalized.isNotEmpty ? '/$normalized' : '/';
    return Uri(
      scheme: 'https',
      host: 'wa.me',
      path: path,
      queryParameters: <String, String>{'text': message},
    );
  }

  static Future<bool> openWhatsAppMessage({
    String? phoneDigits,
    required String message,
  }) async {
    final uri = buildWhatsAppUri(phoneDigits: phoneDigits, message: message);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> openWhatsAppSupport({
    required String userId,
    required String roleLabel,
    required String localityName,
  }) async {
    final message =
        'Hola TaxiYa Soporte. Necesito ayuda con mi cuenta.\n'
        'ID de usuario: $userId\n'
        'Rol: $roleLabel\n'
        'Localidad: $localityName';
    final uri = buildWhatsAppUri(
      phoneDigits: TaxiyaEnv.supportWhatsAppNumber,
      message: message,
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> shareTripOnWhatsApp({
    required String originAddress,
    String? destinationAddress,
    String? driverName,
    String? vehicleSummary,
    String? plateLabel,
    String? permitLabel,
  }) async {
    final lines = <String>[
      'Comparto mi viaje en TaxiYa:',
      'Salida: $originAddress',
      if (destinationAddress != null && destinationAddress.trim().isNotEmpty)
        'Destino: ${destinationAddress.trim()}',
      if (driverName != null && driverName.trim().isNotEmpty)
        'Chofer: ${driverName.trim()}',
      if (vehicleSummary != null && vehicleSummary.trim().isNotEmpty)
        'Vehículo: ${vehicleSummary.trim()}',
      if (plateLabel != null && plateLabel.trim().isNotEmpty)
        'Patente: ${plateLabel.trim()}',
      if (permitLabel != null && permitLabel.trim().isNotEmpty)
        'Habilitación: ${permitLabel.trim()}',
    ];
    final uri = buildWhatsAppUri(message: lines.join('\n'));
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Abre el enlace objetivo de un banner local (WhatsApp directo o sitio web externo).
  static Future<bool> openAdBannerTarget({
    required String actionType,
    required String actionTarget,
    String? businessName,
  }) async {
    final target = actionTarget.trim();
    if (target.isEmpty) return false;

    if (actionType.toLowerCase() == 'whatsapp') {
      final lower = target.toLowerCase();
      if (lower.startsWith('http://') || lower.startsWith('https://')) {
        final uri = Uri.tryParse(target);
        if (uri != null) {
          return launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      }
      final uri = buildWhatsAppUri(
        phoneDigits: target,
        message: businessName != null && businessName.trim().isNotEmpty
            ? 'Hola ${businessName.trim()}, vi su aviso en TaxiYa y quería consultar.'
            : 'Hola, vi su aviso en TaxiYa y quería consultar.',
      );
      return launchUrl(uri, mode: LaunchMode.externalApplication);
    }

    final normalized =
        target.startsWith('http://') || target.startsWith('https://')
        ? target
        : 'https://$target';
    final uri = Uri.tryParse(normalized);
    if (uri == null) return false;
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Construye un enlace estándar compatible con Google Maps, Waze u otras apps de navegación.
  static Uri buildExternalNavigationUri({
    required GeoPoint target,
    String? label,
  }) {
    return Uri.https('www.google.com', '/maps/dir/', <String, String>{
      'api': '1',
      'destination': '${target.lat},${target.lng}',
      'travelmode': 'driving',
    });
  }

  /// Abre la app de navegación externa instalada en el teléfono hacia [target].
  static Future<bool> openExternalNavigation({
    required GeoPoint target,
    String? label,
  }) async {
    final uri = buildExternalNavigationUri(target: target, label: label);
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
