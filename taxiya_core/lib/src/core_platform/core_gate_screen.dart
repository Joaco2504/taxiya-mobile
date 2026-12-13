import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/taxiya_theme.dart';
import '../utils/taxiya_external_launcher.dart';
import 'core_platform_helpers.dart';
import 'core_platform_models.dart';

/// Pantalla bloqueante unificada para los gates remotos de `core.record_activity`:
/// 1) Mantenimiento o app deshabilitada (`Reintentar`)
/// 2) Versión mínima requerida (`Actualizar en Google Play`)
/// 3) Cuenta baneada o membresía suspendida (`Cerrar sesión` + soporte)
class CoreGateScreen extends StatefulWidget {
  const CoreGateScreen({
    super.key,
    required this.config,
    required this.gateState,
    required this.onRetry,
    required this.onSignOut,
    this.userId,
    this.localityName,
  });

  final CoreAppConfig config;
  final CoreAppGateState gateState;
  final Future<void> Function() onRetry;
  final Future<void> Function() onSignOut;
  final String? userId;
  final String? localityName;

  @override
  State<CoreGateScreen> createState() => _CoreGateScreenState();
}

class _CoreGateScreenState extends State<CoreGateScreen> {
  bool _busy = false;

  Future<void> _handleRetry() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onRetry();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleSignOut() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onSignOut();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openGooglePlay() async {
    try {
      await launchUrl(
        widget.config.googlePlayUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No pudimos abrir Google Play. Buscá TaxiYa en tu tienda para actualizar.',
          ),
        ),
      );
    }
  }

  Future<void> _openSupport() async {
    final roleLabel = widget.config.role.name == 'driver'
        ? 'Chofer'
        : 'Pasajero';
    final locLabel = (widget.localityName?.trim().isNotEmpty == true)
        ? widget.localityName!.trim()
        : 'Catamarca';
    final opened = await TaxiyaExternalLauncher.openWhatsAppSupport(
      userId: widget.userId?.trim().isNotEmpty == true
          ? widget.userId!.trim()
          : 'Sin identificar',
      roleLabel: roleLabel,
      localityName: locLabel,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No pudimos abrir WhatsApp. Probá escribirnos cuando tengas señal.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    final gate = widget.gateState;

    final (
      String appBarTitle,
      IconData icon,
      Color accent,
      String heading,
      String description,
    ) = switch (gate.reason) {
      CoreGateReason.maintenance => (
        gate.isDisabled ? 'Aplicación deshabilitada' : 'En mantenimiento',
        gate.isDisabled
            ? Icons.power_settings_new_rounded
            : Icons.build_circle_outlined,
        gate.isDisabled ? colors.error : colors.warning,
        gate.isDisabled
            ? '${widget.config.displayName} no está disponible'
            : '${widget.config.displayName} está en mantenimiento',
        gate.message?.trim().isNotEmpty == true
            ? gate.message!.trim()
            : (gate.isDisabled
                  ? 'El acceso a esta aplicación está pausado por administración. Probá de nuevo más tarde.'
                  : 'Estamos aplicando mejoras en el servicio. Volvé a intentar en unos minutos.'),
      ),
      CoreGateReason.updateRequired => (
        'Actualización necesaria',
        Icons.system_update_rounded,
        scheme.primary,
        'Tenés que actualizar ${widget.config.displayName}',
        'Esta versión ya no es compatible con el servicio. Descargá la versión más reciente desde Google Play para seguir usando la app.',
      ),
      CoreGateReason.accountBlocked => (
        'Cuenta suspendida',
        gate.isGlobalBan
            ? Icons.block_rounded
            : Icons.pause_circle_filled_rounded,
        gate.isGlobalBan ? colors.error : colors.warning,
        gate.isGlobalBan
            ? 'Tu cuenta fue bloqueada'
            : 'Tu cuenta está suspendida',
        gate.isGlobalBan
            ? 'El acceso a tu cuenta fue bloqueado por administración. Si necesitás revisarlo, escribinos a soporte.'
            : 'Tu acceso en ${widget.config.displayName} está suspendido temporalmente. Si necesitás revisarlo, comunicate con soporte.',
      ),
      CoreGateReason.allowed => (
        widget.config.displayName,
        Icons.check_circle_outline_rounded,
        colors.success,
        'Acceso habilitado',
        'Ya podés operar con normalidad.',
      ),
    };

    return Scaffold(
      appBar: AppBar(title: Text(appBarTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(icon, color: accent, size: 36),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        heading,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        description,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                      if (gate.reason == CoreGateReason.updateRequired &&
                          (gate.currentVersion != null ||
                              gate.minVersion != null)) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: colors.border),
                          ),
                          child: Text(
                            'Versión instalada: ${gate.currentVersion ?? '-'} · Mínima requerida: ${gate.minVersion ?? '-'}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      if (gate.reason == CoreGateReason.maintenance)
                        FilledButton.icon(
                          onPressed: _busy ? null : _handleRetry,
                          icon: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded),
                          label: const Text('Reintentar'),
                        ),
                      if (gate.reason == CoreGateReason.updateRequired) ...[
                        FilledButton.icon(
                          onPressed: _busy ? null : _openGooglePlay,
                          icon: const Icon(Icons.shop_rounded),
                          label: const Text('Actualizar en Google Play'),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _handleRetry,
                          icon: _busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded),
                          label: const Text('Reintentar'),
                        ),
                      ],
                      if (gate.reason == CoreGateReason.accountBlocked) ...[
                        FilledButton.icon(
                          onPressed: _busy ? null : _openSupport,
                          icon: const Icon(Icons.support_agent_rounded),
                          label: const Text('Contactar soporte'),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _handleSignOut,
                          icon: _busy
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.logout_rounded),
                          label: const Text('Cerrar sesión'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
