import 'package:flutter/foundation.dart';

import '../models/taxiya_models.dart';

enum DriverDocumentType {
  municipalPermit('Habilitación municipal', blocksWhenExpired: true),
  driverLicense('Carnet de conducir', blocksWhenExpired: false),
  vehicleInsurance('Seguro del vehículo', blocksWhenExpired: false),
  rtv('Revisión técnica (RTV)', blocksWhenExpired: false);

  const DriverDocumentType(this.labelAr, {required this.blocksWhenExpired});

  final String labelAr;
  final bool blocksWhenExpired;
}

enum DocumentExpirySeverity {
  ok(0),
  warning30(1), // 16..30 días (amarillo)
  urgent15(2), // 0..15 días (naranja)
  expired(3); // < 0 días (rojo)

  const DocumentExpirySeverity(this.rank);

  final int rank;
}

@immutable
class DriverDocumentExpiryAlert {
  const DriverDocumentExpiryAlert({
    required this.type,
    required this.expiryDate,
    required this.daysRemaining,
    required this.severity,
    required this.blocksOperation,
  });

  final DriverDocumentType type;
  final DateTime expiryDate;
  final int daysRemaining;
  final DocumentExpirySeverity severity;
  final bool blocksOperation;

  String get summaryAr {
    if (daysRemaining < 0) {
      final overdue = -daysRemaining;
      return overdue == 1 ? 'Venció ayer' : 'Venció hace $overdue días';
    }
    if (daysRemaining == 0) return 'Vence hoy';
    if (daysRemaining == 1) return 'Vence mañana';
    return 'Vence en $daysRemaining días';
  }
}

@immutable
class DriverDocumentExpiryReport {
  const DriverDocumentExpiryReport({required this.alerts});

  final List<DriverDocumentExpiryAlert> alerts;

  bool get hasAlerts => alerts.isNotEmpty;

  DocumentExpirySeverity get highestSeverity {
    var best = DocumentExpirySeverity.ok;
    for (final alert in alerts) {
      if (alert.severity.rank > best.rank) {
        best = alert.severity;
      }
    }
    return best;
  }

  bool get isOperationBlockedByExpiredPermit =>
      alerts.any((DriverDocumentExpiryAlert a) => a.blocksOperation);
}

/// Evaluador de semáforo preventivo para vencimientos de documentación del chofer.
abstract final class DriverDocumentExpiryEvaluator {
  static DriverDocumentExpiryReport evaluate(
    DriverDetails details, [
    DateTime? now,
  ]) {
    final ref = (now ?? DateTime.now()).toLocal();
    final today = DateTime(ref.year, ref.month, ref.day);
    final entries = <(DriverDocumentType, DateTime?)>[
      (DriverDocumentType.municipalPermit, details.permitExpiryDate),
      (DriverDocumentType.driverLicense, details.licenseExpiryDate),
      (DriverDocumentType.vehicleInsurance, details.insuranceExpiryDate),
      (DriverDocumentType.rtv, details.rtvExpiryDate),
    ];

    final alerts = <DriverDocumentExpiryAlert>[];
    for (final entry in entries) {
      final rawDate = entry.$2?.toLocal();
      if (rawDate == null) continue;
      final expDay = DateTime(rawDate.year, rawDate.month, rawDate.day);
      final diffDays = expDay.difference(today).inDays;

      DocumentExpirySeverity? severity;
      if (diffDays < 0) {
        severity = DocumentExpirySeverity.expired;
      } else if (diffDays <= 15) {
        severity = DocumentExpirySeverity.urgent15;
      } else if (diffDays <= 30) {
        severity = DocumentExpirySeverity.warning30;
      }

      if (severity != null) {
        alerts.add(
          DriverDocumentExpiryAlert(
            type: entry.$1,
            expiryDate: expDay,
            daysRemaining: diffDays,
            severity: severity,
            blocksOperation:
                entry.$1.blocksWhenExpired &&
                severity == DocumentExpirySeverity.expired,
          ),
        );
      }
    }

    alerts.sort((DriverDocumentExpiryAlert a, DriverDocumentExpiryAlert b) {
      final sevCmp = b.severity.rank.compareTo(a.severity.rank);
      if (sevCmp != 0) return sevCmp;
      return a.daysRemaining.compareTo(b.daysRemaining);
    });

    return DriverDocumentExpiryReport(alerts: alerts);
  }
}
