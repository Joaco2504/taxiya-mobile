import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/taxiya_models.dart';
import '../providers/core_providers.dart';
import 'core_gate_screen.dart';
import 'core_platform_helpers.dart';
import 'core_platform_providers.dart';

/// Contenedor compartido del ciclo de vida del esquema `core` para las apps de
/// TaxiYa (`taxiya_pasajeros` y `taxiya_conductores`):
/// - Ejecuta `core.record_activity` al iniciar con sesión activa y al volver del
///   segundo plano (con throttle de 15 minutos).
/// - Sincroniza el token FCM real en `core.device_tokens` y `taxiya.profiles.fcm_token`.
/// - Evalúa los gates remotos respetando la regla de seguridad: nunca interrumpe
///   un viaje activo (`accepted`, `arriving`, `in_door`, `in_progress`, `waiting`,
///   `waiting_return`) con mantenimiento o actualización obligatoria; los difiere
///   hasta que el viaje termine.
class CorePlatformLifecycleHost extends ConsumerStatefulWidget {
  const CorePlatformLifecycleHost({
    super.key,
    required this.child,
    this.profile,
    this.activeTrip,
    this.onBeforeSignOut,
  });

  final Widget child;
  final Profile? profile;
  final Trip? activeTrip;
  final Future<void> Function()? onBeforeSignOut;

  @override
  ConsumerState<CorePlatformLifecycleHost> createState() =>
      _CorePlatformLifecycleHostState();
}

class _CorePlatformLifecycleHostState
    extends ConsumerState<CorePlatformLifecycleHost>
    with WidgetsBindingObserver {
  String? _syncedUserId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncForCurrentUser();
    });
  }

  @override
  void didUpdateWidget(covariant CorePlatformLifecycleHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile?.id != widget.profile?.id ||
        oldWidget.profile?.localityId != widget.profile?.localityId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncForCurrentUser();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_runActivityCheck());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  List<Locality> _resolveKnownLocalities() {
    final loaded = ref.read(localitiesProvider).value;
    if (loaded != null && loaded.isNotEmpty) return loaded;
    try {
      return ref.read(hiveCacheProvider).loadLocalities();
    } catch (_) {
      return const <Locality>[];
    }
  }

  String? _resolveProfileLocalityId() {
    final direct = widget.profile?.localityId;
    if (direct != null && direct.trim().isNotEmpty) return direct;
    try {
      return ref.read(hiveCacheProvider).loadProfile()?.localityId;
    } catch (_) {
      return null;
    }
  }

  String? _resolveLocalityDisplayName() {
    final localityId = _resolveProfileLocalityId();
    if (localityId == null || localityId.isEmpty) return null;
    for (final locality in _resolveKnownLocalities()) {
      if (locality.id == localityId) return locality.name;
    }
    return null;
  }

  void _syncForCurrentUser() {
    final user = ref.read(authStateStreamProvider).value;
    if (user == null) {
      if (_syncedUserId != null) {
        _syncedUserId = null;
        ref.read(corePlatformServiceProvider).resetSessionState();
        ref.read(coreGateStateProvider.notifier).reset();
      }
      return;
    }

    final isNewSession = _syncedUserId != user.id;
    _syncedUserId = user.id;

    unawaited(_runActivityCheck());
    if (isNewSession) {
      unawaited(
        ref
            .read(corePlatformServiceProvider)
            .syncFcmToken(userId: user.id, requestPermission: true),
      );
    }
  }

  Future<void> _runActivityCheck({bool force = false}) async {
    if (!mounted) return;
    final user = ref.read(authStateStreamProvider).value;
    if (user == null) return;

    await ref
        .read(coreGateStateProvider.notifier)
        .checkActivity(
          localityIdOrName: _resolveProfileLocalityId(),
          localities: _resolveKnownLocalities(),
          force: force,
        );
  }

  Future<void> _handleSignOut() async {
    final service = ref.read(corePlatformServiceProvider);
    final cache = ref.read(hiveCacheProvider);
    await service.signOutCleanly(
      cache: cache,
      beforeSignOut: widget.onBeforeSignOut,
    );
    if (mounted) {
      ref.read(coreGateStateProvider.notifier).reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateStreamProvider).value;
    final config = ref.watch(coreAppConfigProvider);
    final gateState = ref.watch(coreGateStateProvider);

    // Escucha cambios de sesión en vivo para disparar registro de actividad y FCM.
    ref.listen(authStateStreamProvider, (_, next) {
      final nextUser = next.value;
      if (nextUser == null) {
        _syncedUserId = null;
        ref.read(corePlatformServiceProvider).resetSessionState();
        ref.read(coreGateStateProvider.notifier).reset();
      } else if (_syncedUserId != nextUser.id) {
        _syncedUserId = nextUser.id;
        unawaited(_runActivityCheck());
        unawaited(
          ref
              .read(corePlatformServiceProvider)
              .syncFcmToken(userId: nextUser.id, requestPermission: true),
        );
      }
    });

    if (user == null || !gateState.isBlocked) {
      return widget.child;
    }

    final hasActiveTripInProgress = CoreTripSafetyHelper.shouldDeferGateForTrip(
      widget.activeTrip,
    );
    if (gateState.deferDuringActiveTrip && hasActiveTripInProgress) {
      return widget.child;
    }

    return CoreGateScreen(
      config: config,
      gateState: gateState,
      userId: user.id,
      localityName: _resolveLocalityDisplayName(),
      onRetry: () => _runActivityCheck(force: true),
      onSignOut: _handleSignOut,
    );
  }
}
