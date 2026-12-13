import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:taxiya_core/taxiya_core.dart';

/// Calcula el padding de cámara de Mapbox para encuadrar origen/destino por
/// encima de la tarjeta inferior y de los botones flotantes del mapa.
MbxEdgeInsets computeDriverMapCameraPadding({
  required bool hasActiveTrip,
  required bool hasIncomingOrder,
  required double screenHeight,
}) {
  if (hasIncomingOrder) {
    return MbxEdgeInsets(
      top: 112.0,
      left: 52.0,
      bottom: (screenHeight * 0.48).clamp(320.0, 440.0),
      right: 52.0,
    );
  }
  if (hasActiveTrip) {
    return MbxEdgeInsets(
      top: 124.0,
      left: 52.0,
      bottom: (screenHeight * 0.44).clamp(300.0, 420.0),
      right: 52.0,
    );
  }
  return MbxEdgeInsets(top: 90.0, left: 48.0, bottom: 240.0, right: 48.0);
}

/// Dibuja pines personalizados en memoria (ícono + etiqueta + punta inferior)
/// para mostrar `Taxi`, `Subida` y `Destino` sobre el mapa Mapbox.
class DriverMapPinRenderer {
  DriverMapPinRenderer();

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
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    final iconPainter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: 26,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: foreground,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    const horizPad = 16.0;
    const iconGap = 8.0;
    const pillHeight = 46.0;
    const pointerHeight = 14.0;
    const shadowMargin = 6.0;

    final pillWidth =
        horizPad * 2 + iconPainter.width + iconGap + textPainter.width;
    final totalWidth = pillWidth + shadowMargin * 2;
    final totalHeight = pillHeight + pointerHeight + shadowMargin * 2;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(shadowMargin, shadowMargin, pillWidth, pillHeight),
      const Radius.circular(23),
    );

    final centerX = shadowMargin + pillWidth / 2;
    final tipY = shadowMargin + pillHeight + pointerHeight;
    final pointerPath = Path()
      ..moveTo(centerX - 10, shadowMargin + pillHeight - 2)
      ..lineTo(centerX, tipY)
      ..lineTo(centerX + 10, shadowMargin + pillHeight - 2)
      ..close();

    // Sombra sutil y borde blanco de alto contraste.
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.28)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawRRect(pillRect.shift(const Offset(0, 2)), shadowPaint);
    canvas.drawPath(pointerPath.shift(const Offset(0, 2)), shadowPaint);

    final strokePaint = Paint()..color = Colors.white;
    canvas.drawRRect(pillRect.inflate(2.5), strokePaint);
    canvas.drawPath(
      Path()
        ..moveTo(centerX - 13, shadowMargin + pillHeight - 1)
        ..lineTo(centerX, tipY + 3)
        ..lineTo(centerX + 13, shadowMargin + pillHeight - 1)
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
