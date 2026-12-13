import 'dart:async';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:taxiya_core/taxiya_core.dart';

import '../../services/driver_location_service.dart';

/// Marcas soportadas en el asistente visual de permisos y ahorro de batería.
enum DriverPhoneBrand {
  xiaomi,
  motorola,
  samsung,
  other;

  String get chipLabel {
    switch (this) {
      case DriverPhoneBrand.xiaomi:
        return 'Xiaomi (MIUI / HyperOS)';
      case DriverPhoneBrand.motorola:
        return 'Motorola';
      case DriverPhoneBrand.samsung:
        return 'Samsung';
      case DriverPhoneBrand.other:
        return 'Otro Android';
    }
  }

  String get subtitleHint {
    switch (this) {
      case DriverPhoneBrand.xiaomi:
        return 'Xiaomi / Redmi / POCO con MIUI o HyperOS';
      case DriverPhoneBrand.motorola:
        return 'Equipos Moto con Android casi puro';
      case DriverPhoneBrand.samsung:
        return 'Equipos Galaxy con One UI y Cuidado del dispositivo';
      case DriverPhoneBrand.other:
        return 'Otros teléfonos Android (TCL, ZTE, Realme, LG, etc.)';
    }
  }
}

/// Detecta la marca normalizada a partir del fabricante o brand reportado por Android.
DriverPhoneBrand detectDriverPhoneBrand(String rawManufacturerOrBrand) {
  final lower = rawManufacturerOrBrand.trim().toLowerCase();
  if (lower.contains('xiaomi') ||
      lower.contains('redmi') ||
      lower.contains('poco')) {
    return DriverPhoneBrand.xiaomi;
  }
  if (lower.contains('motorola') ||
      lower.contains('moto') ||
      lower.contains('lenovo')) {
    return DriverPhoneBrand.motorola;
  }
  if (lower.contains('samsung')) {
    return DriverPhoneBrand.samsung;
  }
  return DriverPhoneBrand.other;
}

@immutable
class _BrandVisualStep {
  const _BrandVisualStep({
    required this.screenHeader,
    required this.menuPath,
    required this.primaryRowLabel,
    required this.primaryRowValue,
    required this.secondaryRowLabel,
    required this.title,
    required this.description,
    this.isToggleStyle = true,
    this.assetPath,
  });

  final String screenHeader;
  final String menuPath;
  final String primaryRowLabel;
  final String primaryRowValue;
  final String secondaryRowLabel;
  final String title;
  final String description;
  final bool isToggleStyle;
  final String? assetPath;
}

const Map<DriverPhoneBrand, List<_BrandVisualStep>> _brandSteps =
    <DriverPhoneBrand, List<_BrandVisualStep>>{
      DriverPhoneBrand.xiaomi: <_BrandVisualStep>[
        _BrandVisualStep(
          screenHeader: 'Info de la aplicación',
          menuPath: 'Ajustes > Aplicaciones > TaxiYa Conductores',
          primaryRowLabel: 'Inicio automático',
          primaryRowValue: 'Activado',
          secondaryRowLabel: 'Permisos de la aplicación',
          title: 'Activá Inicio automático',
          description:
              'Entrá a Administrar aplicaciones > TaxiYa Conductores y encendé "Inicio automático" para que el GPS vuelva si reiniciás.',
          isToggleStyle: true,
          assetPath: 'assets/battery_guides/bateria_xiaomi_1.png',
        ),
        _BrandVisualStep(
          screenHeader: 'Ahorro de batería',
          menuPath: 'TaxiYa Conductores > Ahorro de batería',
          primaryRowLabel: 'Sin restricciones',
          primaryRowValue: 'Elegir esta',
          secondaryRowLabel: 'Ahorro de batería (recomendado)',
          title: 'Elegí "Sin restricciones"',
          description:
              'MIUI y HyperOS cierran el GPS a los pocos minutos si queda en modo recomendado. Seleccioná "Sin restricciones".',
          isToggleStyle: false,
          assetPath: 'assets/battery_guides/bateria_xiaomi_2.png',
        ),
        _BrandVisualStep(
          screenHeader: 'Apps recientes',
          menuPath: 'Botón Recientes > mantener presionado TaxiYa',
          primaryRowLabel: 'Bloquear con candado',
          primaryRowValue: 'Fijada',
          secondaryRowLabel: 'Limpiar memoria al cerrar pantalla',
          title: 'Fijá TaxiYa con el candado',
          description:
              'En la vista de apps recientes, tocá el candado sobre TaxiYa Conductores para evitar que el sistema la cierre.',
          isToggleStyle: true,
        ),
      ],
      DriverPhoneBrand.motorola: <_BrandVisualStep>[
        _BrandVisualStep(
          screenHeader: 'Uso de batería de la app',
          menuPath: 'Ajustes > Apps > TaxiYa Conductores > Batería',
          primaryRowLabel: 'Sin restricciones',
          primaryRowValue: 'Seleccionar',
          secondaryRowLabel: 'Optimizado / Restringido',
          title: 'Pasá batería a "Sin restricciones"',
          description:
              'Permití que TaxiYa use batería en segundo plano sin límite para recibir pedidos con la pantalla bloqueada.',
          isToggleStyle: false,
          assetPath: 'assets/battery_guides/bateria_motorola_1.png',
        ),
        _BrandVisualStep(
          screenHeader: 'Ubicación de la app',
          menuPath: 'Ajustes > Apps > TaxiYa Conductores > Permisos',
          primaryRowLabel: 'Permitir todo el tiempo',
          primaryRowValue: 'Activo',
          secondaryRowLabel: 'Solo mientras la app está en uso',
          title: 'Confirmá ubicación "Todo el tiempo"',
          description:
              'Con la pantalla apagada, el teléfono sigue enviando tu posición al pasajero y al mapa operativo.',
          isToggleStyle: false,
          assetPath: 'assets/battery_guides/bateria_motorola_2.png',
        ),
      ],
      DriverPhoneBrand.samsung: <_BrandVisualStep>[
        _BrandVisualStep(
          screenHeader: 'Batería de aplicación',
          menuPath: 'Ajustes > Aplicaciones > TaxiYa Conductores > Batería',
          primaryRowLabel: 'No restringido',
          primaryRowValue: 'Seleccionar',
          secondaryRowLabel: 'Optimizado',
          title: 'Elegí "No restringido"',
          description:
              'En Samsung One UI, "Optimizado" corta el servicio GPS cuando guardás el celular en el bolsillo.',
          isToggleStyle: false,
          assetPath: 'assets/battery_guides/bateria_samsung_1.png',
        ),
        _BrandVisualStep(
          screenHeader: 'Límites de uso en segundo plano',
          menuPath: 'Cuidado del dispositivo > Batería > Nunca suspendidas',
          primaryRowLabel: 'TaxiYa Conductores',
          primaryRowValue: 'Agregada',
          secondaryRowLabel: 'Aplicaciones en suspensión profunda',
          title: 'Agregala a "Nunca suspendidas"',
          description:
              'Sumá TaxiYa Conductores en "Aplicaciones nunca suspendidas" y sacala de suspensión profunda si aparece ahí.',
          isToggleStyle: true,
          assetPath: 'assets/battery_guides/bateria_samsung_2.png',
        ),
      ],
      DriverPhoneBrand.other: <_BrandVisualStep>[
        _BrandVisualStep(
          screenHeader: 'Info de la aplicación',
          menuPath: 'Ajustes > Aplicaciones > TaxiYa Conductores > Batería',
          primaryRowLabel: 'Sin restricciones / No optimizar',
          primaryRowValue: 'Seleccionar',
          secondaryRowLabel: 'Optimización de batería estándar',
          title: 'Quitá el ahorro de batería',
          description:
              'Abrí Info de la aplicación > Batería y elegí "Sin restricciones" o "No optimizar".',
          isToggleStyle: false,
          assetPath: 'assets/battery_guides/bateria_generico_1.png',
        ),
        _BrandVisualStep(
          screenHeader: 'Permisos del sistema',
          menuPath: 'Ajustes > Aplicaciones > TaxiYa Conductores > Permisos',
          primaryRowLabel: 'Ubicación: Todo el tiempo',
          primaryRowValue: 'Activo',
          secondaryRowLabel: 'Notificaciones y sonido',
          title: 'Activá ubicación y notificaciones',
          description:
              'Comprobá que Ubicación esté en "Permitir todo el tiempo" y Notificaciones activadas con sonido.',
          isToggleStyle: true,
        ),
      ],
    };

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
                          borderRadius: BorderRadius.circular(20),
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
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Continuar y conceder'),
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

/// Asistente visual interactivo de permisos (notificaciones, ubicación todo el tiempo)
/// y carrusel de ahorro de batería detectando automáticamente la marca con `device_info_plus`.
class DriverBackgroundDiagnosticScreen extends StatefulWidget {
  const DriverBackgroundDiagnosticScreen({
    super.key,
    this.embeddedInOnboarding = false,
    this.initialBrand,
    this.manufacturerLoader,
    this.onBackToSlides,
    this.onCompleted,
  });

  final bool embeddedInOnboarding;
  final DriverPhoneBrand? initialBrand;
  final Future<String?> Function()? manufacturerLoader;
  final VoidCallback? onBackToSlides;
  final VoidCallback? onCompleted;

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
  bool? _notificationsGranted;
  DriverPhoneBrand _detectedBrand = DriverPhoneBrand.other;
  DriverPhoneBrand _selectedBrand = DriverPhoneBrand.other;
  bool _brandManuallyChosen = false;

  late final PageController _carouselCtrl;
  int _carouselPage = 0;

  @override
  void initState() {
    super.initState();
    _carouselCtrl = PageController();
    if (widget.initialBrand != null) {
      _detectedBrand = widget.initialBrand!;
      _selectedBrand = widget.initialBrand!;
    }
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
    _carouselCtrl.dispose();
    super.dispose();
  }

  Future<String> _resolveBrandString(String fallbackManufacturer) async {
    if (widget.manufacturerLoader != null) {
      try {
        final injected = await widget.manufacturerLoader!();
        if (injected != null && injected.trim().isNotEmpty) {
          return injected.trim();
        }
      } catch (_) {}
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final info = await DeviceInfoPlugin().deviceInfo.timeout(
          const Duration(milliseconds: 500),
        );
        if (info is AndroidDeviceInfo) {
          final combined = '${info.manufacturer} ${info.brand}'.trim();
          if (combined.isNotEmpty) {
            return combined;
          }
        }
      } catch (_) {
        // En entorno de pruebas de escritorio o si falla el plugin nativo,
        // usamos el fabricante devuelto por el puente nativo de TaxiYa.
      }
    }

    return fallbackManufacturer;
  }

  Future<void> _refresh() async {
    final health = await DriverDeviceSettingsBridge.inspectHealth();
    final rawBrand = await _resolveBrandString(health.manufacturer);
    final detected =
        widget.initialBrand ?? detectDriverPhoneBrand(rawBrand);

    bool? notificationsOk;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final plugin = FlutterLocalNotificationsPlugin();
        final androidPlugin = plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        notificationsOk = await androidPlugin?.areNotificationsEnabled().timeout(
          const Duration(milliseconds: 400),
        );
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _health = health;
      _detectedBrand = detected;
      if (!_brandManuallyChosen) {
        _selectedBrand = detected;
      }
      _notificationsGranted = notificationsOk;
      _loading = false;
    });
  }

  Future<void> _handleRequestNotifications() async {
    bool? granted;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final androidPlugin = FlutterLocalNotificationsPlugin()
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        granted = await androidPlugin?.requestNotificationsPermission();
      } catch (_) {}
    }
    if (granted == false && mounted) {
      await Geolocator.openAppSettings();
    }
    if (mounted) {
      setState(() {
        if (granted != null) _notificationsGranted = granted;
      });
    }
    await _refresh();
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

  void _selectBrand(DriverPhoneBrand brand) {
    setState(() {
      _brandManuallyChosen = true;
      _selectedBrand = brand;
      _carouselPage = 0;
    });
    if (_carouselCtrl.hasClients) {
      _carouselCtrl.jumpToPage(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    final steps = _brandSteps[_selectedBrand] ?? _brandSteps[DriverPhoneBrand.other]!;

    return Scaffold(
      appBar: AppBar(
        leading: widget.onBackToSlides != null
            ? IconButton(
                tooltip: 'Volver a la guía',
                onPressed: widget.onBackToSlides,
                icon: const Icon(Icons.arrow_back_rounded),
              )
            : null,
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
            ? ListView(
                padding: const EdgeInsets.all(16),
                children: const [
                  TaxiyaSkeletonBox(height: 190, borderRadius: 18),
                  SizedBox(height: 16),
                  TaxiyaSkeletonBox(height: 44, borderRadius: 12),
                  SizedBox(height: 12),
                  TaxiyaSkeletonBox(height: 290, borderRadius: 18),
                ],
              )
            : Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Permisos y energía del teléfono',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Habilitá estos 3 puntos para escuchar pedidos entrantes aunque bloquees la pantalla.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                _DiagnosticRow(
                                  title: 'Notificaciones de pedidos',
                                  ok: _notificationsGranted ?? false,
                                  okText: 'Activas con sonido y alerta',
                                  warnText:
                                      'Tocá para autorizar avisos de viajes nuevos',
                                ),
                                if (_notificationsGranted != true) ...[
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: _handleRequestNotifications,
                                    icon: const Icon(
                                      Icons.notifications_active_outlined,
                                    ),
                                    label: const Text('Activar notificaciones'),
                                  ),
                                ],
                                Divider(height: 22, color: colors.border),
                                _DiagnosticRow(
                                  title: 'Ubicación todo el tiempo',
                                  ok: _health.hasBackgroundLocation,
                                  okText: 'Activa en segundo plano',
                                  warnText: 'Solo funciona con la app en pantalla',
                                ),
                                if (!_health.hasBackgroundLocation) ...[
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: _handleGrantBackgroundLocation,
                                    icon: const Icon(
                                      Icons.share_location_rounded,
                                    ),
                                    label: const Text(
                                      'Permitir ubicación todo el tiempo',
                                    ),
                                  ),
                                ],
                                Divider(height: 22, color: colors.border),
                                _DiagnosticRow(
                                  title: 'Optimización de batería',
                                  ok: _health.ignoringBatteryOptimizations,
                                  okText: 'Sin restricciones',
                                  warnText:
                                      'Restringiendo la app en segundo plano',
                                ),
                                const SizedBox(height: 10),
                                if (!_health.ignoringBatteryOptimizations) ...[
                                  FilledButton.icon(
                                    onPressed: () async {
                                      await DriverDeviceSettingsBridge
                                          .openBatteryOptimizationSettings();
                                    },
                                    icon: const Icon(
                                      Icons.settings_power_rounded,
                                    ),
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
                              ],
                            ),
                          ),
                        ).animate().fadeIn(duration: 240.ms),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Guía paso a paso según tu teléfono',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _selectedBrand.subtitleHint,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_selectedBrand == _detectedBrand)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'Tu equipo',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: DriverPhoneBrand.values.map((
                            DriverPhoneBrand brand,
                          ) {
                            final selected = brand == _selectedBrand;
                            return ChoiceChip(
                              selected: selected,
                              showCheckmark: selected,
                              label: Text(brand.chipLabel),
                              onSelected: (_) => _selectBrand(brand),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Paso ${_carouselPage + 1} de ${steps.length}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: scheme.secondary,
                                      ),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Paso anterior',
                                      onPressed: _carouselPage > 0
                                          ? () {
                                              _carouselCtrl.previousPage(
                                                duration: const Duration(
                                                  milliseconds: 240,
                                                ),
                                                curve: Curves.easeOutCubic,
                                              );
                                            }
                                          : null,
                                      icon: const Icon(
                                        Icons.chevron_left_rounded,
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Siguiente paso',
                                      onPressed: _carouselPage < steps.length - 1
                                          ? () {
                                              _carouselCtrl.nextPage(
                                                duration: const Duration(
                                                  milliseconds: 240,
                                                ),
                                                curve: Curves.easeOutCubic,
                                              );
                                            }
                                          : null,
                                      icon: const Icon(
                                        Icons.chevron_right_rounded,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(
                                  height: 295,
                                  child: PageView.builder(
                                    controller: _carouselCtrl,
                                    itemCount: steps.length,
                                    onPageChanged: (int p) {
                                      setState(() => _carouselPage = p);
                                    },
                                    itemBuilder: (
                                      BuildContext context,
                                      int index,
                                    ) {
                                      final step = steps[index];
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _BrandScreenMockup(step: step),
                                          const SizedBox(height: 12),
                                          Text(
                                            step.title,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                          const SizedBox(height: 4),
                                          Expanded(
                                            child: Text(
                                              step.description,
                                              style: TextStyle(
                                                fontSize: 13,
                                                height: 1.35,
                                                color: colors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: List<Widget>.generate(
                                    steps.length,
                                    (int i) {
                                      final active = i == _carouselPage;
                                      return AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 220,
                                        ),
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        width: active ? 22 : 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? scheme.primary
                                              : colors.border,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onCompleted != null)
                    Material(
                      color: scheme.surface,
                      elevation: 6,
                      shadowColor: Colors.black.withValues(alpha: 0.14),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: FilledButton(
                          onPressed: widget.onCompleted,
                          child: const Text('Empezar a manejar'),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _BrandScreenMockup extends StatelessWidget {
  const _BrandScreenMockup({required this.step});

  final _BrandVisualStep step;

  @override
  Widget build(BuildContext context) {
    final assetPath = step.assetPath;
    if (assetPath == null) {
      return _buildVectorMockup(context);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Image.asset(
        assetPath,
        height: 162,
        width: double.infinity,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) =>
            _buildVectorMockup(context),
      ),
    );
  }

  Widget _buildVectorMockup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.taxiyaColors;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.phone_android_rounded,
                size: 16,
                color: scheme.secondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  step.screenHeader,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            step.menuPath,
            style: TextStyle(fontSize: 11, color: colors.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.primary, width: 1.5),
            ),
            child: Row(
              children: [
                Icon(
                  step.isToggleStyle
                      ? Icons.toggle_on_rounded
                      : Icons.radio_button_checked_rounded,
                  color: colors.success,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    step.primaryRowLabel,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: colors.success.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    step.primaryRowValue,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: colors.success,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  step.isToggleStyle
                      ? Icons.remove_circle_outline_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: colors.textSecondary,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    step.secondaryRowLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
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
