import 'package:flutter/material.dart';
import 'package:taxiya_core/taxiya_core.dart';

/// Semáforo preventivo de vencimientos de habilitación, carnet, seguro y RTV.
class DriverDocumentExpiryBanner extends StatelessWidget {
  const DriverDocumentExpiryBanner({
    super.key,
    required this.details,
    this.onUpdateDocs,
    @visibleForTesting this.nowOverride,
  });

  final DriverDetails details;
  final VoidCallback? onUpdateDocs;

  @visibleForTesting
  final DateTime? nowOverride;

  Color _colorForSeverity(
    BuildContext context,
    DocumentExpirySeverity severity,
  ) {
    final colors = context.taxiyaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    switch (severity) {
      case DocumentExpirySeverity.expired:
        return colors.error;
      case DocumentExpirySeverity.urgent15:
        return colors.warning;
      case DocumentExpirySeverity.warning30:
        return isDark ? TaxiyaColors.darkPrimary : const Color(0xFFB45309);
      case DocumentExpirySeverity.ok:
        return colors.success;
    }
  }

  IconData _iconForSeverity(DocumentExpirySeverity severity) {
    switch (severity) {
      case DocumentExpirySeverity.expired:
        return Icons.gpp_bad_rounded;
      case DocumentExpirySeverity.urgent15:
        return Icons.warning_amber_rounded;
      case DocumentExpirySeverity.warning30:
        return Icons.schedule_rounded;
      case DocumentExpirySeverity.ok:
        return Icons.verified_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = DriverDocumentExpiryEvaluator.evaluate(details, nowOverride);
    if (!report.hasAlerts) return const SizedBox.shrink();

    final highest = report.highestSeverity;
    final accent = _colorForSeverity(context, highest);
    final scheme = Theme.of(context).colorScheme;

    final String title;
    if (report.isOperationBlockedByExpiredPermit) {
      title =
          'Habilitación municipal vencida · Actualizala para volver a recibir pedidos';
    } else if (highest == DocumentExpirySeverity.expired) {
      title = 'Tenés documentación vencida';
    } else if (highest == DocumentExpirySeverity.urgent15) {
      title = 'Documentación por vencer en menos de 15 días';
    } else {
      title = 'Vencimientos próximos (30 días o menos)';
    }

    return Material(
      color: scheme.surface.withValues(alpha: 0.96),
      borderRadius: BorderRadius.circular(12),
      elevation: 2,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.11),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(_iconForSeverity(highest), color: accent, size: 21),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
                if (onUpdateDocs != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: onUpdateDocs,
                    child: const Text('Actualizar'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            ...report.alerts.map((DriverDocumentExpiryAlert alert) {
              final itemColor = _colorForSeverity(context, alert.severity);
              return Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: itemColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '${alert.type.labelAr}: ${alert.summaryAr} (${TaxiyaDateUtils.formatDateAr(alert.expiryDate)})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
