import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:taxiya_core/taxiya_core.dart';

import 'driver_taximeter_controller.dart';

/// Abre la hoja inferior para configurar los valores locales de ordenanza del taxímetro.
Future<void> showDriverTaximeterRatesSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final current = ref.read(driverTaximeterProvider);
  final saved = await showModalBottomSheet<Map<String, double>>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetCtx) =>
        _TaximeterRatesModalSheet(initialState: current),
  );
  if (saved == null || !context.mounted) return;
  await ref
      .read(driverTaximeterProvider.notifier)
      .updateRates(
        baseFare: saved['base'] ?? 0.0,
        per100m: saved['per100m'] ?? 0.0,
        perWaitMinute: saved['waitMin'] ?? 0.0,
      );
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Valores locales guardados en tu teléfono.'),
      ),
    );
  }
}

class _TaximeterRatesModalSheet extends StatefulWidget {
  const _TaximeterRatesModalSheet({required this.initialState});

  final DriverTaximeterState initialState;

  @override
  State<_TaximeterRatesModalSheet> createState() =>
      _TaximeterRatesModalSheetState();
}

String _formatTaximeterInputNumber(double value) {
  if (value == 0) return '0';
  return value == value.roundToDouble()
      ? value.round().toString()
      : value.toStringAsFixed(2);
}

class _TaximeterRatesModalSheetState extends State<_TaximeterRatesModalSheet> {
  late final TextEditingController _baseCtrl;
  late final TextEditingController _per100mCtrl;
  late final TextEditingController _waitMinCtrl;

  double _parseInput(TextEditingController ctrl) {
    final normalized = ctrl.text.trim().replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0.0;
  }

  @override
  void initState() {
    super.initState();
    _baseCtrl = TextEditingController(
      text: _formatTaximeterInputNumber(widget.initialState.baseFareArs),
    );
    _per100mCtrl = TextEditingController(
      text: _formatTaximeterInputNumber(widget.initialState.per100mArs),
    );
    _waitMinCtrl = TextEditingController(
      text: _formatTaximeterInputNumber(widget.initialState.perWaitMinuteArs),
    );
  }

  @override
  void dispose() {
    _baseCtrl.dispose();
    _per100mCtrl.dispose();
    _waitMinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final colors = context.taxiyaColors;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Valores de ordenanza local',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Estos importes quedan guardados solo en tu teléfono y nunca se muestran al pasajero.',
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _baseCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: r'Bajada de bandera ($)',
                hintText: 'Ej: 1500',
                prefixIcon: Icon(Icons.flag_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _per100mCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: r'Ficha cada 100 metros ($)',
                hintText: 'Ej: 150',
                prefixIcon: Icon(Icons.straighten_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _waitMinCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: r'Minuto de espera ($)',
                hintText: 'Ej: 150',
                prefixIcon: Icon(Icons.hourglass_bottom_rounded),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).pop(<String, double>{
                  'base': _parseInput(_baseCtrl),
                  'per100m': _parseInput(_per100mCtrl),
                  'waitMin': _parseInput(_waitMinCtrl),
                });
              },
              icon: const Icon(Icons.save_outlined),
              label: const Text('Guardar tarifas locales'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cápsula digital flotante oscura superpuesta en la zona superior del mapa
/// para controlar el taxímetro local sin perder de vista la ruta ni el GPS.
class DriverFloatingTaximeterOverlay extends ConsumerWidget {
  const DriverFloatingTaximeterOverlay({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meter = ref.watch(driverTaximeterProvider);
    final notifier = ref.read(driverTaximeterProvider.notifier);

    final statusLabel = !meter.isRunning
        ? 'DETENIDO'
        : (meter.isPaused ? 'EN PAUSA' : 'EN MARCHA');
    final statusColor = !meter.isRunning
        ? const Color(0xFF94A3B8)
        : (meter.isPaused
              ? TaxiyaColors.darkWarning
              : TaxiyaColors.darkSuccess);
    final canReset =
        meter.isRunning ||
        meter.isPaused ||
        meter.distanceMeters > 0 ||
        meter.elapsedSeconds > 0;
    final kmText = (meter.distanceMeters / 1000).toStringAsFixed(2);
    final waitText = DriverTaximeterState.formatDuration(meter.waitSeconds);

    return Material(
      color: const Color(0xFF0B0F19),
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF263147), width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  DriverTaximeterState.formatDuration(meter.elapsedSeconds),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFCBD5E1),
                    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  tooltip: 'Configurar tarifas locales',
                  icon: const Icon(
                    Icons.settings_rounded,
                    size: 19,
                    color: Color(0xFFCBD5E1),
                  ),
                  onPressed: () =>
                      unawaited(showDriverTaximeterRatesSheet(context, ref)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  tooltip: 'Cerrar taxímetro',
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: Color(0xFFCBD5E1),
                  ),
                  onPressed: onClose,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      DriverTaximeterState.formatArs(meter.totalArs),
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFFF59E0B),
                        fontFeatures: <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$kmText km · ${meter.fichasCount} fichas',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFF1F5F9),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Espera: $waitText',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 40,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFF59E0B),
                        foregroundColor: const Color(0xFF0F172A),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 40),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        if (!meter.isRunning) {
                          unawaited(notifier.start());
                        } else if (meter.isPaused) {
                          unawaited(notifier.resume());
                        } else {
                          notifier.pause();
                        }
                      },
                      icon: Icon(
                        !meter.isRunning || meter.isPaused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        size: 20,
                      ),
                      label: Text(
                        !meter.isRunning
                            ? 'Iniciar'
                            : (meter.isPaused ? 'Reanudar' : 'Pausar'),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFE2E8F0),
                        side: const BorderSide(color: Color(0xFF334155)),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 40),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: canReset ? notifier.reset : null,
                      icon: const Icon(Icons.restart_alt_rounded, size: 18),
                      label: const Text(
                        'Reiniciar',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Taxímetro digital privado opcional (solo local en el teléfono del conductor).
/// Estética de reloj/tablero digital de taxi de alto contraste.
class DriverTaximeterScreen extends ConsumerStatefulWidget {
  const DriverTaximeterScreen({super.key});

  @override
  ConsumerState<DriverTaximeterScreen> createState() =>
      _DriverTaximeterScreenState();
}

class _DriverTaximeterScreenState extends ConsumerState<DriverTaximeterScreen> {
  Future<void> _openRatesModal() => showDriverTaximeterRatesSheet(context, ref);

  @override
  Widget build(BuildContext context) {
    final meter = ref.watch(driverTaximeterProvider);
    final notifier = ref.read(driverTaximeterProvider.notifier);
    final colors = context.taxiyaColors;

    final statusLabel = !meter.isRunning
        ? 'DETENIDO'
        : (meter.isPaused ? 'EN PAUSA' : 'EN MARCHA');
    final statusColor = !meter.isRunning
        ? const Color(0xFF94A3B8)
        : (meter.isPaused
              ? TaxiyaColors.darkWarning
              : TaxiyaColors.darkSuccess);

    final hasConfiguredRates =
        meter.baseFareArs > 0 ||
        meter.per100mArs > 0 ||
        meter.perWaitMinuteArs > 0;
    final canReset =
        meter.isRunning ||
        meter.isPaused ||
        meter.distanceMeters > 0 ||
        meter.elapsedSeconds > 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Taxímetro de referencia'),
        actions: [
          IconButton(
            tooltip: 'Configurar tarifas locales',
            icon: const Icon(Icons.settings_rounded),
            onPressed: () => unawaited(_openRatesModal()),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.warning.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: colors.warning,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Herramienta referencial de uso interno. Respetá las tarifas oficiales vigentes de tu municipio',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: colors.warning,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: SingleChildScrollView(
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B0F19),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: const Color(0xFF263147),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.24),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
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
                                color: statusColor.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: statusColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    statusLabel,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.8,
                                      color: statusColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Icon(
                              Icons.schedule_rounded,
                              size: 16,
                              color: const Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              DriverTaximeterState.formatDuration(
                                meter.elapsedSeconds,
                              ),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFF1F5F9),
                                fontFeatures: <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        const Text(
                          'IMPORTE REFERENCIAL',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 11.5,
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            DriverTaximeterState.formatArs(meter.totalArs),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 54,
                              fontWeight: FontWeight.w900,
                              color: TaxiyaColors.darkPrimary,
                              letterSpacing: 0.6,
                              fontFeatures: <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: _DigitalTelemetryTile(
                                label: 'RECORRIDO / FICHAS',
                                primaryValue:
                                    '${(meter.distanceMeters / 1000).toStringAsFixed(2)} km',
                                secondaryValue: '${meter.fichasCount} fichas',
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _DigitalTelemetryTile(
                                label: 'TIEMPO DE ESPERA',
                                primaryValue:
                                    DriverTaximeterState.formatDuration(
                                      meter.waitSeconds,
                                    ),
                                secondaryValue: meter.isWaitingManual
                                    ? 'Contando espera'
                                    : '${meter.billableWaitMinutes} min cobrables',
                              ),
                            ),
                          ],
                        ),
                        if (meter.lastError != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            meter.lastError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: TaxiyaColors.darkWarning,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => unawaited(_openRatesModal()),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF151C2C),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.tune_rounded,
                                  size: 17,
                                  color: Color(0xFF94A3B8),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    hasConfiguredRates
                                        ? 'Bajada ${_formatTaximeterInputNumber(meter.baseFareArs)} · 100m ${_formatTaximeterInputNumber(meter.per100mArs)} · Espera ${_formatTaximeterInputNumber(meter.perWaitMinuteArs)}/m'
                                        : 'Tocá acá o el engranaje para cargar tarifas locales',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFCBD5E1),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (meter.isRunning && !meter.isPaused) ...[
                Align(
                  alignment: Alignment.center,
                  child: FilterChip(
                    selected: meter.isWaitingManual,
                    label: const Text('Contar espera'),
                    avatar: const Icon(Icons.hourglass_bottom_rounded, size: 18),
                    onSelected: (_) => notifier.toggleManualWait(),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                height: 56,
                child: !meter.isRunning
                    ? FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.success,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () => notifier.start(),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Iniciar conteo'),
                      )
                    : meter.isPaused
                    ? FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.success,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () => notifier.resume(),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Reanudar conteo'),
                      )
                    : FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.warning,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: notifier.pause,
                        icon: const Icon(Icons.pause_rounded),
                        label: const Text('Pausar conteo'),
                      ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 56),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: canReset ? notifier.reset : null,
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Reiniciar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DigitalTelemetryTile extends StatelessWidget {
  const _DigitalTelemetryTile({
    required this.label,
    required this.primaryValue,
    required this.secondaryValue,
  });

  final String label;
  final String primaryValue;
  final String secondaryValue;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151C2C),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
              color: Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            primaryValue,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: Color(0xFFF1F5F9),
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            secondaryValue,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF38BDF8),
            ),
          ),
        ],
      ),
    );
  }
}
