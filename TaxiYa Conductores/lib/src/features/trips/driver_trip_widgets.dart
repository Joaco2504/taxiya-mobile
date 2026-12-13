import 'package:flutter/material.dart';
import 'package:taxiya_core/taxiya_core.dart';

/// Tipo de tramo de ruta mostrado en el mapa del conductor.
enum DriverRouteLegKind { pickup, destination, returnOrigin }

/// Tramo activo entre origen y destino con sus etiquetas legibles.
@immutable
class DriverActiveRouteLeg {
  const DriverActiveRouteLeg({
    required this.kind,
    required this.start,
    required this.target,
    required this.labelAr,
    this.addressLabel,
  });

  final DriverRouteLegKind kind;
  final GeoPoint start;
  final GeoPoint target;
  final String labelAr;
  final String? addressLabel;
}

/// Resuelve el tramo que corresponde trazar según el estado del viaje activo.
DriverActiveRouteLeg? resolveActiveTripRouteLeg(
  Trip trip,
  GeoPoint? driverLocation,
) {
  switch (trip.status) {
    case TripStatus.accepted:
    case TripStatus.arriving:
    case TripStatus.inDoor:
      final pickup = trip.originPoint;
      if (pickup == null) return null;
      return DriverActiveRouteLeg(
        kind: DriverRouteLegKind.pickup,
        start: driverLocation ?? pickup,
        target: pickup,
        labelAr: 'Hacia punto de subida',
        addressLabel: trip.originAddress,
      );
    case TripStatus.inProgress:
      final dest = trip.destPoint;
      if (dest == null) return null;
      return DriverActiveRouteLeg(
        kind: DriverRouteLegKind.destination,
        start: trip.originPoint ?? driverLocation ?? dest,
        target: dest,
        labelAr: 'Hacia destino',
        addressLabel: trip.destAddress,
      );
    case TripStatus.waiting:
    case TripStatus.waitingReturn:
      final origin = trip.originPoint;
      if (origin == null) return null;
      return DriverActiveRouteLeg(
        kind: DriverRouteLegKind.returnOrigin,
        start: trip.destPoint ?? driverLocation ?? origin,
        target: origin,
        labelAr: 'Regreso al origen',
        addressLabel: trip.originAddress,
      );
    default:
      return null;
  }
}

/// Tarjeta gigante de pedido entrante para operar con una mano mientras el chofer está En línea.
class DriverIncomingOrderCard extends StatelessWidget {
  const DriverIncomingOrderCard({
    super.key,
    required this.trip,
    required this.driverLocation,
    required this.prioritySeconds,
    required this.accepting,
    required this.onAccept,
    required this.onDismiss,
  });

  final Trip trip;
  final GeoPoint? driverLocation;
  final int prioritySeconds;
  final bool accepting;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  String? _distanceLabel() {
    if (driverLocation == null || trip.originPoint == null) return null;
    final meters = haversineDistanceMeters(
      driverLocation!.lat,
      driverLocation!.lng,
      trip.originPoint!.lat,
      trip.originPoint!.lng,
    );
    if (meters < 1000) return 'A ${meters.round()} m tuyo';
    return 'A ${(meters / 1000).toStringAsFixed(1)} km tuyo';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;
    final dist = _distanceLabel();

    return Card(
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.primary, width: 2.2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    trip.scheduledFor != null
                        ? 'Reserva programada'
                        : 'Nuevo pedido de taxi',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                if (prioritySeconds > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.success.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Prioridad +${prioritySeconds}s',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: colors.success,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (dist != null)
                  Text(
                    dist,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Subida: ${trip.originAddress ?? 'Punto marcado en mapa'}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Destino: ${trip.destAddress?.trim().isNotEmpty == true ? trip.destAddress! : 'A confirmar con el pasajero'}',
              style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
            ),
            if (trip.isRoundTrip) ...[
              const SizedBox(height: 6),
              Text(
                'Ida y vuelta · Espera estimada: ${trip.waitMinutes ?? 10} min',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.secondary,
                ),
              ),
            ],
            if (trip.hasThirdPartyRider) ...[
              const SizedBox(height: 8),
              _ThirdPartyNoticeChip(riderName: trip.riderName!.trim()),
            ],
            if (trip.parsedTripNeeds.isNotEmpty) ...[
              const SizedBox(height: 8),
              _TripNeedsBadgesRow(needs: trip.parsedTripNeeds),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: accepting ? null : onDismiss,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Omitir'),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              height: 64,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.success,
                  foregroundColor: Colors.white,
                ),
                onPressed: accepting ? null : onAccept,
                icon: accepting
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_rounded, size: 26),
                label: const Text(
                  'Aceptar viaje',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Panel de un viaje activo en el chofer: botón único por etapa, espera ida y vuelta >10 min y herramientas rápidas.
class DriverActiveTripPanel extends StatelessWidget {
  const DriverActiveTripPanel({
    super.key,
    required this.trip,
    required this.passengerProfile,
    required this.driverLocation,
    required this.pendingSyncCount,
    required this.busy,
    required this.onAdvanceStatus,
    required this.onLongWaitChoiceWait,
    required this.onLongWaitChoiceRelease,
    required this.onOpenChat,
    required this.onPanic,
    required this.onCancel,
    this.onOpenTaximeter,
    this.onNavigate,
    this.onCallThirdParty,
    this.onWhatsAppThirdParty,
  });

  final Trip trip;
  final Profile? passengerProfile;
  final GeoPoint? driverLocation;
  final int pendingSyncCount;
  final bool busy;
  final void Function(TripStatus nextStatus) onAdvanceStatus;
  final VoidCallback onLongWaitChoiceWait;
  final VoidCallback onLongWaitChoiceRelease;
  final VoidCallback onOpenChat;
  final VoidCallback onPanic;
  final VoidCallback onCancel;
  final VoidCallback? onOpenTaximeter;
  final VoidCallback? onNavigate;
  final VoidCallback? onCallThirdParty;
  final VoidCallback? onWhatsAppThirdParty;

  double? _distanceToOrigin() {
    if (driverLocation == null || trip.originPoint == null) return null;
    return haversineDistanceMeters(
      driverLocation!.lat,
      driverLocation!.lng,
      trip.originPoint!.lat,
      trip.originPoint!.lng,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;
    final distOrigin = _distanceToOrigin();
    final nearDoor =
        distOrigin != null &&
        distOrigin <= 100.0 &&
        (trip.status == TripStatus.accepted ||
            trip.status == TripStatus.arriving);

    final requiresLongWaitDecision =
        trip.status == TripStatus.inProgress &&
        trip.isRoundTrip &&
        (trip.waitMinutes ?? 10) > 10;

    return Card(
      elevation: 6,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.secondary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    trip.status.labelAr,
                    style: TextStyle(
                      color: scheme.secondary,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const Spacer(),
                if (distOrigin != null &&
                    (trip.status == TripStatus.accepted ||
                        trip.status == TripStatus.arriving))
                  Text(
                    distOrigin < 1000
                        ? 'A ${distOrigin.round()} m del origen'
                        : 'A ${(distOrigin / 1000).toStringAsFixed(1)} km',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: nearDoor ? colors.success : colors.textSecondary,
                    ),
                  ),
              ],
            ),
            if (pendingSyncCount > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: colors.warning.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$pendingSyncCount cambio(s) en cola sin 4G. Se suben al volver la señal.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.warning,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              passengerProfile?.fullName?.trim().isNotEmpty == true
                  ? 'Pasajero: ${passengerProfile!.fullName}'
                  : 'Pasajero asignado',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              'Subida: ${trip.originAddress ?? 'Punto en mapa'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (trip.destAddress != null && trip.destAddress!.isNotEmpty)
              Text(
                'Destino: ${trip.destAddress}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
            if (trip.parsedTripNeeds.isNotEmpty) ...[
              const SizedBox(height: 8),
              _TripNeedsBadgesRow(needs: trip.parsedTripNeeds),
            ],
            if (trip.hasThirdPartyRider) ...[
              const SizedBox(height: 10),
              _ThirdPartyActiveBox(
                riderName: trip.riderName!.trim(),
                riderPhone: trip.riderPhone?.trim(),
                requesterName: passengerProfile?.fullName?.trim(),
                onCallThirdParty: onCallThirdParty,
                onWhatsAppThirdParty: onWhatsAppThirdParty,
              ),
            ],
            if (nearDoor) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: colors.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Estás a menos de 100 m del punto de salida. Avisá que llegaste.',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: colors.success,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (requiresLongWaitDecision) ...[
              Text(
                'Ida y vuelta con espera de ${trip.waitMinutes} min (supera 10 min). ¿Qué preferís al llegar a destino?',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: colors.warning,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: OutlinedButton(
                        onPressed: busy ? null : onLongWaitChoiceRelease,
                        child: const Text(
                          'Liberar y trabajar',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: FilledButton(
                        onPressed: busy ? null : onLongWaitChoiceWait,
                        child: const Text(
                          'Esperar regreso',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ] else
              _buildPrimaryAction(context, colors, scheme),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _TripToolbarAction(
                      icon: Icons.chat_bubble_outline_rounded,
                      label: 'Chat',
                      color: scheme.onSurface,
                      onTap: onOpenChat,
                    ),
                  ),
                  if (onNavigate != null)
                    Expanded(
                      child: _TripToolbarAction(
                        icon: Icons.directions_rounded,
                        label: 'Navegar',
                        color: scheme.secondary,
                        onTap: onNavigate,
                      ),
                    ),
                  if (onOpenTaximeter != null)
                    Expanded(
                      child: _TripToolbarAction(
                        icon: Icons.speed_rounded,
                        label: 'Taxímetro',
                        color: scheme.onSurface,
                        onTap: onOpenTaximeter,
                      ),
                    ),
                  Expanded(
                    child: _TripToolbarAction(
                      icon: Icons.warning_rounded,
                      label: 'Pánico',
                      color: colors.error,
                      onTap: onPanic,
                    ),
                  ),
                  if (trip.status == TripStatus.accepted ||
                      trip.status == TripStatus.arriving ||
                      trip.status == TripStatus.inDoor)
                    Expanded(
                      child: _TripToolbarAction(
                        icon: Icons.close_rounded,
                        label: 'Cancelar',
                        color: colors.error,
                        onTap: busy ? null : onCancel,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryAction(
    BuildContext context,
    TaxiyaSemanticColors colors,
    ColorScheme scheme,
  ) {
    late String label;
    late TripStatus target;
    Color bg = scheme.primary;
    Color fg = scheme.onPrimary;

    switch (trip.status) {
      case TripStatus.accepted:
        label = 'Voy en camino al origen';
        target = TripStatus.arriving;
      case TripStatus.arriving:
        label = 'Estoy en la puerta';
        target = TripStatus.inDoor;
        bg = colors.success;
        fg = Colors.white;
      case TripStatus.inDoor:
        label = 'Pasajero subió · Iniciar viaje';
        target = TripStatus.inProgress;
        bg = scheme.secondary;
        fg = scheme.onSecondary;
      case TripStatus.inProgress:
        if (trip.isRoundTrip) {
          label = 'Llegamos · Esperar regreso (${trip.waitMinutes ?? 10} min)';
          target = TripStatus.waitingReturn;
          bg = colors.warning;
          fg = Colors.white;
        } else {
          label = 'Finalizar viaje';
          target = TripStatus.completed;
          bg = colors.success;
          fg = Colors.white;
        }
      case TripStatus.waiting:
      case TripStatus.waitingReturn:
        label = 'Finalizar ida y vuelta';
        target = TripStatus.completed;
        bg = colors.success;
        fg = Colors.white;
      default:
        label = 'Finalizar viaje';
        target = TripStatus.completed;
    }

    return SizedBox(
      height: 56,
      child: FilledButton(
        style: FilledButton.styleFrom(backgroundColor: bg, foregroundColor: fg),
        onPressed: busy ? null : () => onAdvanceStatus(target),
        child: busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );
  }
}

class _TripNeedsBadgesRow extends StatelessWidget {
  const _TripNeedsBadgesRow({required this.needs});

  final List<TripNeed> needs;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: needs.map((TripNeed need) {
        final icon = switch (need) {
          TripNeed.largeLuggage => Icons.luggage_rounded,
          TripNeed.wheelchair => Icons.accessible_rounded,
          TripNeed.pet => Icons.pets_rounded,
        };
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: scheme.primary.withValues(alpha: 0.55),
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: scheme.onSurface),
              const SizedBox(width: 5),
              Text(
                need.labelAr,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _ThirdPartyNoticeChip extends StatelessWidget {
  const _ThirdPartyNoticeChip({required this.riderName});

  final String riderName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.secondary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.secondary.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.person_pin_circle_outlined,
            size: 17,
            color: scheme.secondary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Pasajero tercero: $riderName',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: scheme.secondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThirdPartyActiveBox extends StatelessWidget {
  const _ThirdPartyActiveBox({
    required this.riderName,
    this.riderPhone,
    this.requesterName,
    this.onCallThirdParty,
    this.onWhatsAppThirdParty,
  });

  final String riderName;
  final String? riderPhone;
  final String? requesterName;
  final VoidCallback? onCallThirdParty;
  final VoidCallback? onWhatsAppThirdParty;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;
    final hasPhone = riderPhone != null && riderPhone!.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.secondary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.secondary.withValues(alpha: 0.5),
          width: 1.4,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.person_pin_circle_rounded,
                size: 18,
                color: scheme.secondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Pasajero tercero: $riderName',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: scheme.secondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            requesterName != null && requesterName!.isNotEmpty
                ? 'Pedido por $requesterName. Usá Chat para hablar con quien pidió el auto o contactá a quien espera en la esquina:'
                : 'Usá Chat para hablar con quien pidió el auto o contactá directo a quien espera en la esquina:',
            style: TextStyle(fontSize: 12, color: colors.textSecondary),
          ),
          if (hasPhone) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                  ),
                  onPressed: () async {
                    if (onCallThirdParty != null) {
                      onCallThirdParty!();
                      return;
                    }
                    final ok = await TaxiyaExternalLauncher.openPhoneDialer(
                      riderPhone,
                    );
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('No pudimos abrir el marcador.'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.call_rounded, size: 16),
                  label: const Text('Llamar'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                  ),
                  onPressed: () async {
                    if (onWhatsAppThirdParty != null) {
                      onWhatsAppThirdParty!();
                      return;
                    }
                    final ok = await TaxiyaExternalLauncher.openWhatsAppMessage(
                      phoneDigits: riderPhone,
                      message:
                          'Hola $riderName, soy tu chofer de TaxiYa. Ya voy en camino al punto de subida.',
                    );
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('No pudimos abrir WhatsApp.'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.chat_rounded, size: 16),
                  label: const Text('WhatsApp'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TripToolbarAction extends StatelessWidget {
  const _TripToolbarAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = onTap == null ? color.withValues(alpha: 0.4) : color;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: effectiveColor),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: effectiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
