import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:taxiya_core/taxiya_core.dart';

/// Formateador puro de locución en español argentino para pedidos entrantes.
abstract final class DriverTtsFormatter {
  static String buildIncomingTripAnnouncement(Trip trip) {
    final parts = <String>[];
    final origin = trip.originAddress?.trim();
    if (origin != null && origin.isNotEmpty) {
      parts.add('Nuevo viaje desde $origin');
    } else {
      parts.add('Nuevo pedido de taxi cercano');
    }

    final dest = trip.destAddress?.trim();
    if (dest != null && dest.isNotEmpty) {
      parts.add('hacia $dest');
    }

    if (trip.isRoundTrip) {
      final mins = trip.waitMinutes ?? 10;
      parts.add('ida y vuelta con $mins minutos de espera');
    }

    for (final need in trip.parsedTripNeeds) {
      switch (need) {
        case TripNeed.largeLuggage:
          parts.add('con equipaje grande');
        case TripNeed.wheelchair:
          parts.add('con silla de ruedas');
        case TripNeed.pet:
          parts.add('con mascota');
      }
    }

    if (trip.hasThirdPartyRider) {
      parts.add('viaja ${trip.riderName!.trim()}');
    }

    return parts.join(', ');
  }
}

/// Envoltorio seguro de `flutter_tts` en español argentino para `TaxiYa Conductores`.
class DriverTtsService {
  FlutterTts? _tts;
  bool _initialized = false;

  Future<void> _ensureReady() async {
    if (_initialized) return;
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    try {
      final engine = _tts ?? FlutterTts();
      _tts = engine;
      final esArOk = await engine.setLanguage('es-AR');
      if (esArOk != 1 && esArOk != true) {
        await engine.setLanguage('es-ES');
      }
      await engine.setSpeechRate(0.48);
      await engine.setPitch(1.0);
      await engine.setVolume(1.0);
      _initialized = true;
    } catch (_) {
      // Silencio seguro si el dispositivo no posee motor TTS activo.
    }
  }

  Future<void> speak(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    await _ensureReady();
    final engine = _tts;
    if (engine == null || !_initialized) return;
    try {
      await engine.stop();
      await engine.speak(clean);
    } catch (_) {}
  }

  Future<void> stop() async {
    final engine = _tts;
    if (engine == null) return;
    try {
      await engine.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    _tts = null;
    _initialized = false;
  }
}
