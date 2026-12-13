import 'package:flutter/material.dart';
import 'package:taxiya_core/taxiya_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// Tarjeta inferior de seguimiento en vivo cuando el pasajero tiene un viaje en curso o buscando.
class PassengerActiveTripCard extends StatelessWidget {
  const PassengerActiveTripCard({
    super.key,
    required this.trip,
    required this.driverSummary,
    required this.onOpenChat,
    required this.onShareWhatsApp,
    required this.onPanic,
    required this.onCancelTrip,
    required this.onInspectCarPhoto,
    this.isFavoriteDriver = false,
    this.onToggleFavoriteDriver,
    this.showNoDriverFallback = false,
    this.localityCompanies = const <TaxiCompany>[],
    this.localityName = 'Catamarca',
    this.onOpenSupportHelp,
    @visibleForTesting this.urlLauncherOverride,
  });

  final Trip trip;
  final DriverPublicSummary? driverSummary;
  final VoidCallback onOpenChat;
  final VoidCallback onShareWhatsApp;
  final VoidCallback onPanic;
  final VoidCallback onCancelTrip;
  final void Function(String url) onInspectCarPhoto;
  final bool isFavoriteDriver;
  final VoidCallback? onToggleFavoriteDriver;
  final bool showNoDriverFallback;
  final List<TaxiCompany> localityCompanies;
  final String localityName;
  final VoidCallback? onOpenSupportHelp;

  @visibleForTesting
  final Future<bool> Function(Uri uri)? urlLauncherOverride;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.taxiyaColors;
    final isDark = theme.brightness == Brightness.dark;
    final borderLevel = driverSummary?.highestBorderLevel ?? BadgeLevel.none;
    final hasMaterialBorder = borderLevel.grantsPassengerCardBorder;
    final statusColor = _statusColor(trip.status, scheme, colors);

    return Card(
      elevation: 5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: hasMaterialBorder
              ? Color(borderLevel.colorHex)
              : colors.border,
          width: hasMaterialBorder
              ? (borderLevel.grantsSpecialBorder ? 2.6 : 2.1)
              : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        trip.status.labelAr,
                        style: TextStyle(
                          color: statusColor,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    if (trip.isRoundTrip)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.secondary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'Ida y vuelta (${trip.waitMinutes ?? 10} min)',
                          style: TextStyle(
                            color: scheme.secondary,
                            fontWeight: FontWeight.w700,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                  ],
                ),
                if (trip.scheduledFor != null)
                  Text(
                    TaxiyaDateUtils.formatTime(context, trip.scheduledFor!),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textSecondary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Salida: ${trip.originAddress ?? 'Punto marcado'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
            if (trip.destAddress != null && trip.destAddress!.isNotEmpty)
              Text(
                'Destino: ${trip.destAddress}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
            if (trip.hasThirdPartyRider) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: scheme.secondary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: scheme.secondary.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.person_pin_circle_outlined,
                      size: 16,
                      color: scheme.secondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Viaja: ${trip.riderName!.trim()}'
                        '${trip.riderPhone?.trim().isNotEmpty == true ? ' · ${trip.riderPhone!.trim()}' : ''}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (trip.parsedTripNeeds.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: trip.parsedTripNeeds.map((TripNeed need) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _needIcon(need),
                          size: 14,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          need.labelAr,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
            if (trip.scheduledFor != null && trip.isScheduledStillDormant())
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Reserva confirmada. La búsqueda automática se activa 30 minutos antes.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.secondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (driverSummary != null) ...[
              const Divider(height: 18),
              _DriverAssignedSecurityBanner(
                scheme: scheme,
                colors: colors,
                isDark: isDark,
              ),
              const SizedBox(height: 12),
              _ReinforcedDriverHeader(
                driverSummary: driverSummary!,
                isFavoriteDriver: isFavoriteDriver,
                onToggleFavoriteDriver: onToggleFavoriteDriver,
                onInspectCarPhoto: onInspectCarPhoto,
              ),
              const SizedBox(height: 10),
              _ReinforcedVehiclePlateBox(
                driverSummary: driverSummary!,
                isDark: isDark,
                scheme: scheme,
                colors: colors,
              ),
              if (driverSummary!.activeBadges.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: driverSummary!.activeBadges
                      .where((b) => b.badgeCode != null)
                      .map(
                        (b) => TaxiyaBadgePill(
                          badgeCode: b.badgeCode!,
                          level: b.level,
                          compact: true,
                        ),
                      )
                      .toList(),
                ),
              ],
            ] else if (trip.status.isSearching) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(minHeight: 3),
              const SizedBox(height: 6),
              Text(
                trip.isScheduledStillDormant()
                    ? 'Aguardando horario de despacho (30 min antes).'
                    : showNoDriverFallback
                    ? 'Seguimos buscando un móvil en segundo plano...'
                    : 'Avisando a los taxis habilitados cercanos...',
                style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
              ),
              if (!trip.isScheduledStillDormant() && showNoDriverFallback) ...[
                const SizedBox(height: 12),
                PassengerSearchFallbackCard(
                  localityName: localityName,
                  originAddress: trip.originAddress ?? 'Mi ubicación actual',
                  companies: localityCompanies,
                  onOpenSupportHelp: onOpenSupportHelp,
                  urlLauncherOverride: urlLauncherOverride,
                ),
              ],
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (driverSummary != null) ...[
                  FilledButton.icon(
                    onPressed: onOpenChat,
                    icon: const Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 18,
                    ),
                    label: const Text('Chat'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onShareWhatsApp,
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('Compartir'),
                  ),
                ],
                if (trip.driverId != null &&
                    trip.driverId!.trim().isNotEmpty &&
                    !trip.status.isSearching &&
                    !trip.status.isTerminal)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.error,
                      side: BorderSide(color: colors.error),
                    ),
                    onPressed: onPanic,
                    icon: const Icon(Icons.warning_rounded, size: 18),
                    label: const Text('Pánico'),
                  ),
                if (trip.status.isSearching ||
                    trip.status == TripStatus.accepted ||
                    trip.status == TripStatus.arriving ||
                    trip.status == TripStatus.inDoor)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: colors.error),
                    onPressed: onCancelTrip,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Cancelar'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _needIcon(TripNeed need) {
    switch (need) {
      case TripNeed.largeLuggage:
        return Icons.luggage_rounded;
      case TripNeed.wheelchair:
        return Icons.accessible_rounded;
      case TripNeed.pet:
        return Icons.pets_rounded;
    }
  }

  Color _statusColor(
    TripStatus status,
    ColorScheme scheme,
    TaxiyaSemanticColors colors,
  ) {
    switch (status) {
      case TripStatus.searching:
      case TripStatus.requested:
        return scheme.primary;
      case TripStatus.accepted:
      case TripStatus.arriving:
        return scheme.secondary;
      case TripStatus.inDoor:
      case TripStatus.inProgress:
        return colors.success;
      case TripStatus.waiting:
      case TripStatus.waitingReturn:
        return colors.warning;
      case TripStatus.completed:
        return colors.success;
      case TripStatus.cancelled:
        return colors.error;
    }
  }
}

class _DriverAssignedSecurityBanner extends StatelessWidget {
  const _DriverAssignedSecurityBanner({
    required this.scheme,
    required this.colors,
    required this.isDark,
  });

  final ColorScheme scheme;
  final TaxiyaSemanticColors colors;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final bg = isDark
        ? colors.warning.withValues(alpha: 0.16)
        : scheme.primary.withValues(alpha: 0.16);
    final border = isDark ? colors.warning : scheme.primary;
    final fg = isDark ? colors.warning : TaxiyaColors.lightOnPrimary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border, width: 1.5),
      ),
      child: Row(
        children: [
          Icon(Icons.verified_user_rounded, size: 20, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Comprobá la patente y el color del auto antes de subir',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReinforcedDriverHeader extends StatelessWidget {
  const _ReinforcedDriverHeader({
    required this.driverSummary,
    required this.isFavoriteDriver,
    required this.onToggleFavoriteDriver,
    required this.onInspectCarPhoto,
  });

  final DriverPublicSummary driverSummary;
  final bool isFavoriteDriver;
  final VoidCallback? onToggleFavoriteDriver;
  final void Function(String url) onInspectCarPhoto;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;
    final isCompany =
        driverSummary.companyName != null &&
        driverSummary.companyName!.trim().isNotEmpty;
    final badgeColor = isCompany
        ? _parseCompanyHex(driverSummary.companyBadgeColor, scheme.secondary)
        : scheme.primary;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TaxiyaAvatar(
          avatarUrl: driverSummary.avatarUrl,
          fullName: driverSummary.displayName,
          radius: 28,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      driverSummary.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (driverSummary.ratingAvg != null) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.star_rounded, size: 17, color: scheme.primary),
                    const SizedBox(width: 2),
                    Text(
                      driverSummary.ratingAvg!.toStringAsFixed(1),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                  if (onToggleFavoriteDriver != null)
                    IconButton(
                      tooltip: isFavoriteDriver
                          ? 'Quitar de Taxistas Favoritos'
                          : 'Marcar como Taxista favorito',
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.only(left: 4),
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      onPressed: onToggleFavoriteDriver,
                      icon: Icon(
                        isFavoriteDriver
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: 21,
                        color: isFavoriteDriver
                            ? scheme.primary
                            : colors.textSecondary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: badgeColor.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: badgeColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        isCompany
                            ? driverSummary.companyName!.trim()
                            : 'Taxi independiente',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: isCompany ? badgeColor : scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (driverSummary.carPhotoUrl != null &&
            driverSummary.carPhotoUrl!.trim().isNotEmpty) ...[
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => onInspectCarPhoto(driverSummary.carPhotoUrl!),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    driverSummary.carPhotoUrl!,
                    width: 68,
                    height: 68,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Ver auto',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.secondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ReinforcedVehiclePlateBox extends StatelessWidget {
  const _ReinforcedVehiclePlateBox({
    required this.driverSummary,
    required this.isDark,
    required this.scheme,
    required this.colors,
  });

  final DriverPublicSummary driverSummary;
  final bool isDark;
  final ColorScheme scheme;
  final TaxiyaSemanticColors colors;

  @override
  Widget build(BuildContext context) {
    final brandModel = <String>[
      if (driverSummary.carBrand?.trim().isNotEmpty == true)
        driverSummary.carBrand!.trim(),
      if (driverSummary.carModel?.trim().isNotEmpty == true)
        driverSummary.carModel!.trim(),
    ].join(' ');
    final carColor = driverSummary.carColor?.trim();
    final vehicleLine = <String>[
      brandModel.isEmpty ? 'Taxi habilitado' : brandModel,
      if (carColor != null && carColor.isNotEmpty) 'Color: $carColor',
    ].join(' · ');

    final showPlate = driverSummary.showPlatePublic;
    final plateBg = showPlate
        ? (isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A))
        : colors.surfaceCard;
    final plateFg = showPlate
        ? (isDark ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF))
        : colors.textSecondary;

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.directions_car_filled_rounded,
                size: 17,
                color: scheme.secondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  vehicleLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: plateBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: showPlate ? scheme.primary : colors.border,
                    width: 1.5,
                  ),
                ),
                child: Text(
                  showPlate
                      ? 'PATENTE ${driverSummary.visiblePlateLabel}'
                      : driverSummary.visiblePlateLabel,
                  style: TextStyle(
                    fontSize: showPlate ? 14 : 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: showPlate ? 1.4 : 0.0,
                    color: plateFg,
                  ),
                ),
              ),
              Text(
                driverSummary.visiblePermitLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tarjeta de respaldo cuando pasan 2 minutos en `searching` sin que ningún chofer tome el pedido.
class PassengerSearchFallbackCard extends StatelessWidget {
  const PassengerSearchFallbackCard({
    super.key,
    required this.localityName,
    required this.originAddress,
    required this.companies,
    this.onOpenSupportHelp,
    @visibleForTesting this.urlLauncherOverride,
  });

  final String localityName;
  final String originAddress;
  final List<TaxiCompany> companies;
  final VoidCallback? onOpenSupportHelp;

  @visibleForTesting
  final Future<bool> Function(Uri uri)? urlLauncherOverride;

  Future<void> _launch(BuildContext context, Uri uri) async {
    if (urlLauncherOverride != null) {
      await urlLauncherOverride!(uri);
      return;
    }
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos abrir el acceso desde el teléfono. Probá desde Ayuda.',
            ),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos abrir el acceso desde el teléfono. Probá desde Ayuda.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;
    final supportPhone = TaxiyaEnv.localSupportPhone.trim();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.warning, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 20, color: colors.warning),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Pasaron 2 minutos sin respuesta',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Seguimos buscando un móvil en segundo plano. Si necesitás salir ya, contactá a una agencia de $localityName o a soporte:',
            style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
          ),
          if (companies.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...companies.map((TaxiCompany company) {
              final dotColor = _parseCompanyHex(
                company.badgeColor,
                scheme.secondary,
              );
              final phone = company.phone?.trim();
              final waDigits = company.bestWhatsAppDigits;
              final hasContact =
                  (phone != null && phone.isNotEmpty) ||
                  (waDigits != null && waDigits.isNotEmpty);

              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceCard,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              company.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (hasContact)
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (phone != null && phone.isNotEmpty)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 38),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                ),
                                onPressed: () => _launch(
                                  context,
                                  Uri(
                                    scheme: 'tel',
                                    path: phone.replaceAll(
                                      RegExp(r'[^0-9+]'),
                                      '',
                                    ),
                                  ),
                                ),
                                icon: const Icon(Icons.call_rounded, size: 16),
                                label: const Text('Llamar'),
                              ),
                            if (waDigits != null && waDigits.isNotEmpty)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 38),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                ),
                                onPressed: () => _launch(
                                  context,
                                  TaxiyaExternalLauncher.buildWhatsAppUri(
                                    phoneDigits: waDigits,
                                    message:
                                        'Hola ${company.name}, estoy en $localityName pidiendo un taxi desde $originAddress.',
                                  ),
                                ),
                                icon: const Icon(Icons.chat_rounded, size: 16),
                                label: const Text('WhatsApp'),
                              ),
                          ],
                        )
                      else
                        Text(
                          'Teléfono aún no cargado por la agencia',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }),
          ],
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (supportPhone.isNotEmpty)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () => _launch(
                    context,
                    Uri(
                      scheme: 'tel',
                      path: supportPhone.replaceAll(RegExp(r'[^0-9+]'), ''),
                    ),
                  ),
                  icon: const Icon(Icons.support_agent_rounded, size: 17),
                  label: const Text('Llamar atención local'),
                ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: () => _launch(
                  context,
                  TaxiyaExternalLauncher.buildWhatsAppUri(
                    phoneDigits: TaxiyaEnv.supportWhatsAppNumber,
                    message:
                        'Hola TaxiYa Soporte, estoy esperando móvil hace 2 minutos en $localityName ($originAddress).',
                  ),
                ),
                icon: const Icon(Icons.chat_outlined, size: 17),
                label: const Text('WhatsApp soporte'),
              ),
              if (onOpenSupportHelp != null)
                TextButton.icon(
                  onPressed: onOpenSupportHelp,
                  icon: const Icon(Icons.help_outline_rounded, size: 17),
                  label: const Text('Abrir ayuda'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

Color _parseCompanyHex(String? hex, Color fallback) {
  final raw = hex?.trim();
  if (raw == null || raw.isEmpty) return fallback;
  final clean = raw.replaceFirst('#', '');
  final value = int.tryParse(clean, radix: 16);
  if (value == null) return fallback;
  return Color(clean.length <= 6 ? (0xFF000000 | value) : value);
}
