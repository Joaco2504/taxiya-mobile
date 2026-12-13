import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:taxiya_core/taxiya_core.dart';

/// Formatea una hora entera (`0`..`23`) para el selector horario del mapa de calor.
String formatHeatHourLabel(int hour) =>
    '${hour.clamp(0, 23).toString().padLeft(2, '0')}:00';

/// Escala de color térmico (amarillo -> naranja -> rojo) según intensidad `[0, 1]`.
Color heatCircleColorForIntensity(double intensity) {
  final t = intensity.clamp(0.0, 1.0);
  if (t < 0.5) {
    return Color.lerp(
      const Color(0xFFFACC15),
      const Color(0xFFF97316),
      t * 2.0,
    )!;
  }
  return Color.lerp(
    const Color(0xFFF97316),
    const Color(0xFFEF4444),
    (t - 0.5) * 2.0,
  )!;
}

/// Pantalla de rendimiento local, horas conectado, Turno Nocturno,
/// y progreso de las 30 insignias (5 categorías × 6 niveles evolutivos).
class DriverPerformanceScreen extends ConsumerStatefulWidget {
  const DriverPerformanceScreen({
    super.key,
    required this.profile,
    required this.details,
  });

  final Profile profile;
  final DriverDetails details;

  @override
  ConsumerState<DriverPerformanceScreen> createState() =>
      _DriverPerformanceScreenState();
}

class _DriverPerformanceScreenState
    extends ConsumerState<DriverPerformanceScreen> {
  StatsPeriod _period = StatsPeriod.week;
  bool _loading = true;
  List<Trip> _trips = const <Trip>[];
  List<TripRating> _ratings = const <TripRating>[];
  Map<DriverBadgeCode, BadgeConfig> _badgeConfigs = BadgeConfig.defaultsMap();
  List<DriverBadge> _dbBadges = const <DriverBadge>[];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final repo = ref.read(taxiyaRepositoryProvider);
    try {
      final results = await Future.wait<dynamic>([
        repo.fetchDriverTripsHistory(widget.profile.id),
        repo.fetchDriverRatings(widget.profile.id),
        repo.fetchBadgeConfigs(widget.profile.localityId),
      ]);
      final trips = results[0] as List<Trip>;
      final ratings = results[1] as List<TripRating>;
      final configs = results[2] as Map<DriverBadgeCode, BadgeConfig>;

      final weekStart = DriverStatsCalculator.startOfPeriod(
        DateTime.now(),
        StatsPeriod.week,
      );
      final weekHours = ref
          .read(hiveCacheProvider)
          .calculateOnlineHoursSince(weekStart);
      final computed = DriverStatsCalculator.compute(
        driverId: widget.profile.id,
        period: StatsPeriod.week,
        trips: trips,
        ratings: ratings,
        onlineHoursInPeriod: weekHours,
        badgeConfigs: configs,
        profileRatingAvg: widget.details.ratingAvg,
      );

      final syncRes = await repo.syncProgressiveDriverBadges(
        driverId: widget.profile.id,
        progressByCode: computed.badgeProgress,
      );

      if (mounted) {
        setState(() {
          _trips = trips;
          _ratings = ratings;
          _badgeConfigs = configs;
          _dbBadges = syncRes.badges;
        });
        if (syncRes.levelUps.isNotEmpty) {
          final first = syncRes.levelUps.first;
          unawaited(TaxiyaSoundService().playChime());
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 6),
              content: Text(
                'Subiste a nivel ${first.newLevel.labelAr} en ${first.badgeCode.labelAr}.',
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.taxiyaColors;
    final cache = ref.watch(hiveCacheProvider);

    final periodStart = DriverStatsCalculator.startOfPeriod(
      DateTime.now(),
      _period,
    );
    final onlineHours = cache.calculateOnlineHoursSince(periodStart);
    final stats = DriverStatsCalculator.compute(
      driverId: widget.profile.id,
      period: _period,
      trips: _trips,
      ratings: _ratings,
      onlineHoursInPeriod: onlineHours,
      badgeConfigs: _badgeConfigs,
      profileRatingAvg: widget.details.ratingAvg,
    );

    final dbLevelByCode = <DriverBadgeCode, BadgeLevel>{
      for (final b in _dbBadges)
        if (b.isActive && b.badgeCode != null) b.badgeCode!: b.level,
    };

    var effectiveHighest = stats.highestBadgeLevel;
    for (final lvl in dbLevelByCode.values) {
      if (lvl.level > effectiveHighest.level) {
        effectiveHighest = lvl;
      }
    }

    // Zonas de demanda desbloqueables (Nivel 5 Diamante / Nivel 6 Obsidiana).
    final zoneCounts = <String, int>{};
    for (final trip in _trips.where((t) => t.status == TripStatus.completed)) {
      final zone = (trip.originAddress?.trim().isNotEmpty ?? false)
          ? trip.originAddress!.trim()
          : 'Zona céntrica';
      zoneCounts[zone] = (zoneCounts[zone] ?? 0) + 1;
    }
    final topZones = zoneCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Tu rendimiento y zonas'),
          actions: [
            IconButton(
              tooltip: 'Actualizar métricas',
              onPressed: () {
                _loadData();
                if (widget.profile.localityId != null) {
                  ref.invalidate(
                    localityHeatAnalyticsProvider(widget.profile.localityId!),
                  );
                }
              },
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(
                icon: Icon(Icons.emoji_events_outlined, size: 18),
                text: 'Insignias y metas',
              ),
              Tab(
                icon: Icon(Icons.local_fire_department_outlined, size: 18),
                text: 'Mapa de calor y zonas',
              ),
            ],
          ),
        ),
        body: _loading
            ? ListView(
                padding: const EdgeInsets.all(16),
                children: const [
                  TaxiyaSkeletonBox(height: 44, borderRadius: 12),
                  SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TaxiyaSkeletonBox(height: 118, borderRadius: 20),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: TaxiyaSkeletonBox(height: 118, borderRadius: 20),
                      ),
                    ],
                  ),
                  SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TaxiyaSkeletonBox(height: 118, borderRadius: 20),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: TaxiyaSkeletonBox(height: 118, borderRadius: 20),
                      ),
                    ],
                  ),
                  SizedBox(height: 18),
                  TaxiyaSkeletonBox(height: 160, borderRadius: 18),
                ],
              )
            : TabBarView(
                children: [
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      SegmentedButton<StatsPeriod>(
                        segments: StatsPeriod.values
                            .map(
                              (StatsPeriod p) => ButtonSegment<StatsPeriod>(
                                value: p,
                                label: Text(p.labelAr),
                              ),
                            )
                            .toList(),
                        selected: <StatsPeriod>{_period},
                        onSelectionChanged: (Set<StatsPeriod> sel) {
                          setState(() => _period = sel.first);
                        },
                      ),
                      const SizedBox(height: 14),
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 2,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 1.38,
                        children: [
                          _KpiTile(
                            label: 'Viajes completados',
                            value: '${stats.completedTrips}',
                            icon: Icons.check_circle_rounded,
                            accent: colors.success,
                          ),
                          _KpiTile(
                            label: 'Horas conectado',
                            value: '${stats.onlineHours.toStringAsFixed(1)} h',
                            icon: Icons.timer_rounded,
                            accent: scheme.secondary,
                          ),
                          _KpiTile(
                            label: 'Calificación',
                            value: stats.averageRating != null
                                ? stats.averageRating!.toStringAsFixed(1)
                                : 'Sin votos',
                            icon: Icons.star_rounded,
                            accent: scheme.primary,
                          ),
                          _KpiTile(
                            label:
                                'Turno Nocturno (${TaxiyaDateUtils.nightShiftRangeLabel(context)})',
                            value: '${stats.nightShiftTrips}',
                            icon: Icons.nightlight_round,
                            accent: const Color(0xFF6366F1),
                          ),
                        ],
                      ).animate().fadeIn(duration: 240.ms),
                      const SizedBox(height: 18),
                      Text(
                        'Recompensas activas (${effectiveHighest.labelAr})',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              _RewardRow(
                                title:
                                    'Niveles 1-2 (Madera / Cobre): insignia visible y +2 s de prioridad',
                                active: effectiveHighest.level >= 1,
                              ),
                              const Divider(height: 16),
                              _RewardRow(
                                title:
                                    'Niveles 3-4 (Plata / Oro): borde en tarjeta del pasajero y +5 s de prioridad',
                                active: effectiveHighest.level >= 3,
                              ),
                              const Divider(height: 16),
                              _RewardRow(
                                title:
                                    'Niveles 5-6 (Diamante / Obsidiana): borde especial, +8 s de prioridad y estadísticas Premium por 15 días',
                                active: effectiveHighest.level >= 5,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (effectiveHighest.grantsPremiumZoneStatsFor15Days &&
                          topZones.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Estadísticas avanzadas por zona (desbloqueo 15 días)',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                ...topZones.take(5).map((e) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            e.key,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        Text(
                                          '${e.value} viajes',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Text(
                        'Tus 5 categorías de insignias (6 niveles)',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Arrancás en Nivel 0 y evolucionás de Madera a Obsidiana en cada categoría.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...DriverBadgeCode.values.map((DriverBadgeCode code) {
                        final progress = stats.badgeProgress[code]!;
                        final dbLevel = dbLevelByCode[code] ?? BadgeLevel.none;
                        final currentLevel =
                            dbLevel.level > progress.currentLevel.level
                            ? dbLevel
                            : progress.currentLevel;
                        final accent = Color(
                          (currentLevel.isEarned
                                  ? currentLevel
                                  : BadgeLevel.madera)
                              .colorHex,
                        );

                        return _BadgeCategoryCard(
                          code: code,
                          progress: progress,
                          effectiveLevel: currentLevel,
                          accent: accent,
                        );
                      }),
                    ],
                  ),
                  _DriverHeatZonesTab(
                    localityId: widget.profile.localityId ?? '',
                    unlocked:
                        widget.profile.isPremium ||
                        effectiveHighest.grantsPremiumZoneStatsFor15Days,
                    isPremiumSubscriber: widget.profile.isPremium,
                    highestLevel: effectiveHighest,
                  ),
                ],
              ),
      ),
    );
  }
}

class _DriverHeatZonesTab extends ConsumerStatefulWidget {
  const _DriverHeatZonesTab({
    required this.localityId,
    required this.unlocked,
    required this.isPremiumSubscriber,
    required this.highestLevel,
  });

  final String localityId;
  final bool unlocked;
  final bool isPremiumSubscriber;
  final BadgeLevel highestLevel;

  @override
  ConsumerState<_DriverHeatZonesTab> createState() =>
      _DriverHeatZonesTabState();
}

class _DriverHeatZonesTabState extends ConsumerState<_DriverHeatZonesTab> {
  late int _selectedHour = DateTime.now().hour;
  final ScrollController _hourScrollCtrl = ScrollController();
  MapboxMap? _heatMap;
  CircleAnnotationManager? _heatCircleManager;
  bool? _lastHeatDarkStyle;
  DriverHeatAnalytics? _latestAnalytics;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelectedHour());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_heatMap != null && _lastHeatDarkStyle != isDark) {
      _lastHeatDarkStyle = isDark;
      unawaited(
        _heatMap!.loadStyleURI(
          isDark ? MapboxStyles.DARK : MapboxStyles.MAPBOX_STREETS,
        ),
      );
    }
  }

  @override
  void dispose() {
    _hourScrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToSelectedHour() {
    if (!_hourScrollCtrl.hasClients) return;
    final targetOffset = (_selectedHour * 76.0 - 96.0).clamp(
      0.0,
      _hourScrollCtrl.position.maxScrollExtent,
    );
    _hourScrollCtrl.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  GeoPoint _resolveLocalityCenter(WidgetRef ref) {
    final localities = ref.watch(localitiesProvider).value ?? const <Locality>[];
    for (final l in localities) {
      if (l.id == widget.localityId) return l.center;
    }
    return CatamarcaDefaults.belen;
  }

  Future<void> _onHeatMapCreated(MapboxMap map) async {
    _heatMap = map;
    _lastHeatDarkStyle = Theme.of(context).brightness == Brightness.dark;
    await Future.wait(<Future<void>>[
      map.scaleBar.updateSettings(ScaleBarSettings(enabled: false)),
      map.logo.updateSettings(LogoSettings(enabled: false)),
      map.attribution.updateSettings(AttributionSettings(enabled: false)),
    ]);
    _heatCircleManager = await map.annotations.createCircleAnnotationManager();
    final currentAnalytics = _latestAnalytics;
    if (currentAnalytics != null) {
      await _redrawHeatCircles(currentAnalytics);
    }
  }

  Future<void> _redrawHeatCircles(DriverHeatAnalytics analytics) async {
    final manager = _heatCircleManager;
    if (manager == null) return;
    await manager.deleteAll();

    final hourZones = analytics
        .zonesForHour(_selectedHour)
        .where((DriverDemandZoneStat z) => z.center != null)
        .toList();
    if (hourZones.isEmpty) return;

    final maxCount = hourZones
        .map((DriverDemandZoneStat z) => z.tripCount)
        .reduce(math.max);
    final options = <CircleAnnotationOptions>[];
    for (final z in hourZones) {
      final center = z.center!;
      final intensity = maxCount <= 0
          ? 0.25
          : (z.tripCount / maxCount).clamp(0.15, 1.0);
      final color = heatCircleColorForIntensity(intensity);
      final pt = Point(coordinates: Position(center.lng, center.lat));
      options.add(
        CircleAnnotationOptions(
          geometry: pt,
          circleRadius: 22.0 + intensity * 24.0,
          circleBlur: 0.72,
          circleOpacity: 0.44,
          circleColor: color.toARGB32(),
        ),
      );
      options.add(
        CircleAnnotationOptions(
          geometry: pt,
          circleRadius: 8.5 + intensity * 7.5,
          circleOpacity: 0.9,
          circleColor: color.toARGB32(),
          circleStrokeColor: Colors.white.toARGB32(),
          circleStrokeWidth: 1.6,
        ),
      );
    }
    await manager.createMulti(options);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!widget.unlocked) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.local_fire_department_rounded,
                      size: 36,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Mapa de calor y horarios pico',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    r'Descubrí en qué barrios, plazas y horarios hay más pedidos en tu localidad. Se desbloquea con Plan Premium ($ 3 USD/mes) o alcanzando Nivel 5 Diamante.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              const TaxiyaPlansScreen(role: TaxiyaRole.driver),
                        ),
                      );
                    },
                    icon: const Icon(Icons.workspace_premium_rounded),
                    label: const Text('Desbloquear con Plan Premium'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (widget.localityId.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Asigná tu localidad en Configuración para ver las zonas con más viajes.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary),
          ),
        ),
      );
    }

    final analyticsAsync = ref.watch(
      localityHeatAnalyticsProvider(widget.localityId),
    );
    final localityCenter = _resolveLocalityCenter(ref);

    return analyticsAsync.when(
      loading: () => ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          TaxiyaSkeletonBox(height: 68, borderRadius: 18),
          SizedBox(height: 14),
          TaxiyaSkeletonBox(height: 300, borderRadius: 20),
          SizedBox(height: 14),
          TaxiyaSkeletonBox(height: 44, borderRadius: 14),
        ],
      ),
      error: (_, _) => Center(
        child: Text(
          'No pudimos cargar el mapa de demanda en este momento.',
          style: TextStyle(color: colors.textSecondary),
        ),
      ),
      data: (DriverHeatAnalytics analytics) {
        if (_latestAnalytics != analytics) {
          _latestAnalytics = analytics;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_redrawHeatCircles(analytics));
          });
        }
        final selectedZones = analytics.zonesForHour(_selectedHour);
        final selectedCount = analytics.tripCountForHour(_selectedHour);

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.local_fire_department_rounded,
                        color: scheme.primary,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.isPremiumSubscriber
                                ? 'Mapa de calor · Plan Premium activo'
                                : 'Mapa de calor · Nivel ${widget.highestLevel.labelAr} (15 días)',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Basado en ${analytics.totalAnalyzedTrips} pedidos recientes en tu localidad.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 300,
                child: Stack(
                  children: [
                    MapWidget(
                      key: ValueKey<String>('heat_${widget.localityId}'),
                      styleUri: isDark
                          ? MapboxStyles.DARK
                          : MapboxStyles.MAPBOX_STREETS,
                      viewport: CameraViewportState(
                        center: Point(
                          coordinates: Position(
                            localityCenter.lng,
                            localityCenter.lat,
                          ),
                        ),
                        zoom: 13.4,
                      ),
                      onMapCreated: _onHeatMapCreated,
                    ),
                    Positioned(
                      top: 10,
                      left: 10,
                      right: 10,
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surface.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${formatHeatHourLabel(_selectedHour)} hs · $selectedCount pedidos',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surface.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Baja',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: colors.textSecondary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  width: 44,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    gradient: const LinearGradient(
                                      colors: <Color>[
                                        Color(0xFFFACC15),
                                        Color(0xFFF97316),
                                        Color(0xFFEF4444),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Alta',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: colors.textSecondary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selectedZones.isEmpty)
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Sin pedidos registrados a las ${formatHeatHourLabel(_selectedHour)} hs. Tocá otra hora para comparar.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Franja horaria (00:00 a 23:00)',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: ListView.separated(
                controller: _hourScrollCtrl,
                scrollDirection: Axis.horizontal,
                itemCount: 24,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (BuildContext context, int hour) {
                  final selected = hour == _selectedHour;
                  final count = analytics.tripCountForHour(hour);
                  return ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    label: Text(
                      count > 0
                          ? '${formatHeatHourLabel(hour)} ($count)'
                          : formatHeatHourLabel(hour),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                    onSelected: (_) {
                      setState(() => _selectedHour = hour);
                      unawaited(_redrawHeatCircles(analytics));
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            Text(
              selectedZones.isNotEmpty
                  ? 'Puntos con más demanda a las ${formatHeatHourLabel(_selectedHour)} hs'
                  : 'Zonas históricas con mayor movimiento',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            if (selectedZones.isEmpty && analytics.topZones.isEmpty)
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'Todavía hay pocos viajes históricos registrados en esta localidad para mostrar focos de calor.',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
              )
            else
              ...(selectedZones.isNotEmpty
                      ? selectedZones
                      : analytics.topZones)
                  .map((DriverDemandZoneStat zone) {
                    final pct = (zone.shareRatio * 100).round();
                    final tone = heatCircleColorForIntensity(zone.shareRatio);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: tone,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                zone.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${zone.tripCount} pedidos · $pct%',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
          ],
        );
      },
    );
  }
}

class _BadgeCategoryCard extends StatelessWidget {
  const _BadgeCategoryCard({
    required this.code,
    required this.progress,
    required this.effectiveLevel,
    required this.accent,
  });

  final DriverBadgeCode code;
  final DriverBadgeProgress progress;
  final BadgeLevel effectiveLevel;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final nextTarget = progress.nextTargetCount;
    final nextLevel = effectiveLevel.level < 6
        ? BadgeLevel.fromLevelInt(effectiveLevel.level + 1)
        : null;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                TaxiyaBadgeArtwork(
                  badgeCode: code,
                  level: effectiveLevel,
                  size: 48,
                  locked: !effectiveLevel.isEarned,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        code.labelAr,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        code.descriptionAr,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: accent.withValues(alpha: 0.6)),
                  ),
                  child: Text(
                    effectiveLevel.isEarned
                        ? 'Nivel ${effectiveLevel.level} · ${effectiveLevel.labelAr}'
                        : 'Nivel 0',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: effectiveLevel.isEarned
                          ? accent
                          : colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    nextTarget != null && nextLevel != null
                        ? 'Próximo nivel (${nextLevel.labelAr}): ${progress.currentCount} / $nextTarget ${code.unitAr}'
                        : 'Nivel máximo Obsidiana alcanzado (${progress.currentCount} ${code.unitAr})',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                minHeight: 8,
                value: progress.progressFraction,
                color: accent,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List<Widget>.generate(6, (int idx) {
                final tierLevel = BadgeLevel.unlockableLevels[idx];
                final unlocked = effectiveLevel.level >= tierLevel.level;
                final threshold = idx < progress.thresholds.length
                    ? progress.thresholds[idx]
                    : code.defaultThresholds[idx];

                return Expanded(
                  child: Column(
                    children: [
                      TaxiyaBadgeArtwork(
                        badgeCode: code,
                        level: tierLevel,
                        size: 36,
                        locked: !unlocked,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tierLevel.labelAr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: unlocked
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: unlocked
                              ? Color(tierLevel.colorHex)
                              : colors.textSecondary,
                        ),
                      ),
                      Text(
                        '$threshold',
                        style: TextStyle(
                          fontSize: 10,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              accent.withValues(alpha: isDark ? 0.20 : 0.11),
              scheme.surface,
            ),
            scheme.surface,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.32)
                : const Color(0x120F172A),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: accent, size: 20),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                  height: 1.1,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.textSecondary,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RewardRow extends StatelessWidget {
  const _RewardRow({required this.title, required this.active});

  final String title;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    return Row(
      children: [
        Icon(
          active ? Icons.verified_rounded : Icons.schedule_rounded,
          color: active ? colors.success : colors.textSecondary,
          size: 20,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          active ? 'Activa' : 'Bloqueada',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: active ? colors.success : colors.textSecondary,
          ),
        ),
      ],
    );
  }
}
