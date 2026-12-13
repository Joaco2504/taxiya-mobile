import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/taxiya_models.dart';
import '../repositories/taxiya_repository.dart';
import '../services/hive_cache_service.dart';
import '../services/revenuecat_service.dart';
import '../theme/taxiya_theme.dart';
import '../utils/taxiya_sound_generator.dart';

/// Proveedor del servicio de caché offline con Hive.
final hiveCacheProvider = Provider<HiveCacheService>((Ref ref) {
  return const HiveCacheService();
});

/// Proveedor del cliente Supabase ya configurado en el esquema `taxiya`.
final supabaseClientProvider = Provider<SupabaseClient>((Ref ref) {
  return Supabase.instance.client;
});

/// Proveedor del repositorio principal de TaxiYa.
final taxiyaRepositoryProvider = Provider<TaxiyaRepository>((Ref ref) {
  return TaxiyaRepository(
    client: ref.watch(supabaseClientProvider),
    cache: ref.watch(hiveCacheProvider),
  );
});

/// Emite el usuario autenticado en tiempo real cada vez que cambia la sesión.
final authStateStreamProvider = StreamProvider<User?>((Ref ref) async* {
  final client = ref.watch(supabaseClientProvider);
  yield client.auth.currentUser;
  await for (final authState in client.auth.onAuthStateChange) {
    yield authState.session?.user ?? client.auth.currentUser;
  }
});

/// Flujo en tiempo real del perfil del usuario actual en `taxiya.profiles`.
final currentProfileProvider = StreamProvider<Profile?>((Ref ref) {
  final userAsync = ref.watch(authStateStreamProvider);
  final user = userAsync.value;
  if (user == null) {
    return Stream<Profile?>.value(null);
  }
  final repo = ref.watch(taxiyaRepositoryProvider);
  return repo.watchProfile(user.id);
});

/// Localidades activas (Belén, Andalgalá) con fallback a Hive si no hay señal.
final localitiesProvider = FutureProvider<List<Locality>>((Ref ref) {
  return ref.watch(taxiyaRepositoryProvider).fetchLocalities();
});

/// Empresas de taxi activas registradas en `taxiya.taxi_companies`.
final taxiCompaniesProvider = FutureProvider<List<TaxiCompany>>((Ref ref) {
  return ref.watch(taxiyaRepositoryProvider).fetchCompanies();
});

/// Notifier del tema seleccionado (Claro, Oscuro o Sistema), persistido en Hive.
class TaxiyaThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final cache = ref.watch(hiveCacheProvider);
    return TaxiyaTheme.themeModeFromString(cache.themeMode);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final cache = ref.read(hiveCacheProvider);
    await cache.setThemeMode(TaxiyaTheme.themeModeToString(mode));

    final client = ref.read(supabaseClientProvider);
    final user = client.auth.currentUser;
    if (user != null) {
      try {
        await ref.read(taxiyaRepositoryProvider).updateProfileFields(
          user.id,
          <String, dynamic>{'theme_mode': TaxiyaTheme.themeModeToString(mode)},
        );
      } catch (_) {
        // Si no hay señal 4G en ese instante, queda guardado localmente en Hive.
      }
    }
  }
}

final themeModeProvider = NotifierProvider<TaxiyaThemeModeNotifier, ThemeMode>(
  TaxiyaThemeModeNotifier.new,
);

/// Servicio de suscripciones RevenueCat + respaldo Sandbox.
final subscriptionServiceProvider = Provider<TaxiyaSubscriptionService>((
  Ref ref,
) {
  return const TaxiyaSubscriptionService();
});

/// Taxistas favoritos guardados por un pasajero Premium.
final favoriteDriversProvider =
    FutureProvider.family<List<FavoriteDriverEntry>, String>((
      Ref ref,
      String passengerId,
    ) {
      return ref
          .watch(taxiyaRepositoryProvider)
          .fetchFavoriteDrivers(passengerId);
    });

/// Zonas de alta demanda y horarios pico en una localidad (Conductores Premium / Diamante).
final localityHeatAnalyticsProvider =
    FutureProvider.family<DriverHeatAnalytics, String>((
      Ref ref,
      String localityId,
    ) {
      return ref
          .watch(taxiyaRepositoryProvider)
          .fetchLocalityDemandAnalytics(localityId);
    });

/// Tono seleccionado por el chofer para pedidos entrantes, persistido en Hive.
class DriverSoundPresetNotifier extends Notifier<DriverOrderSoundPreset> {
  @override
  DriverOrderSoundPreset build() {
    final cache = ref.watch(hiveCacheProvider);
    return DriverOrderSoundPreset.fromCode(cache.driverOrderSoundPreset);
  }

  Future<void> setPreset(DriverOrderSoundPreset preset) async {
    state = preset;
    await ref.read(hiveCacheProvider).setDriverOrderSoundPreset(preset.code);
  }
}

final driverSoundPresetProvider =
    NotifierProvider<DriverSoundPresetNotifier, DriverOrderSoundPreset>(
      DriverSoundPresetNotifier.new,
    );

/// Modo simple (letra grande) para adultos mayores, persistido en Hive.
class SimpleModeNotifier extends Notifier<bool> {
  @override
  bool build() {
    return ref.watch(hiveCacheProvider).simpleMode;
  }

  Future<void> setSimpleMode(bool enabled) async {
    state = enabled;
    await ref.read(hiveCacheProvider).setSimpleMode(enabled);
  }
}

final simpleModeProvider = NotifierProvider<SimpleModeNotifier, bool>(
  SimpleModeNotifier.new,
);

/// Preferencia de lectura en voz alta de pedidos entrantes en Conductores.
class DriverTtsEnabledNotifier extends Notifier<bool> {
  @override
  bool build() {
    return ref.watch(hiveCacheProvider).driverTtsEnabled;
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await ref.read(hiveCacheProvider).setDriverTtsEnabled(enabled);
  }
}

final driverTtsEnabledProvider =
    NotifierProvider<DriverTtsEnabledNotifier, bool>(
      DriverTtsEnabledNotifier.new,
    );

/// Estado persistido de bienvenida visual (4 diapositivas + permisos) en Conductores.
class DriverWelcomeOnboardingNotifier extends Notifier<bool> {
  @override
  bool build() {
    return ref.watch(hiveCacheProvider).driverWelcomeOnboardingCompleted;
  }

  Future<void> setCompleted(bool completed) async {
    state = completed;
    await ref
        .read(hiveCacheProvider)
        .setDriverWelcomeOnboardingCompleted(completed);
  }
}

final driverWelcomeOnboardingProvider =
    NotifierProvider<DriverWelcomeOnboardingNotifier, bool>(
      DriverWelcomeOnboardingNotifier.new,
    );
