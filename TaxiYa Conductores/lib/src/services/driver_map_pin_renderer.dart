import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:taxiya_core/taxiya_core.dart';

/// Calcula el padding de cámara de Mapbox para encuadrar origen/destino o
/// al conductor por encima de la tarjeta inferior y por debajo de cápsulas superiores.
MbxEdgeInsets computeDriverMapCameraPadding({
  required bool hasActiveTrip,
  required bool hasIncomingOrder,
  required double screenHeight,
  bool isTripSheetMinimized = false,
  bool hasFloatingTaximeter = false,
}) {
  final extraTop = hasFloatingTaximeter ? 104.0 : 0.0;
  if (hasIncomingOrder) {
    return MbxEdgeInsets(
      top: 112.0 + extraTop,
      left: 52.0,
      bottom: (screenHeight * 0.48).clamp(320.0, 440.0),
      right: 52.0,
    );
  }
  if (hasActiveTrip) {
    return MbxEdgeInsets(
      top: 124.0 + extraTop,
      left: 52.0,
      bottom: isTripSheetMinimized
          ? 196.0
          : (screenHeight * 0.44).clamp(300.0, 420.0),
      right: 52.0,
    );
  }
  return MbxEdgeInsets(
    top: 90.0 + extraTop,
    left: 48.0,
    bottom: 240.0,
    right: 48.0,
  );
}

/// Dibuja pines personalizados en memoria (ícono + etiqueta + punta inferior)
/// para mostrar `Taxi`, `Subida` y `Destino` sobre el mapa Mapbox.
class DriverMapPinRenderer {
  DriverMapPinRenderer();

  /// Factor de escala de alta densidad (3x) para pantallas Android ~3.0 DPR.
  static const double pinRenderScale = 3.0;

  /// Tamaño visual en Mapbox para el pin del conductor (`Taxi`).
  static const double defaultTaxiIconSize = 1.15;

  /// Tamaño visual en Mapbox para los pines de viaje (`Subida` y `Destino`).
  static const double defaultTripPinIconSize = 1.05;

  final Map<String, Uint8List> _cache = <String, Uint8List>{};

  Future<Uint8List> taxiPin({required bool isOnline}) {
    final key = isOnline ? 'taxi_on' : 'taxi_off';
    return _getOrRender(
      key: key,
      label: 'Taxi',
      background: isOnline
          ? TaxiyaColors.lightSuccess
          : TaxiyaColors.lightPrimary,
      foreground: isOnline ? Colors.white : const Color(0xFF0F172A),
      icon: Icons.local_taxi_rounded,
    );
  }

  Future<Uint8List> pickupPin() {
    return _getOrRender(
      key: 'pickup',
      label: 'Subida',
      background: TaxiyaColors.lightSuccess,
      foreground: Colors.white,
      icon: Icons.person_pin_circle_rounded,
    );
  }

  Future<Uint8List> destinationPin({
    String label = 'Destino',
    bool isReturn = false,
  }) {
    return _getOrRender(
      key: isReturn ? 'return_$label' : 'dest_$label',
      label: label,
      background: isReturn
          ? TaxiyaColors.lightSecondary
          : TaxiyaColors.lightError,
      foreground: Colors.white,
      icon: Icons.flag_rounded,
    );
  }

  Future<Uint8List> _getOrRender({
    required String key,
    required String label,
    required Color background,
    required Color foreground,
    required IconData icon,
  }) async {
    final existing = _cache[key];
    if (existing != null) return existing;

    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: foreground,
          fontSize: 38,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.3,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    final iconPainter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: 42,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: foreground,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    const horizPad = 28.0;
    const iconGap = 14.0;
    const pillHeight = 96.0;
    const pointerHeight = 26.0;
    const shadowMargin = 14.0;

    final pillWidth =
        horizPad * 2 + iconPainter.width + iconGap + textPainter.width;
    final totalWidth = pillWidth + shadowMargin * 2;
    final totalHeight = pillHeight + pointerHeight + shadowMargin * 2;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(shadowMargin, shadowMargin, pillWidth, pillHeight),
      const Radius.circular(48),
    );

    final centerX = shadowMargin + pillWidth / 2;
    final tipY = shadowMargin + pillHeight + pointerHeight;
    final pointerPath = Path()
      ..moveTo(centerX - 18, shadowMargin + pillHeight - 3)
      ..lineTo(centerX, tipY)
      ..lineTo(centerX + 18, shadowMargin + pillHeight - 3)
      ..close();

    // Sombra sutil y borde blanco de alto contraste en 3x.
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.30)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawRRect(pillRect.shift(const Offset(0, 4)), shadowPaint);
    canvas.drawPath(pointerPath.shift(const Offset(0, 4)), shadowPaint);

    final strokePaint = Paint()..color = Colors.white;
    canvas.drawRRect(pillRect.inflate(5.5), strokePaint);
    canvas.drawPath(
      Path()
        ..moveTo(centerX - 24, shadowMargin + pillHeight - 2)
        ..lineTo(centerX, tipY + 6)
        ..lineTo(centerX + 24, shadowMargin + pillHeight - 2)
        ..close(),
      strokePaint,
    );

    final fillPaint = Paint()..color = background;
    canvas.drawRRect(pillRect, fillPaint);
    canvas.drawPath(pointerPath, fillPaint);

    final iconY = shadowMargin + (pillHeight - iconPainter.height) / 2;
    iconPainter.paint(canvas, Offset(shadowMargin + horizPad, iconY));

    final textX = shadowMargin + horizPad + iconPainter.width + iconGap;
    final textY = shadowMargin + (pillHeight - textPainter.height) / 2;
    textPainter.paint(canvas, Offset(textX, textY));

    final picture = recorder.endRecording();
    final image = await picture.toImage(
      totalWidth.ceil(),
      totalHeight.ceil(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();

    final bytes = byteData!.buffer.asUint8List();
    _cache[key] = bytes;
    return bytes;
  }
}
