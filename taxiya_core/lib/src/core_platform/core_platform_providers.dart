import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/taxiya_models.dart';
import '../providers/core_providers.dart';
import 'core_platform_helpers.dart';
import 'core_platform_models.dart';
import 'core_platform_service.dart';

/// Configuración activa de la aplicación móvil de TaxiYa (`taxiya_pasajeros` o
/// `taxiya_conductores`). Debe sobrescribirse en el `ProviderScope` raíz de cada app.
final coreAppConfigProvider = Provider<CoreAppConfig>((Ref ref) {
  return CoreAppConfig.pasajeros;
});

/// Servicio compartido parametrizado por `appId` para `core.record_activity`,
/// `core.device_tokens`, `core.get_active_banner` y `core.track_ad_event`.
final corePlatformServiceProvider = Provider<CorePlatformService>((Ref ref) {
  final config = ref.watch(coreAppConfigProvider);
  final client = ref.watch(supabaseClientProvider);
  final service = CorePlatformService(config: config, client: client);
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

/// Notifier reactivo del estado de gate remoto evaluado desde `core.record_activity`.
class CoreGateStateNotifier extends Notifier<CoreAppGateState> {
  @override
  CoreAppGateState build() => const CoreAppGateState.allowed();

  Future<CoreAppGateState> checkActivity({
    String? localityIdOrName,
    Iterable<Locality> localities = const <Locality>[],
    bool force = false,
  }) async {
    final service = ref.read(corePlatformServiceProvider);
    final outcome = await service.recordActivity(
      localityIdOrName: localityIdOrName,
      localities: localities,
      force: force,
    );
    if (outcome != null && !outcome.skippedByThrottle) {
      state = outcome.gateState;
      return outcome.gateState;
    }
    return state;
  }

  void setGateState(CoreAppGateState next) {
    state = next;
  }

  void reset() {
    state = const CoreAppGateState.allowed();
  }
}

final coreGateStateProvider =
    NotifierProvider<CoreGateStateNotifier, CoreAppGateState>(
      CoreGateStateNotifier.new,
    );

/// Consulta el banner activo unificado desde `core.get_active_banner`.
final coreActiveBannerProvider =
    FutureProvider.family<CoreBannerFetchResult, CoreBannerQuery>((
      Ref ref,
      CoreBannerQuery query,
    ) {
      final service = ref.watch(corePlatformServiceProvider);
      final cache = ref.watch(hiveCacheProvider);
      return service.fetchActiveBanner(
        localityIdOrName: query.localitySlug,
        placement: query.placement,
        cache: cache,
      );
    });
