import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:taxiya_core/taxiya_core.dart';

import 'driver_taximeter_controller.dart';

/// Taxímetro digital privado opcional (solo local en el teléfono del conductor).
class DriverTaximeterScreen extends ConsumerStatefulWidget {
  const DriverTaximeterScreen({super.key});

  @override
  ConsumerState<DriverTaximeterScreen> createState() =>
      _DriverTaximeterScreenState();
}

class _DriverTaximeterScreenState extends ConsumerState<DriverTaximeterScreen> {
  final _baseCtrl = TextEditingController();
  final _per100mCtrl = TextEditingController();
  final _waitMinCtrl = TextEditingController();
  bool _syncedControllers = false;

  @override
  void dispose() {
    _baseCtrl.dispose();
    _per100mCtrl.dispose();
    _waitMinCtrl.dispose();
    super.dispose();
  }

  void _syncInitialControllers(DriverTaximeterState state) {
    if (_syncedControllers) return;
    _syncedControllers = true;
    _baseCtrl.text = _formatInputNumber(state.baseFareArs);
    _per100mCtrl.text = _formatInputNumber(state.per100mArs);
    _waitMinCtrl.text = _formatInputNumber(state.perWaitMinuteArs);
  }

  String _formatInputNumber(double value) {
    if (value == 0) return '0';
    return value == value.roundToDouble()
        ? value.round().toString()
        : value.toStringAsFixed(2);
  }

  double _parseInput(TextEditingController ctrl) {
    final normalized = ctrl.text.trim().replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0.0;
  }

  Future<void> _saveRates() async {
    FocusScope.of(context).unfocus();
    await ref
        .read(driverTaximeterProvider.notifier)
        .updateRates(
          baseFare: _parseInput(_baseCtrl),
          per100m: _parseInput(_per100mCtrl),
          perWaitMinute: _parseInput(_waitMinCtrl),
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Valores locales guardados en tu teléfono.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final meter = ref.watch(driverTaximeterProvider);
    final notifier = ref.read(driverTaximeterProvider.notifier);
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    _syncInitialControllers(meter);

    final statusLabel = !meter.isRunning
        ? 'Detenido'
        : (meter.isPaused ? 'En pausa' : 'En marcha');
    final statusColor = !meter.isRunning
        ? colors.textSecondary
        : (meter.isPaused ? colors.warning : colors.success);

    return Scaffold(
      appBar: AppBar(title: const Text('Taxímetro de referencia')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.warning.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.warning, width: 1.5),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, color: colors.warning),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Herramienta referencial de uso interno. Respetá las tarifas oficiales vigentes de tu municipio',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: colors.warning,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: statusColor,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          DriverTaximeterState.formatDuration(
                            meter.elapsedSeconds,
                          ),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        DriverTaximeterState.formatArs(meter.totalArs),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w900,
                          color: scheme.primary,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _MeterMetricBox(
                            label: 'Recorrido y fichas',
                            value:
                                '${(meter.distanceMeters / 1000).toStringAsFixed(2)} km · ${meter.fichasCount} fichas',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _MeterMetricBox(
                            label: 'Espera acumulada',
                            value: DriverTaximeterState.formatDuration(
                              meter.waitSeconds,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (meter.lastError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        meter.lastError!,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: colors.warning,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (!meter.isRunning)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.success,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => notifier.start(),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Iniciar conteo'),
                      )
                    else if (meter.isPaused)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.success,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => notifier.resume(),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Reanudar conteo'),
                      )
                    else
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.warning,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: notifier.pause,
                        icon: const Icon(Icons.pause_rounded),
                        label: const Text('Pausar conteo'),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (meter.isRunning && !meter.isPaused) ...[
                          Expanded(
                            child: FilterChip(
                              selected: meter.isWaitingManual,
                              label: const Text('Contar espera'),
                              avatar: const Icon(
                                Icons.hourglass_bottom_rounded,
                                size: 17,
                              ),
                              onSelected: (_) => notifier.toggleManualWait(),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                (meter.isRunning ||
                                    meter.isPaused ||
                                    meter.distanceMeters > 0 ||
                                    meter.elapsedSeconds > 0)
                                ? notifier.reset
                                : null,
                            icon: const Icon(Icons.restart_alt_rounded),
                            label: const Text('Reiniciar'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Valores de ordenanza local',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Estos importes quedan guardados solo en tu teléfono y nunca se muestran al pasajero.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _baseCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: r'Bajada de bandera ($)',
                        hintText: 'Ej: 1500',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _per100mCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: r'Ficha / cuadra cada 100 metros ($)',
                        hintText: 'Ej: 150',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _waitMinCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: r'Minuto de espera ($)',
                        hintText: 'Ej: 150',
                      ),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: _saveRates,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Guardar tarifas locales'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MeterMetricBox extends StatelessWidget {
  const _MeterMetricBox({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
