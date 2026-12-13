import 'package:flutter/material.dart';
import 'package:taxiya_core/taxiya_core.dart';

import '../trips/passenger_active_trip_card.dart';

/// Busca el destino personal guardado como "Casa" por el usuario actual.
Landmark? findHomeLandmark(List<Landmark> landmarks, String userId) {
  for (final l in landmarks) {
    if (l.isPublic) continue;
    if (l.createdBy != userId) continue;
    final name = l.name.toLowerCase();
    final cat = (l.category ?? '').toLowerCase();
    if (name.contains('casa') || cat == 'casa') {
      return l;
    }
  }
  return null;
}

/// Pantalla de alto contraste y lectura fácil para adultos mayores con dos botones gigantes.
class PassengerSimpleHomeView extends StatelessWidget {
  const PassengerSimpleHomeView({
    super.key,
    required this.profile,
    required this.locality,
    required this.onlineDriversCount,
    required this.activeTrip,
    required this.assignedDriverSummary,
    required this.homeLandmark,
    required this.pendingReturnBase,
    required this.submittingTrip,
    required this.showNoDriverFallback,
    required this.localityCompanies,
    required this.isFavoriteDriver,
    required this.onExitSimpleMode,
    required this.onRequestHomeTrip,
    required this.onConfigureHomeLandmark,
    required this.onRequestHereTrip,
    required this.onRequestPriorityReturn,
    required this.onOpenHistory,
    required this.onOpenSettings,
    required this.onOpenHelp,
    required this.onOpenChat,
    required this.onShareWhatsApp,
    required this.onPanic,
    required this.onCancelTrip,
    required this.onInspectCarPhoto,
    this.onToggleFavoriteDriver,
  });

  final Profile profile;
  final Locality? locality;
  final int onlineDriversCount;
  final Trip? activeTrip;
  final DriverPublicSummary? assignedDriverSummary;
  final Landmark? homeLandmark;
  final Trip? pendingReturnBase;
  final bool submittingTrip;
  final bool showNoDriverFallback;
  final List<TaxiCompany> localityCompanies;
  final bool isFavoriteDriver;
  final VoidCallback onExitSimpleMode;
  final void Function(Landmark home) onRequestHomeTrip;
  final VoidCallback onConfigureHomeLandmark;
  final VoidCallback onRequestHereTrip;
  final void Function(Trip baseTrip) onRequestPriorityReturn;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenHelp;
  final VoidCallback onOpenChat;
  final VoidCallback onShareWhatsApp;
  final VoidCallback onPanic;
  final VoidCallback onCancelTrip;
  final void Function(String url) onInspectCarPhoto;
  final VoidCallback? onToggleFavoriteDriver;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;
    final hasActiveTrip = activeTrip != null && !activeTrip!.status.isTerminal;
    final localityName = locality?.name ?? 'Catamarca';

    return Scaffold(
      appBar: AppBar(
        title: Text('TaxiYa · $localityName'),
        actions: [
          TextButton.icon(
            onPressed: onExitSimpleMode,
            icon: const Icon(Icons.map_outlined, size: 18),
            label: const Text('Modo normal'),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.border, width: 1.5),
                ),
                child: Row(
                  children: [
                    TaxiyaAvatar(
                      avatarUrl: profile.avatarUrl,
                      fullName: profile.fullName,
                      radius: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.fullName ?? 'Pasajero TaxiYa',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$onlineDriversCount taxis disponibles en $localityName',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (hasActiveTrip)
                PassengerActiveTripCard(
                  trip: activeTrip!,
                  driverSummary: assignedDriverSummary,
                  isFavoriteDriver: isFavoriteDriver,
                  onToggleFavoriteDriver: onToggleFavoriteDriver,
                  showNoDriverFallback: showNoDriverFallback,
                  localityCompanies: localityCompanies,
                  localityName: localityName,
                  onOpenSupportHelp: onOpenHelp,
                  onOpenChat: onOpenChat,
                  onShareWhatsApp: onShareWhatsApp,
                  onPanic: onPanic,
                  onCancelTrip: onCancelTrip,
                  onInspectCarPhoto: onInspectCarPhoto,
                )
              else ...[
                _GiantSimpleActionCard(
                  icon: Icons.home_rounded,
                  title: 'Mandame un taxi a casa',
                  subtitle: homeLandmark != null
                      ? 'Te llevamos hacia ${homeLandmark!.name}'
                      : 'Tocá para guardar tu casa en un paso',
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                  borderColor: scheme.primary,
                  busy: submittingTrip,
                  onTap: homeLandmark != null
                      ? () => onRequestHomeTrip(homeLandmark!)
                      : onConfigureHomeLandmark,
                ),
                const SizedBox(height: 16),
                _GiantSimpleActionCard(
                  icon: Icons.my_location_rounded,
                  title: 'Pedir taxi donde estoy ahora',
                  subtitle:
                      'Pedís un móvil en tu ubicación y le decís el destino al chofer al subir',
                  backgroundColor: scheme.secondary,
                  foregroundColor: scheme.onSecondary,
                  borderColor: scheme.secondary,
                  busy: submittingTrip,
                  onTap: onRequestHereTrip,
                ),
                if (pendingReturnBase != null) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: submittingTrip
                        ? null
                        : () => onRequestPriorityReturn(pendingReturnBase!),
                    icon: const Icon(Icons.keyboard_return_rounded),
                    label: const Text('Ya estoy listo para volver'),
                  ),
                ],
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onOpenHistory,
                      icon: const Icon(Icons.history_rounded),
                      label: const Text('Mis viajes'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onOpenSettings,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Configuración'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: onOpenHelp,
                icon: const Icon(Icons.help_outline_rounded),
                label: const Text('Ayuda y soporte'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GiantSimpleActionCard extends StatelessWidget {
  const _GiantSimpleActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.borderColor,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color borderColor;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 122),
      child: Material(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
        elevation: 3,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: busy ? null : onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor, width: 2),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                busy
                    ? SizedBox(
                        width: 34,
                        height: 34,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: foregroundColor,
                        ),
                      )
                    : Icon(icon, size: 40, color: foregroundColor),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: foregroundColor,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: foregroundColor.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
