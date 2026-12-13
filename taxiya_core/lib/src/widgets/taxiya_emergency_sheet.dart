import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/taxiya_models.dart';
import '../repositories/taxiya_repository.dart';
import '../services/hive_cache_service.dart';
import '../theme/taxiya_theme.dart';
import '../utils/postgis_utils.dart';
import '../utils/taxiya_external_launcher.dart';

/// Hoja de asistencia ante emergencias en viaje con respaldo offline (`tel:911` y `sms:?body=...`).
Future<void> showTaxiyaEmergencySheet({
  required BuildContext context,
  required TaxiyaRepository repository,
  required HiveCacheService cache,
  required Trip trip,
  required TaxiyaRole role,
  required String userName,
  String? counterpartName,
  String? plateNumber,
  GeoPoint? fallbackPoint,
  Future<GeoPoint?> Function()? resolveLiveGps,
  Future<bool> Function(Uri uri)? urlLauncherOverride,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return _TaxiyaEmergencySheetBody(
        repository: repository,
        cache: cache,
        trip: trip,
        role: role,
        userName: userName,
        counterpartName: counterpartName,
        plateNumber: plateNumber,
        fallbackPoint: fallbackPoint,
        resolveLiveGps: resolveLiveGps,
        urlLauncherOverride: urlLauncherOverride,
      );
    },
  );
}

class _TaxiyaEmergencySheetBody extends StatefulWidget {
  const _TaxiyaEmergencySheetBody({
    required this.repository,
    required this.cache,
    required this.trip,
    required this.role,
    required this.userName,
    this.counterpartName,
    this.plateNumber,
    this.fallbackPoint,
    this.resolveLiveGps,
    this.urlLauncherOverride,
  });

  final TaxiyaRepository repository;
  final HiveCacheService cache;
  final Trip trip;
  final TaxiyaRole role;
  final String userName;
  final String? counterpartName;
  final String? plateNumber;
  final GeoPoint? fallbackPoint;
  final Future<GeoPoint?> Function()? resolveLiveGps;
  final Future<bool> Function(Uri uri)? urlLauncherOverride;

  @override
  State<_TaxiyaEmergencySheetBody> createState() =>
      _TaxiyaEmergencySheetBodyState();
}

class _TaxiyaEmergencySheetBodyState extends State<_TaxiyaEmergencySheetBody> {
  GeoPoint? _bestPoint;
  bool _sendingOnline = false;
  bool _sentOnlineOk = false;
  bool _onlineFailed = false;

  @override
  void initState() {
    super.initState();
    _bestPoint =
        widget.fallbackPoint ??
        widget.cache.loadLastKnownGps() ??
        widget.cache.loadPendingGps() ??
        widget.trip.originPoint;

    if (widget.resolveLiveGps != null) {
      unawaited(_refreshLivePoint());
    }
  }

  Future<void> _refreshLivePoint() async {
    try {
      final live = await widget.resolveLiveGps!().timeout(
        const Duration(seconds: 3),
      );
      if (live != null) {
        await widget.cache.saveLastKnownGps(live);
        if (mounted) {
          setState(() => _bestPoint = live);
        }
      }
    } catch (_) {
      // Mantiene las últimas coordenadas persistidas en Hive sin demorar al usuario.
    }
  }

  String _cleanText(String? raw, String fallback) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return fallback;
    return trimmed;
  }

  String _buildCoordsSummary() {
    final p = _bestPoint;
    if (p == null) return 'Sin coordenadas GPS disponibles';
    return '${p.lat.toStringAsFixed(5)}, ${p.lng.toStringAsFixed(5)} https://maps.google.com/?q=${p.lat},${p.lng}';
  }

  String buildEmergencySmsBody() {
    final actorRoleLabel =
        widget.role == TaxiyaRole.driver ? 'Chofer' : 'Pasajero';
    final counterpartLabel =
        widget.role == TaxiyaRole.driver ? 'Pasajero' : 'Chofer';
    final me = _cleanText(widget.userName, actorRoleLabel);
    final counterpart = _cleanText(widget.counterpartName, 'Sin asignar');
    final plate = _cleanText(widget.plateNumber, 'N/D');
    final coords = _buildCoordsSummary();

    return 'EMERGENCIA TaxiYa ($actorRoleLabel: $me). '
        '$counterpartLabel: $counterpart. Patente: $plate. '
        'Ultima ubicacion GPS: $coords';
  }

  Future<void> _sendOnlineAlert() async {
    if (_sendingOnline) return;
    setState(() {
      _sendingOnline = true;
      _onlineFailed = false;
    });

    final userId = widget.role == TaxiyaRole.driver
        ? (widget.trip.driverId ?? widget.userName)
        : widget.trip.passengerId;
    final category = widget.role == TaxiyaRole.driver
        ? 'Emergencia del chofer'
        : 'Emergencia en viaje';
    final smsText = buildEmergencySmsBody();

    try {
      await widget.repository
          .createSupportTicket(
            userId: userId,
            tripId: widget.trip.id,
            localityId: widget.trip.localityId,
            category: category,
            description: smsText,
            isEmergency: true,
          )
          .timeout(const Duration(seconds: 6));

      if (mounted) {
        setState(() {
          _sendingOnline = false;
          _sentOnlineOk = true;
          _onlineFailed = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _sendingOnline = false;
          _onlineFailed = true;
        });
      }
    }
  }

  Future<void> _launchEmergencyCall() async {
    final uri = Uri(scheme: 'tel', path: '911');
    if (widget.urlLauncherOverride != null) {
      await widget.urlLauncherOverride!(uri);
      return;
    }
    try {
      final ok = await TaxiyaExternalLauncher.openEmergencyCall();
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos abrir el marcador telefónico para 911.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Marcá manualmente al 911.')),
        );
      }
    }
  }

  Future<void> _launchEmergencySms() async {
    final body = buildEmergencySmsBody();
    final uri = TaxiyaExternalLauncher.buildEmergencySmsUri(body: body);
    if (widget.urlLauncherOverride != null) {
      await widget.urlLauncherOverride!(uri);
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos abrir la app de SMS del teléfono.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos abrir la app de SMS del teléfono.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final theme = Theme.of(context);
    final coords = _buildCoordsSummary();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.error.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.warning_rounded,
                    color: colors.error,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Asistencia de emergencia',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Avisá al centro operativo o usá 911 y SMS si no tenés señal.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Última ubicación guardada:',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    coords,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (_sentOnlineOk) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Alerta registrada en TaxiYa. Si necesitás ayuda inmediata, llamá al 911 abajo.',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colors.success,
                  ),
                ),
              ),
            ],
            if (_onlineFailed) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.warning.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.warning),
                ),
                child: Text(
                  'Sin conexión o tiempo agotado para avisar por internet. Usá Llamar al 911 o Enviar SMS con ubicación ahora.',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: colors.warning,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: Colors.white,
                ),
                onPressed: _sendingOnline || _sentOnlineOk
                    ? null
                    : _sendOnlineAlert,
                icon: _sendingOnline
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.campaign_rounded),
                label: Text(
                  _sentOnlineOk
                      ? 'Alerta enviada al centro TaxiYa'
                      : 'Enviar alerta al centro TaxiYa',
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.error,
                        side: BorderSide(color: colors.error, width: 1.5),
                      ),
                      onPressed: _launchEmergencyCall,
                      icon: const Icon(Icons.call_rounded, size: 18),
                      label: const Text('Llamar al 911'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _launchEmergencySms,
                      icon: const Icon(Icons.sms_outlined, size: 18),
                      label: const Text('Enviar SMS'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }
}
