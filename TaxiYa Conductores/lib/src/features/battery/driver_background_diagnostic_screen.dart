import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:taxiya_core/taxiya_core.dart';

import '../../services/driver_location_service.dart';

/// Pantalla previa de divulgación exigida por Google Play antes de solicitar
/// `ACCESS_BACKGROUND_LOCATION`.
///
/// Devuelve `true` solo si el chofer tocó "Continuar y conceder".
Future<bool> showBackgroundLocationDisclosureScreen(BuildContext context) async {
  final accepted = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (_) => const _BackgroundLocationDisclosureScreen(),
    ),
  );
  return accepted == true;
}

class _BackgroundLocationDisclosureScreen extends StatelessWidget {
  const _BackgroundLocationDisclosureScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.taxiyaColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Ubicación en segundo plano')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              Icons.share_location_rounded,
                              size: 46,
                              color: scheme.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Necesitamos tu ubicación aunque bloquees la pantalla',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'TaxiYa Conductores recopila tu ubicación GPS incluso cuando cerrás la pantalla, usás otra app o TaxiYa está minimizada, únicamente mientras estás En línea o con un viaje activo.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      const _DisclosureBullet(
                        icon: Icons.notifications_active_outlined,
                        title: 'Recibir viajes cercanos con pantalla bloqueada',
                        subtitle:
                            'Mantenemos tu parada en el mapa para avisarte cuando entra un pedido en tu zona.',
                      ),
                      const SizedBox(height: 12),
                      const _DisclosureBullet(
                        icon: Icons.route_rounded,
                        title: 'Mostrar tu recorrido al pasajero',
                        subtitle:
                            'Si abrís WhatsApp o apagás el teléfono en viaje, el pasajero sigue viendo por dónde venís.',
                      ),
                      const SizedBox(height: 12),
                      const _DisclosureBullet(
                        icon: Icons.power_settings_new_rounded,
                        title: 'Se detiene cuando pasás a Fuera de línea',
                        subtitle:
                            'Apenas tocás Desconectarme dejamos de transmitir tu ubicación.',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'En la siguiente pantalla del sistema, elegí "Permitir todo el tiempo". Podés cambiarlo cuando quieras desde Ajustes.',
                style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Continuar y conceder'),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Ahora no'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DisclosureBullet extends StatelessWidget {
  const _DisclosureBullet({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: scheme.secondary, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Tarjeta resumen para Configuración y accesos rápidos.
class DriverBackgroundHealthCard extends StatelessWidget {
  const DriverBackgroundHealthCard({
    super.key,
    required this.health,
    required this.onOpenDiagnostic,
  });

  final DriverBackgroundHealth health;
  final VoidCallback onOpenDiagnostic;

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final statusOk = health.isFullyHealthy;

    return Card(
      child: ListTile(
        leading: Icon(
          statusOk
              ? Icons.battery_saver_rounded
              : Icons.warning_amber_rounded,
          color: statusOk ? colors.success : colors.warning,
        ),
        title: const Text(
          'Evitar cierre en segundo plano',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          statusOk
              ? 'Batería sin restricciones y ubicación en segundo plano activas.'
              : !health.ignoringBatteryOptimizations
                  ? 'El ahorro de batería puede cerrar la app con la pantalla apagada.'
                  : 'Falta conceder ubicación "todo el tiempo" en Android.',
          style: TextStyle(color: colors.textSecondary),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onOpenDiagnostic,
      ),
    );
  }
}

/// Diagnóstico interactivo de batería + ubicación en segundo plano y guía por marca.
class DriverBackgroundDiagnosticScreen extends StatefulWidget {
  const DriverBackgroundDiagnosticScreen({super.key});

  @override
  State<DriverBackgroundDiagnosticScreen> createState() =>
      _DriverBackgroundDiagnosticScreenState();
}

class _DriverBackgroundDiagnosticScreenState
    extends State<DriverBackgroundDiagnosticScreen>
    with WidgetsBindingObserver {
  DriverBackgroundHealth _health = const DriverBackgroundHealth(
    hasBackgroundLocation: true,
    ignoringBatteryOptimizations: true,
    manufacturer: '',
  );
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    final health = await DriverDeviceSettingsBridge.inspectHealth();
    if (!mounted) return;
    setState(() {
      _health = health;
      _loading = false;
    });
  }

  Future<void> _handleGrantBackgroundLocation() async {
    final perm = await DriverLocationController.ensurePermissions();
    if (!perm.granted || !mounted) return;
    final accepted = await showBackgroundLocationDisclosureScreen(context);
    if (!accepted || !mounted) return;
    final granted =
        await DriverDeviceSettingsBridge.requestBackgroundLocationPermission();
    if (!granted && mounted) {
      await Geolocator.openAppSettings();
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    final mfgLower = _health.manufacturer.toLowerCase();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Evitar cierre en segundo plano'),
        actions: [
          IconButton(
            tooltip: 'Volver a comprobar',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Diagnóstico de tu teléfono',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 12),
                          _DiagnosticRow(
                            title: 'Optimización de batería',
                            ok: _health.ignoringBatteryOptimizations,
                            okText: 'Sin restricciones',
                            warnText: 'Restringiendo la app en segundo plano',
                          ),
                          const Divider(height: 20),
                          _DiagnosticRow(
                            title: 'Ubicación todo el tiempo',
                            ok: _health.hasBackgroundLocation,
                            okText: 'Activa en segundo plano',
                            warnText: 'Solo funciona con la app en pantalla',
                          ),
                          const SizedBox(height: 16),
                          if (!_health.ignoringBatteryOptimizations) ...[
                            FilledButton.icon(
                              onPressed: () async {
                                await DriverDeviceSettingsBridge
                                    .openBatteryOptimizationSettings();
                              },
                              icon: const Icon(Icons.settings_power_rounded),
                              label: const Text(
                                'Desactivar optimización de batería',
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          OutlinedButton.icon(
                            onPressed: () async {
                              await DriverDeviceSettingsBridge
                                  .openAppBatteryInfo();
                            },
                            icon: const Icon(Icons.tune_rounded),
                            label: const Text(
                              'Abrir ajustes de batería de TaxiYa',
                            ),
                          ),
                          if (!_health.hasBackgroundLocation) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _handleGrantBackgroundLocation,
                              icon: const Icon(Icons.share_location_rounded),
                              label: const Text(
                                'Permitir ubicación todo el tiempo',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Guía rápida por marca de teléfono',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Si Android cierra TaxiYa al apagar la pantalla, revisá la configuración correspondiente a tu equipo:',
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  _BrandGuideCard(
                    brand: 'Motorola',
                    highlighted:
                        mfgLower.contains('motorola') ||
                        mfgLower.contains('lenovo'),
                    accent: scheme.primary,
                    steps:
                        'Ajustes > Aplicaciones > TaxiYa Conductores > Batería de la app > elegí "Sin restricciones".',
                  ),
                  const SizedBox(height: 10),
                  _BrandGuideCard(
                    brand: 'Samsung',
                    highlighted: mfgLower.contains('samsung'),
                    accent: scheme.secondary,
                    steps:
                        'Ajustes > Aplicaciones > TaxiYa Conductores > Batería > elegí "No restringido" y quitá la app de "Suspensión profunda" en Cuidado del dispositivo.',
                  ),
                  const SizedBox(height: 10),
                  _BrandGuideCard(
                    brand: 'Xiaomi (MIUI / HyperOS)',
                    highlighted:
                        mfgLower.contains('xiaomi') ||
                        mfgLower.contains('redmi') ||
                        mfgLower.contains('poco'),
                    accent: colors.warning,
                    steps:
                        'Ajustes > Aplicaciones > Administrar aplicaciones > TaxiYa Conductores > Ahorro de batería: elegí "Sin restricciones" y activá "Inicio automático".',
                  ),
                ],
              ),
      ),
    );
  }
}

class _DiagnosticRow extends StatelessWidget {
  const _DiagnosticRow({
    required this.title,
    required this.ok,
    required this.okText,
    required this.warnText,
  });

  final String title;
  final bool ok;
  final String okText;
  final String warnText;

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    return Row(
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
          color: ok ? colors.success : colors.warning,
          size: 22,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                ok ? okText : warnText,
                style: TextStyle(
                  fontSize: 12.5,
                  color: ok ? colors.success : colors.warning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BrandGuideCard extends StatelessWidget {
  const _BrandGuideCard({
    required this.brand,
    required this.highlighted,
    required this.accent,
    required this.steps,
  });

  final String brand;
  final bool highlighted;
  final Color accent;
  final String steps;

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: highlighted ? accent : colors.border,
          width: highlighted ? 1.8 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  brand,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                  ),
                ),
                if (highlighted) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Tu equipo',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(
              steps,
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
