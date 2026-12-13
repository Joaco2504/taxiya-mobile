import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:taxiya_core/taxiya_core.dart';

import '../../providers/passenger_providers.dart';

/// Historial de viajes completados con reporte rápido de objetos olvidados dentro de las 24 hs.
class PassengerTripHistoryScreen extends ConsumerWidget {
  const PassengerTripHistoryScreen({
    super.key,
    required this.profile,
    required this.localityName,
    @visibleForTesting this.tripsOverride,
    @visibleForTesting this.nowOverride,
    @visibleForTesting this.repositoryOverride,
  });

  final Profile profile;
  final String localityName;

  @visibleForTesting
  final List<Trip>? tripsOverride;

  @visibleForTesting
  final DateTime? nowOverride;

  @visibleForTesting
  final TaxiyaRepository? repositoryOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.taxiyaColors;
    final asyncTrips = tripsOverride != null
        ? AsyncData<List<Trip>>(tripsOverride!)
        : ref.watch(passengerCompletedTripsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Historial de viajes')),
      body: SafeArea(
        child: asyncTrips.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'No pudimos cargar tu historial ahora.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () =>
                        ref.invalidate(passengerCompletedTripsProvider),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          ),
          data: (List<Trip> trips) {
            if (trips.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.history_rounded,
                        size: 48,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Todavía no completaste viajes en TaxiYa.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Cuando termines un recorrido vas a verlo acá y vas a poder avisar si te olvidaste algo en el auto.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
              );
            }

            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(passengerCompletedTripsProvider);
                await ref.read(passengerCompletedTripsProvider.future);
              },
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: trips.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (BuildContext context, int index) {
                  final trip = trips[index];
                  final canReportLost = trip.isEligibleForLostItemReport(
                    nowOverride,
                  );
                  final whenLabel = TaxiyaDateUtils.formatDateTimeAr(
                    context,
                    trip.completedAt ?? trip.createdAt,
                  );

                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.success.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  'Finalizado',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: colors.success,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  whenLabel,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Salida: ${trip.originAddress ?? 'Punto marcado'}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (trip.destAddress != null &&
                              trip.destAddress!.trim().isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              'Destino: ${trip.destAddress}',
                              style: TextStyle(color: colors.textSecondary),
                            ),
                          ],
                          if (trip.hasThirdPartyRider) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Viajó: ${trip.riderName!.trim()}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.secondary,
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          if (canReportLost)
                            OutlinedButton.icon(
                              onPressed: () {
                                showLostItemReportSheet(
                                  context: context,
                                  repo:
                                      repositoryOverride ??
                                      ref.read(taxiyaRepositoryProvider),
                                  profile: profile,
                                  trip: trip,
                                  localityName: localityName,
                                );
                              },
                              icon: const Icon(
                                Icons.inventory_2_outlined,
                                size: 18,
                              ),
                              label: const Text('Olvidé algo en este auto'),
                            )
                          else
                            Text(
                              'El aviso rápido por objetos olvidados vence a las 24 hs de finalizado el viaje.',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Abre un modal para denunciar un objeto olvidado vinculado a un viaje finalizado < 24 hs.
Future<void> showLostItemReportSheet({
  required BuildContext context,
  required TaxiyaRepository repo,
  required Profile profile,
  required Trip trip,
  required String localityName,
  @visibleForTesting Future<bool> Function(Uri uri)? urlLauncherOverride,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _LostItemReportSheetBody(
      repo: repo,
      profile: profile,
      trip: trip,
      localityName: localityName,
      urlLauncherOverride: urlLauncherOverride,
    ),
  );
}

class _LostItemReportSheetBody extends StatefulWidget {
  const _LostItemReportSheetBody({
    required this.repo,
    required this.profile,
    required this.trip,
    required this.localityName,
    this.urlLauncherOverride,
  });

  final TaxiyaRepository repo;
  final Profile profile;
  final Trip trip;
  final String localityName;
  final Future<bool> Function(Uri uri)? urlLauncherOverride;

  @override
  State<_LostItemReportSheetBody> createState() =>
      _LostItemReportSheetBodyState();
}

class _LostItemReportSheetBodyState extends State<_LostItemReportSheetBody> {
  final _itemCtrl = TextEditingController();
  DriverPublicSummary? _driverSummary;
  bool _saving = false;
  bool _submitted = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    final driverId = widget.trip.driverId;
    if (driverId != null && driverId.trim().isNotEmpty) {
      unawaited(_loadDriver(driverId));
    }
  }

  Future<void> _loadDriver(String driverId) async {
    try {
      final summary = await widget.repo.fetchDriverAssignedSummary(driverId);
      if (mounted) setState(() => _driverSummary = summary);
    } catch (_) {
      // Si no hay señal, igual permitimos registrar el reclamo o mandar soporte.
    }
  }

  @override
  void dispose() {
    _itemCtrl.dispose();
    super.dispose();
  }

  String _buildMessageBody() {
    final when = TaxiyaDateUtils.formatDateTimeAr(
      context,
      widget.trip.completedAt ?? widget.trip.createdAt,
    );
    final driverName = _driverSummary?.displayName ?? 'Chofer asignado';
    final plate = _driverSummary != null && _driverSummary!.showPlatePublic
        ? (_driverSummary!.plateNumber ?? _driverSummary!.visiblePlateLabel)
        : 'A verificar en sistema';
    final item = _itemCtrl.text.trim();

    return 'Hola, me olvidé algo en un viaje de TaxiYa ($when).\n'
        'Localidad: ${widget.localityName}\n'
        'Salida: ${widget.trip.originAddress ?? 'Punto marcado'}\n'
        '${widget.trip.destAddress?.isNotEmpty == true ? 'Destino: ${widget.trip.destAddress}\n' : ''}'
        'Chofer: $driverName · Patente: $plate\n'
        'Objeto olvidado: $item\n'
        'ID de viaje: ${widget.trip.id}';
  }

  Future<void> _submitTicket() async {
    final raw = _itemCtrl.text.trim();
    if (raw.length < 4) {
      setState(() {
        _errorMsg = 'Describí brevemente qué te olvidaste para poder ubicarlo.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _errorMsg = null;
    });

    try {
      await widget.repo.createSupportTicket(
        userId: widget.profile.id,
        tripId: widget.trip.id,
        localityId: widget.trip.localityId ?? widget.profile.localityId,
        category: 'Objeto olvidado',
        description: _buildMessageBody(),
        isEmergency: false,
      );
      if (mounted) {
        setState(() {
          _saving = false;
          _submitted = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorMsg =
              'No pudimos guardar el reclamo porque falta conexión. Probá enviando el mensaje por WhatsApp abajo.';
        });
      }
    }
  }

  Future<void> _openWhatsApp({String? phoneDigits}) async {
    final msg = _buildMessageBody();
    final uri = TaxiyaExternalLauncher.buildWhatsAppUri(
      phoneDigits: phoneDigits,
      message: msg,
    );
    if (widget.urlLauncherOverride != null) {
      await widget.urlLauncherOverride!(uri);
      return;
    }
    final ok = await TaxiyaExternalLauncher.openWhatsAppMessage(
      phoneDigits: phoneDigits,
      message: msg,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No pudimos abrir WhatsApp desde acá.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final hasDriverPhone = _driverSummary?.phone?.trim().isNotEmpty == true;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Olvidé algo en este auto',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Salida: ${widget.trip.originAddress ?? 'Punto marcado'}',
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
            if (_driverSummary != null)
              Text(
                'Chofer: ${_driverSummary!.displayName} · ${_driverSummary!.visiblePlateLabel}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.textSecondary,
                ),
              ),
            const SizedBox(height: 14),
            TextField(
              controller: _itemCtrl,
              enabled: !_submitted && !_saving,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: '¿Qué olvidaste en el auto?',
                hintText: 'Ej: Una mochila azul o el celular en el asiento',
              ),
            ),
            if (_errorMsg != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorMsg!,
                style: TextStyle(
                  color: colors.error,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (_submitted) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.success),
                ),
                child: Text(
                  'Reporte registrado en TaxiYa. Podés mandar este mensaje directo al chofer o a soporte:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.success,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (!_submitted)
              FilledButton(
                onPressed: _saving ? null : _submitTicket,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Text('Enviar reporte'),
              ),
            if (_submitted || _errorMsg != null) ...[
              if (hasDriverPhone) ...[
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () =>
                      _openWhatsApp(phoneDigits: _driverSummary!.phone),
                  icon: const Icon(Icons.chat_rounded),
                  label: const Text('Escribir al chofer por WhatsApp'),
                ),
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _openWhatsApp(
                  phoneDigits: TaxiyaEnv.supportWhatsAppNumber,
                ),
                icon: const Icon(Icons.support_agent_rounded),
                label: const Text('Escribir a soporte TaxiYa'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
