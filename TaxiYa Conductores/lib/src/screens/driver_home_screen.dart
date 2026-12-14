import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:taxiya_core/taxiya_core.dart';

import '../features/battery/driver_background_diagnostic_screen.dart';
import '../features/documents/driver_document_alerts_banner.dart';
import '../features/stats/driver_performance_screen.dart';
import '../features/support/driver_help_screen.dart';
import '../features/taximeter/driver_taximeter_screen.dart';
import '../features/trips/driver_trip_widgets.dart';
import '../providers/driver_providers.dart';
import '../services/driver_location_service.dart';
import '../services/driver_map_pin_renderer.dart';
import '../services/driver_tts_service.dart';
import 'driver_settings_screen.dart';

/// Pantalla principal del chofer activo: mapa Mapbox + interruptor En línea / Fuera de línea.
class DriverHomeScreen extends ConsumerStatefulWidget {
  const DriverHomeScreen({
    super.key,
    required this.profile,
    required this.details,
    required this.onEditDossier,
  });

  final Profile profile;
  final DriverDetails details;
  final VoidCallback onEditDossier;

  @override
  ConsumerState<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends ConsumerState<DriverHomeScreen>
    with WidgetsBindingObserver {
  MapboxMap? _mapboxMap;
  final DriverMapPinRenderer _pinRenderer = DriverMapPinRenderer();
  PointAnnotationManager? _selfPinManager;
  PointAnnotation? _selfPin;
  bool? _lastSelfPinOnline;
  PolylineAnnotationManager? _routeLineManager;
  PointAnnotationManager? _tripPinManager;
  final List<StreamSubscription<MapContentGestureContext>> _gestureSubs =
      <StreamSubscription<MapContentGestureContext>>[];

  final TaxiyaDirectionsService _directionsService = TaxiyaDirectionsService();
  TaxiyaRouteInfo? _activeRouteInfo;
  DriverRouteLegKind? _activeRouteLegKind;
  String? _activeRouteLabel;
  String? _lastRouteSignature;
  String? _lastFramedSignature;
  GeoPoint? _lastRouteFetchOrigin;
  bool _fetchingRoute = false;
  bool _pendingRoutePostFrame = false;
  bool _pendingIncomingPreviewPostFrame = false;

  Timer? _foregroundGpsTimer;
  Timer? _clockRefreshTimer;
  bool _togglingStatus = false;
  bool _togglingStreetBusy = false;
  bool _gpsSyncError = false;
  bool _followUserLocation = true;
  bool _tripSheetMinimized = false;
  bool _showFloatingTaximeter = false;
  bool? _lastAppliedDarkStyle;
  late GeoPoint _initialCameraCenter;
  GeoPoint? _latestGps;
  DateTime? _lastSyncAt;
  DriverBackgroundHealth? _backgroundHealth;

  // Fase 4, 6A & 6C: Motor de viajes, alertas TTS, cola offline y anti-ghosting protegido
  final TaxiyaSoundService _sound = TaxiyaSoundService();
  final DriverTtsService _tts = DriverTtsService();
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final DriverGhostWatchdogEvaluator _ghostWatchdog =
      DriverGhostWatchdogEvaluator();
  final Set<String> _dismissedOrderIds = <String>{};
  String? _ringingOrderId;
  bool _acceptingOrder = false;
  bool _updatingTrip = false;
  Trip? _optimisticTrip;
  Profile? _passengerProfile;
  String? _loadedPassengerId;
  Profile? _incomingPassengerProfile;
  String? _loadedIncomingPassengerId;
  String? _previewedIncomingOrderId;

  bool _ghostPausedOffline = false;
  bool _releasingGhostTrip = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      ref
          .read(subscriptionServiceProvider)
          .ensureInitialized(userId: widget.profile.id),
    );
    _latestGps = widget.details.currentLocation;
    _lastSyncAt = widget.details.lastLocationAt;
    _initialCameraCenter = widget.details.currentLocation ?? _localityCenter();
    unawaited(_initAlertNotificationChannel());
    unawaited(_refreshBackgroundHealth());
    if (widget.details.isOnline) {
      _startGpsLoop();
      unawaited(_sendSingleGpsTick());
      unawaited(ref.read(hiveCacheProvider).recordOnlineSessionStart());
      unawaited(ref.read(taxiyaRepositoryProvider).flushPendingTripMutations());
    }
    _clockRefreshTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) return;
      _checkGhostCancelWatchdog();
      setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshBackgroundHealth());
      if (widget.details.isOnline) {
        unawaited(
          ref.read(taxiyaRepositoryProvider).flushPendingTripMutations(),
        );
      }
    }
  }

  Future<void> _refreshBackgroundHealth() async {
    final health = await DriverDeviceSettingsBridge.inspectHealth();
    if (!mounted) return;
    setState(() => _backgroundHealth = health);
  }

  @override
  void didUpdateWidget(covariant DriverHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.details.isOnline && widget.details.isOnline) {
      _startGpsLoop();
    } else if (oldWidget.details.isOnline && !widget.details.isOnline) {
      _stopGpsLoop();
      unawaited(_stopIncomingOrderAlert());
    }
    if (!oldWidget.details.isStreetBusy && widget.details.isStreetBusy) {
      unawaited(_stopIncomingOrderAlert());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_mapboxMap != null && _lastAppliedDarkStyle != isDark) {
      _lastAppliedDarkStyle = isDark;
      unawaited(
        _mapboxMap!.loadStyleURI(
          isDark ? MapboxStyles.DARK : MapboxStyles.MAPBOX_STREETS,
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foregroundGpsTimer?.cancel();
    _clockRefreshTimer?.cancel();
    unawaited(_sound.dispose());
    unawaited(_tts.dispose());
    for (final sub in _gestureSubs) {
      unawaited(sub.cancel());
    }
    _gestureSubs.clear();
    super.dispose();
  }

  void _startGpsLoop() {
    _foregroundGpsTimer?.cancel();
    unawaited(
      DriverLocationController.startBackgroundService(widget.profile.id),
    );
    _foregroundGpsTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_sendSingleGpsTick());
    });
  }

  void _stopGpsLoop() {
    _foregroundGpsTimer?.cancel();
    _foregroundGpsTimer = null;
    unawaited(DriverLocationController.stopBackgroundService());
  }

  Future<void> _sendSingleGpsTick() async {
    if (!widget.details.isOnline) return;
    final repo = ref.read(taxiyaRepositoryProvider);
    final point = await DriverLocationController.getCurrentGeoPoint();
    if (point == null) return;

    await _updateDriverMarker(point);
    if (_followUserLocation) {
      await _followDriverPosition(point);
    }

    try {
      await repo.pushDriverLocation(userId: widget.profile.id, point: point);
      await repo.flushPendingTripMutations();
      if (mounted) {
        setState(() {
          _latestGps = point;
          _lastSyncAt = DateTime.now();
          _gpsSyncError = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _latestGps = point;
          _gpsSyncError = true;
        });
      }
    }
  }

  Future<void> _toggleOnline() async {
    if (_togglingStatus) return;
    setState(() => _togglingStatus = true);

    final repo = ref.read(taxiyaRepositoryProvider);
    final turningOn = !widget.details.isOnline;

    try {
      if (turningOn) {
        final expiryReport = DriverDocumentExpiryEvaluator.evaluate(
          widget.details,
        );
        if (expiryReport.isOperationBlockedByExpiredPermit) {
          if (mounted) {
            await showDialog<void>(
              context: context,
              builder: (BuildContext ctx) => AlertDialog(
                title: const Text('Habilitación municipal vencida'),
                content: Text(
                  'Tu habilitación municipal venció el ${TaxiyaDateUtils.formatDateAr(widget.details.permitExpiryDate)}. Actualizala para volver a recibir pedidos.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Cerrar'),
                  ),
                  FilledButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DriverSettingsScreen(
                            onEditDossier: widget.onEditDossier,
                          ),
                        ),
                      );
                    },
                    child: const Text('Actualizar fechas'),
                  ),
                ],
              ),
            );
          }
          return;
        }

        final perm = await DriverLocationController.ensurePermissions();
        if (!perm.granted) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  perm.errorMessage ?? 'Activá el GPS para poder conectarte.',
                ),
              ),
            );
          }
          return;
        }

        final hasBg =
            await DriverDeviceSettingsBridge.hasBackgroundLocationPermission();
        if (!hasBg && mounted) {
          final accepted = await showBackgroundLocationDisclosureScreen(context);
          if (accepted && mounted) {
            await DriverDeviceSettingsBridge.requestBackgroundLocationPermission();
          }
          unawaited(_refreshBackgroundHealth());
        }

        final point =
            await DriverLocationController.getCurrentGeoPoint() ??
            widget.details.currentLocation ??
            _localityCenter();

        await repo.setDriverOnlineStatus(
          userId: widget.profile.id,
          isOnline: true,
          location: point,
        );
        if (mounted) {
          setState(() {
            _latestGps = point;
            _lastSyncAt = DateTime.now();
            _followUserLocation = true;
          });
        }
        _startGpsLoop();
        await _updateDriverMarker(point);
        await _centerMapOn(point, ensureComfortableZoom: true);
      } else {
        _stopGpsLoop();
        await repo.setDriverOnlineStatus(
          userId: widget.profile.id,
          isOnline: false,
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos actualizar tu estado. Revisá la señal e intentá de nuevo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _togglingStatus = false);
      }
    }
  }

  Future<void> _toggleStreetBusy() async {
    if (!widget.details.isOnline || _togglingStreetBusy) return;
    setState(() => _togglingStreetBusy = true);
    final nextBusy = !widget.details.isStreetBusy;

    try {
      await ref
          .read(taxiyaRepositoryProvider)
          .setDriverStreetBusy(
            userId: widget.profile.id,
            isStreetBusy: nextBusy,
          );
      if (nextBusy) {
        await _stopIncomingOrderAlert();
      }
      ref.invalidate(driverDetailsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              nextBusy
                  ? 'Ocupado por viaje de la calle. Seguís sumando horas sin recibir pedidos nuevos.'
                  : 'Volviste a estar libre para recibir pedidos en TaxiYa.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos actualizar tu disponibilidad. Revisá tu señal.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _togglingStreetBusy = false);
    }
  }

  Locality? _currentLocality() {
    final localities = ref.read(localitiesProvider).value ?? const <Locality>[];
    for (final l in localities) {
      if (l.id == widget.profile.localityId) return l;
    }
    return null;
  }

  TaxiCompany? _currentCompany() {
    final companyId = widget.details.companyId;
    if (companyId == null) return null;
    final companies =
        ref.read(taxiCompaniesProvider).value ?? const <TaxiCompany>[];
    for (final c in companies) {
      if (c.id == companyId) return c;
    }
    return null;
  }

  GeoPoint _localityCenter() {
    return _currentLocality()?.center ?? CatamarcaDefaults.belen;
  }

  MbxEdgeInsets _currentCameraPadding() {
    final activeTrip =
        _optimisticTrip ?? ref.read(activeDriverTripProvider).value;
    return computeDriverMapCameraPadding(
      hasActiveTrip: activeTrip != null,
      hasIncomingOrder: activeTrip == null && _previewedIncomingOrderId != null,
      screenHeight: MediaQuery.sizeOf(context).height,
      isTripSheetMinimized: _tripSheetMinimized,
      hasFloatingTaximeter: _showFloatingTaximeter,
    );
  }

  Future<void> _updateDriverMarker(
    GeoPoint point, {
    bool forceRecreate = false,
  }) async {
    final manager = _selfPinManager;
    if (manager == null) return;
    final coords = Point(coordinates: Position(point.lng, point.lat));
    final isOnline = widget.details.isOnline;
    final onlineChanged = _lastSelfPinOnline != isOnline;
    final existing = _selfPin;

    if (existing == null || onlineChanged || forceRecreate) {
      final bytes = await _pinRenderer.taxiPin(isOnline: isOnline);
      if (!mounted) return;
      if (existing != null) {
        await manager.deleteAll();
      }
      await Future.wait(<Future<void>>[
        manager.setIconAllowOverlap(true),
        manager.setIconIgnorePlacement(true),
      ]);
      _selfPin = await manager.create(
        PointAnnotationOptions(
          geometry: coords,
          image: bytes,
          iconAnchor: IconAnchor.BOTTOM,
          iconSize: DriverMapPinRenderer.defaultTaxiIconSize,
          symbolSortKey: 20.0,
        ),
      );
      _lastSelfPinOnline = isOnline;
    } else {
      existing.geometry = coords;
      await manager.update(existing);
    }
  }

  Future<void> _followDriverPosition(GeoPoint target) async {
    final map = _mapboxMap;
    if (map == null || !_followUserLocation || !mounted) return;
    final cam = await map.getCameraState();
    if (!mounted || !_followUserLocation) return;
    await map.flyTo(
      CameraOptions(
        center: Point(coordinates: Position(target.lng, target.lat)),
        padding: _currentCameraPadding(),
        zoom: cam.zoom,
      ),
      MapAnimationOptions(duration: 450),
    );
  }

  Future<void> _centerMapOn(
    GeoPoint target, {
    bool ensureComfortableZoom = false,
  }) async {
    final map = _mapboxMap;
    if (map == null || !mounted) return;
    final cam = await map.getCameraState();
    if (!mounted) return;
    final targetZoom = ensureComfortableZoom && cam.zoom < 14.5
        ? 15.2
        : cam.zoom;
    await map.flyTo(
      CameraOptions(
        center: Point(coordinates: Position(target.lng, target.lat)),
        padding: _currentCameraPadding(),
        zoom: targetZoom,
      ),
      MapAnimationOptions(duration: 600),
    );
  }

  Future<void> _recenterOnDriver() async {
    setState(() => _followUserLocation = true);
    final map = _mapboxMap;
    if (map != null) {
      await map.location.updateSettings(
        LocationComponentSettings(
          enabled: true,
          pulsingEnabled: true,
          showAccuracyRing: true,
        ),
      );
    }
    final perm = await DriverLocationController.ensurePermissions();
    final point = perm.granted
        ? (await DriverLocationController.getCurrentGeoPoint() ??
              _latestGps ??
              _localityCenter())
        : (_latestGps ?? _localityCenter());
    await _updateDriverMarker(point, forceRecreate: true);
    final activeMap = _mapboxMap;
    if (activeMap == null || !mounted) return;
    await activeMap.easeTo(
      CameraOptions(
        center: Point(coordinates: Position(point.lng, point.lat)),
        zoom: 16.2,
        bearing: 0.0,
        padding: _currentCameraPadding(),
      ),
      MapAnimationOptions(duration: 500),
    );
  }

  void _onUserMapGesture(MapContentGestureContext _) {
    if (_followUserLocation && mounted) {
      setState(() => _followUserLocation = false);
    }
  }

  Future<void> _onMapCreated(MapboxMap map) async {
    _mapboxMap = map;
    _lastAppliedDarkStyle = Theme.of(context).brightness == Brightness.dark;

    for (final sub in _gestureSubs) {
      await sub.cancel();
    }
    _gestureSubs
      ..clear()
      ..add(map.gestures.pan.gestureEvents.listen(_onUserMapGesture))
      ..add(map.gestures.zoom.gestureEvents.listen(_onUserMapGesture))
      ..add(map.gestures.rotate.gestureEvents.listen(_onUserMapGesture))
      ..add(map.gestures.pitch.gestureEvents.listen(_onUserMapGesture));

    await Future.wait(<Future<void>>[
      map.scaleBar.updateSettings(ScaleBarSettings(enabled: false)),
      map.logo.updateSettings(LogoSettings(enabled: false)),
      map.attribution.updateSettings(AttributionSettings(enabled: false)),
      map.location.updateSettings(
        LocationComponentSettings(
          enabled: true,
          pulsingEnabled: true,
          showAccuracyRing: true,
        ),
      ),
    ]);

    // Orden estricto abajo->arriba: líneas de ruta, pines de viaje y pin del taxi arriba de todo.
    _routeLineManager = await map.annotations.createPolylineAnnotationManager();
    _tripPinManager = await map.annotations.createPointAnnotationManager();
    _selfPinManager = await map.annotations.createPointAnnotationManager();
    await Future.wait(<Future<void>>[
      _routeLineManager!.setLineCap(LineCap.ROUND),
      _tripPinManager!.setIconAllowOverlap(true),
      _tripPinManager!.setIconIgnorePlacement(true),
      _selfPinManager!.setIconAllowOverlap(true),
      _selfPinManager!.setIconIgnorePlacement(true),
    ]);
    final markerPoint = _latestGps ?? _initialCameraCenter;
    await _updateDriverMarker(markerPoint);

    final activeTrip = _optimisticTrip ?? ref.read(activeDriverTripProvider).value;
    if (activeTrip != null) {
      final currentGps = _latestGps ?? widget.details.currentLocation;
      final leg = resolveActiveTripRouteLeg(activeTrip, currentGps);
      await _syncActiveTripRoute(activeTrip, leg);
    } else {
      final searchingTrips =
          ref.read(searchingTripsProvider).value ?? const <Trip>[];
      final badges =
          ref.read(driverBadgesProvider).value ?? const <DriverBadge>[];
      final pendingOrder = _selectEligibleIncomingOrder(searchingTrips, badges);
      if (pendingOrder != null) {
        await _syncIncomingOrderMapPreview(pendingOrder);
      }
    }
  }

  Future<void> _frameCoordinatesAboveSheet(
    List<GeoPoint> rawPoints, {
    required bool hasActiveTrip,
    required bool hasIncomingOrder,
  }) async {
    final map = _mapboxMap;
    if (map == null || !mounted || rawPoints.isEmpty) return;

    final distinctPoints = <GeoPoint>[];
    for (final p in rawPoints) {
      final alreadyClose = distinctPoints.any(
        (existing) =>
            haversineDistanceMeters(existing.lat, existing.lng, p.lat, p.lng) <
            25.0,
      );
      if (!alreadyClose) {
        distinctPoints.add(p);
      }
    }

    if (mounted && _followUserLocation) {
      setState(() => _followUserLocation = false);
    }

    if (distinctPoints.length == 1) {
      await _centerMapOn(distinctPoints.first, ensureComfortableZoom: true);
      return;
    }

    final padding = computeDriverMapCameraPadding(
      hasActiveTrip: hasActiveTrip,
      hasIncomingOrder: hasIncomingOrder,
      screenHeight: MediaQuery.sizeOf(context).height,
    );
    final cam = await map.cameraForCoordinates(
      distinctPoints
          .map((GeoPoint p) => Point(coordinates: Position(p.lng, p.lat)))
          .toList(),
      padding,
      0,
      0,
    );
    if (!mounted) return;
    final targetZoom = (cam.zoom ?? 14.8).clamp(11.0, 16.0);
    await map.flyTo(
      CameraOptions(center: cam.center, zoom: targetZoom),
      MapAnimationOptions(duration: 550),
    );
  }

  void _scheduleIncomingOrderPreviewIfNeeded(Trip? incomingOrder) {
    if (_pendingIncomingPreviewPostFrame || _mapboxMap == null) return;
    final nextId = incomingOrder?.id;
    if (nextId == _previewedIncomingOrderId) return;
    _pendingIncomingPreviewPostFrame = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingIncomingPreviewPostFrame = false;
      if (!mounted) return;
      unawaited(_syncIncomingOrderMapPreview(incomingOrder));
    });
  }

  Future<void> _syncIncomingOrderMapPreview(Trip? order) async {
    final tripPinManager = _tripPinManager;
    if (tripPinManager == null) return;

    final currentActive =
        _optimisticTrip ?? ref.read(activeDriverTripProvider).value;
    if (currentActive != null) return;

    if (order == null) {
      _previewedIncomingOrderId = null;
      await _routeLineManager?.deleteAll();
      await tripPinManager.deleteAll();
      return;
    }

    _previewedIncomingOrderId = order.id;
    await _routeLineManager?.deleteAll();
    await tripPinManager.deleteAll();

    final pointsToFrame = <GeoPoint>[];
    final origin = order.originPoint;
    final dest = order.destPoint;

    if (origin != null) {
      final pickupBytes = await _pinRenderer.pickupPin();
      if (!mounted) return;
      await tripPinManager.create(
        PointAnnotationOptions(
          geometry: Point(coordinates: Position(origin.lng, origin.lat)),
          image: pickupBytes,
          iconAnchor: IconAnchor.BOTTOM,
          iconSize: DriverMapPinRenderer.defaultTripPinIconSize,
          symbolSortKey: 8.0,
        ),
      );
      pointsToFrame.add(origin);
    }

    if (dest != null) {
      final destBytes = await _pinRenderer.destinationPin(
        label: 'Destino',
        isReturn: false,
      );
      if (!mounted) return;
      await tripPinManager.create(
        PointAnnotationOptions(
          geometry: Point(coordinates: Position(dest.lng, dest.lat)),
          image: destBytes,
          iconAnchor: IconAnchor.BOTTOM,
          iconSize: DriverMapPinRenderer.defaultTripPinIconSize,
          symbolSortKey: 7.0,
        ),
      );
      pointsToFrame.add(dest);
    }

    final driverGps = _latestGps ?? widget.details.currentLocation;
    if (driverGps != null && origin != null) {
      final meters = haversineDistanceMeters(
        driverGps.lat,
        driverGps.lng,
        origin.lat,
        origin.lng,
      );
      if (meters <= 4500) {
        pointsToFrame.add(driverGps);
      }
    }

    if (pointsToFrame.isNotEmpty) {
      await _frameCoordinatesAboveSheet(
        pointsToFrame,
        hasActiveTrip: false,
        hasIncomingOrder: true,
      );
    }
  }

  String _routeSignature(Trip? trip, DriverActiveRouteLeg? leg) {
    if (trip == null || leg == null) return '';
    if (leg.kind == DriverRouteLegKind.pickup) {
      return '${trip.id}:${leg.kind.name}:${leg.target.lat.toStringAsFixed(5)},${leg.target.lng.toStringAsFixed(5)}';
    }
    return '${trip.id}:${leg.kind.name}:${leg.start.lat.toStringAsFixed(5)},${leg.start.lng.toStringAsFixed(5)}->${leg.target.lat.toStringAsFixed(5)},${leg.target.lng.toStringAsFixed(5)}';
  }

  void _scheduleActiveRouteSyncIfNeeded(
    Trip? activeTrip,
    DriverActiveRouteLeg? leg,
    GeoPoint? currentGps,
  ) {
    if (_pendingRoutePostFrame || _fetchingRoute) return;
    final signature = _routeSignature(activeTrip, leg);
    final movedPickup =
        leg != null &&
        leg.kind == DriverRouteLegKind.pickup &&
        _lastRouteFetchOrigin != null &&
        currentGps != null &&
        haversineDistanceMeters(
              _lastRouteFetchOrigin!.lat,
              _lastRouteFetchOrigin!.lng,
              currentGps.lat,
              currentGps.lng,
            ) >
            120.0;

    final needsClear = leg == null &&
        (_lastRouteSignature != null || _activeRouteInfo != null);
    final needsDraw =
        leg != null &&
        (_mapboxMap != null && _routeLineManager != null) &&
        (signature != _lastRouteSignature || movedPickup);

    if (!needsClear && !needsDraw) return;
    _pendingRoutePostFrame = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingRoutePostFrame = false;
      if (!mounted) return;
      final latestTrip =
          _optimisticTrip ?? ref.read(activeDriverTripProvider).value;
      final latestGps = _latestGps ?? widget.details.currentLocation;
      final latestLeg = latestTrip != null
          ? resolveActiveTripRouteLeg(latestTrip, latestGps)
          : null;
      unawaited(_syncActiveTripRoute(latestTrip, latestLeg));
    });
  }

  Future<void> _syncActiveTripRoute(
    Trip? activeTrip,
    DriverActiveRouteLeg? leg,
  ) async {
    if (_fetchingRoute) return;
    if (activeTrip == null || leg == null) {
      _lastRouteSignature = null;
      _lastFramedSignature = null;
      _lastRouteFetchOrigin = null;
      await _routeLineManager?.deleteAll();
      await _tripPinManager?.deleteAll();
      if (mounted &&
          (_activeRouteInfo != null ||
              _activeRouteLegKind != null ||
              _activeRouteLabel != null)) {
        setState(() {
          _activeRouteInfo = null;
          _activeRouteLegKind = null;
          _activeRouteLabel = null;
        });
      }
      return;
    }

    final lineManager = _routeLineManager;
    final pinManager = _tripPinManager;
    if (lineManager == null || pinManager == null) return;

    _fetchingRoute = true;
    final signature = _routeSignature(activeTrip, leg);
    try {
      final route = await _directionsService.fetchDrivingRoute(
        origin: leg.start,
        destination: leg.target,
      );
      if (!mounted) return;

      final currentTrip =
          _optimisticTrip ?? ref.read(activeDriverTripProvider).value;
      final currentGps = _latestGps ?? widget.details.currentLocation;
      final currentLeg = currentTrip != null
          ? resolveActiveTripRouteLeg(currentTrip, currentGps)
          : null;
      if (currentTrip?.id != activeTrip.id || currentLeg?.kind != leg.kind) {
        return;
      }

      await lineManager.deleteAll();
      await pinManager.deleteAll();

      final highlightColor = switch (leg.kind) {
        DriverRouteLegKind.pickup => TaxiyaColors.lightPrimary,
        DriverRouteLegKind.destination => TaxiyaColors.lightSecondary,
        DriverRouteLegKind.returnOrigin => TaxiyaColors.lightSecondary,
      };
      final lineCoords = route.points
          .map((GeoPoint p) => Position(p.lng, p.lat))
          .toList();

      // Ruta de doble capa: base oscura de alto contraste + línea principal brillante.
      await lineManager.create(
        PolylineAnnotationOptions(
          geometry: LineString(coordinates: lineCoords),
          lineColor: const Color(0xFF0F172A).toARGB32(),
          lineWidth: 8.0,
          lineSortKey: 1.0,
          lineJoin: LineJoin.ROUND,
        ),
      );
      await lineManager.create(
        PolylineAnnotationOptions(
          geometry: LineString(coordinates: lineCoords),
          lineColor: highlightColor.toARGB32(),
          lineWidth: 5.0,
          lineSortKey: 2.0,
          lineJoin: LineJoin.ROUND,
        ),
      );

      final pointsToFrame = <GeoPoint>[
        if (route.points.isNotEmpty) route.points.first,
        if (route.points.length > 2) route.points[route.points.length ~/ 2],
        if (route.points.isNotEmpty) route.points.last,
      ];

      final originPinPoint = activeTrip.originPoint;
      if (originPinPoint != null) {
        final pickupBytes = await _pinRenderer.pickupPin();
        if (!mounted) return;
        await pinManager.create(
          PointAnnotationOptions(
            geometry: Point(
              coordinates: Position(originPinPoint.lng, originPinPoint.lat),
            ),
            image: pickupBytes,
            iconAnchor: IconAnchor.BOTTOM,
            iconSize: DriverMapPinRenderer.defaultTripPinIconSize,
            symbolSortKey: 8.0,
          ),
        );
        pointsToFrame.add(originPinPoint);
      }

      final destPinPoint = activeTrip.destPoint;
      if (destPinPoint != null &&
          (leg.kind != DriverRouteLegKind.pickup ||
              originPinPoint == null ||
              haversineDistanceMeters(
                    originPinPoint.lat,
                    originPinPoint.lng,
                    destPinPoint.lat,
                    destPinPoint.lng,
                  ) >
                  25.0)) {
        final isReturn = leg.kind == DriverRouteLegKind.returnOrigin;
        final destBytes = await _pinRenderer.destinationPin(
          label: 'Destino',
          isReturn: isReturn,
        );
        if (!mounted) return;
        await pinManager.create(
          PointAnnotationOptions(
            geometry: Point(
              coordinates: Position(destPinPoint.lng, destPinPoint.lat),
            ),
            image: destBytes,
            iconAnchor: IconAnchor.BOTTOM,
            iconSize: DriverMapPinRenderer.defaultTripPinIconSize,
            symbolSortKey: 7.0,
          ),
        );
        if (leg.kind != DriverRouteLegKind.pickup) {
          pointsToFrame.add(destPinPoint);
        }
      }

      final legFrameKey = '${activeTrip.id}:${leg.kind.name}';
      if (_lastFramedSignature != legFrameKey && pointsToFrame.isNotEmpty) {
        _lastFramedSignature = legFrameKey;
        await _frameCoordinatesAboveSheet(
          pointsToFrame,
          hasActiveTrip: true,
          hasIncomingOrder: false,
        );
      }

      _lastRouteSignature = signature;
      _lastRouteFetchOrigin = leg.start;

      if (mounted) {
        setState(() {
          _activeRouteInfo = route;
          _activeRouteLegKind = leg.kind;
          _activeRouteLabel = leg.labelAr;
        });
      }
    } finally {
      _fetchingRoute = false;
    }
  }

  Future<void> _initAlertNotificationChannel() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      const androidInit = AndroidInitializationSettings(
        '@drawable/ic_stat_taxiya',
      );
      await _localNotifications.initialize(
        settings: const InitializationSettings(android: androidInit),
      );
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          'taxiya_driver_orders',
          'Pedidos y alertas de viaje',
          description:
              'Notificaciones prioritarias cuando entra un pedido o vence una demora.',
          importance: Importance.max,
        ),
      );
    } catch (_) {}
  }

  Future<void> _showLocalAlert({
    required int id,
    required String title,
    required String body,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _localNotifications.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'taxiya_driver_orders',
            'Pedidos y alertas de viaje',
            icon: '@drawable/ic_stat_taxiya',
            color: TaxiyaColors.lightPrimary,
            importance: Importance.max,
            priority: Priority.max,
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> _syncIncomingOrderAlert(Trip? eligibleOrder) async {
    if (eligibleOrder == null ||
        !widget.details.isOnline ||
        widget.details.isStreetBusy) {
      if (_ringingOrderId != null) {
        _ringingOrderId = null;
        await Future.wait(<Future<void>>[_sound.stopOrderRing(), _tts.stop()]);
      }
      return;
    }

    if (_ringingOrderId != eligibleOrder.id) {
      _ringingOrderId = eligibleOrder.id;
      final notify = ref.read(hiveCacheProvider).notifyTrips;
      final ttsEnabled = ref.read(driverTtsEnabledProvider);
      if (notify) {
        final soundPreset = ref.read(driverSoundPresetProvider);
        await _sound.startOrderRing(preset: soundPreset);
        await _showLocalAlert(
          id: 9101,
          title: 'Nuevo pedido de taxi',
          body:
              'Subida: ${eligibleOrder.originAddress ?? 'Ver ubicación en mapa'}',
        );
      }
      if (ttsEnabled) {
        unawaited(
          _tts.speak(
            DriverTtsFormatter.buildIncomingTripAnnouncement(eligibleOrder),
          ),
        );
      }
    }
  }

  Future<void> _stopIncomingOrderAlert() async {
    _ringingOrderId = null;
    await Future.wait(<Future<void>>[_sound.stopOrderRing(), _tts.stop()]);
  }

  int _maxPrioritySeconds(List<DriverBadge> badges) {
    var best = 0;
    for (final b in badges) {
      if (b.isActive && b.level.priorityAdvantageSeconds > best) {
        best = b.level.priorityAdvantageSeconds;
      }
    }
    return best;
  }

  Trip? _selectEligibleIncomingOrder(
    List<Trip> searchingTrips,
    List<DriverBadge> badges,
  ) {
    if (!widget.details.isOnline ||
        widget.details.isStreetBusy ||
        widget.details.isMunicipalPermitExpired) {
      return null;
    }
    final prioritySec = _maxPrioritySeconds(badges);
    final holdSeconds = (8 - prioritySec).clamp(0, 8);
    final now = DateTime.now();

    for (final trip in searchingTrips) {
      if (_dismissedOrderIds.contains(trip.id)) continue;
      if (!trip.isReadyForDriverDispatch(now)) continue;

      final preferredIds = trip.preferredDriverIds;
      final isFavoriteForMe =
          preferredIds.isEmpty || preferredIds.contains(widget.profile.id);
      final effectiveHold = isFavoriteForMe
          ? holdSeconds
          : holdSeconds + TaxiyaTripPriorityUtils.favoriteLeadSeconds;

      // Escala combinada: favoritos del pasajero Premium reciben 10 s antes + prioridad por insignias (0..8 s).
      if (effectiveHold > 0 && trip.createdAt != null) {
        final ageSec = now.difference(trip.createdAt!.toLocal()).inSeconds;
        if (ageSec < effectiveHold) continue;
      }
      return trip;
    }
    return null;
  }

  Future<void> _loadPassengerForTrip(String passengerId) async {
    if (_loadedPassengerId == passengerId) return;
    _loadedPassengerId = passengerId;
    if (passengerId == _loadedIncomingPassengerId &&
        _incomingPassengerProfile != null) {
      setState(() => _passengerProfile = _incomingPassengerProfile);
      return;
    }
    final prof = await ref
        .read(taxiyaRepositoryProvider)
        .fetchPublicProfileReadOnly(passengerId);
    if (mounted) {
      setState(() => _passengerProfile = prof);
    }
  }

  Future<void> _loadIncomingPassenger(String passengerId) async {
    if (_loadedIncomingPassengerId == passengerId) return;
    _loadedIncomingPassengerId = passengerId;
    final prof = await ref
        .read(taxiyaRepositoryProvider)
        .fetchPublicProfileReadOnly(passengerId);
    if (mounted && _loadedIncomingPassengerId == passengerId) {
      setState(() => _incomingPassengerProfile = prof);
    }
  }

  void _checkGhostCancelWatchdog() {
    if (_releasingGhostTrip) return;
    final streamTrip = ref.read(activeDriverTripProvider).value;
    final trip = _optimisticTrip ?? streamTrip;
    if (trip == null ||
        (trip.status != TripStatus.accepted &&
            trip.status != TripStatus.arriving)) {
      _ghostWatchdog.reset();
      _ghostPausedOffline = false;
      return;
    }

    final origin = trip.originPoint;
    final driverGps = _latestGps ?? widget.details.currentLocation;
    if (origin == null || driverGps == null) return;

    final decision = _ghostWatchdog.evaluate(
      tripId: trip.id,
      origin: origin,
      driverLocation: driverGps,
      lastLocationAt: _lastSyncAt ?? widget.details.lastLocationAt,
      gpsSyncError: _gpsSyncError,
    );
    _ghostPausedOffline = decision.pausedByOfflineSignal;

    if (decision.shouldWarn3Min) {
      unawaited(_sound.playWarning());
      unawaited(
        _showLocalAlert(
          id: 9102,
          title: '¿Seguís yendo al punto de salida?',
          body:
              'En 1 minuto el viaje se liberará si no te acercás al pasajero.',
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 6),
            content: Text(
              'Llevás 3 minutos sin acercarte al pasajero. Avanzá para no perder el viaje.',
            ),
          ),
        );
      }
    } else if (decision.shouldAutoRelease) {
      _releasingGhostTrip = true;
      unawaited(_releaseGhostTrip(trip));
    }
  }

  Future<void> _releaseGhostTrip(Trip trip) async {
    try {
      await ref
          .read(taxiyaRepositoryProvider)
          .releaseTripToSearching(
            tripId: trip.id,
            driverId: widget.profile.id,
            reason: 'auto_released_4min_no_approach',
          );
      _ghostWatchdog.reset();
      if (mounted) {
        setState(() {
          _optimisticTrip = null;
          _ghostPausedOffline = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 6),
            content: Text(
              'El viaje se liberó automáticamente tras 4 minutos sin acercarte.',
            ),
          ),
        );
      }
    } catch (_) {
      // Si falló la red, reintentará en el próximo ciclo.
    } finally {
      _releasingGhostTrip = false;
    }
  }

  Future<void> _acceptIncomingOrder(Trip trip) async {
    if (_acceptingOrder) return;
    setState(() => _acceptingOrder = true);
    await _stopIncomingOrderAlert();
    try {
      final taken = await ref
          .read(taxiyaRepositoryProvider)
          .acceptTripAtomically(tripId: trip.id, driverId: widget.profile.id);
      if (!mounted) return;
      if (taken == null) {
        setState(() => _dismissedOrderIds.add(trip.id));
        ref.invalidate(searchingTripsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Este viaje ya fue tomado por otro móvil'),
          ),
        );
        return;
      }
      _ghostWatchdog.reset();
      setState(() {
        _optimisticTrip = taken;
        _ghostPausedOffline = false;
      });
      unawaited(_loadPassengerForTrip(taken.passengerId));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos tomar el viaje. Revisá tu conexión e intentá de nuevo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _acceptingOrder = false);
    }
  }

  Future<void> _advanceTripStatus(
    Trip trip,
    TripStatus nextStatus, {
    String? cancelReason,
    String? cancelledBy,
    bool offlineFallback = true,
  }) async {
    if (_updatingTrip) return;
    setState(() => _updatingTrip = true);
    final repo = ref.read(taxiyaRepositoryProvider);
    try {
      final nowUtc = DateTime.now().toUtc();
      final synced = await repo.updateTripStatus(
        tripId: trip.id,
        nextStatus: nextStatus,
        actor: 'driver',
        cancelReason: cancelReason,
        cancelledBy: cancelledBy,
        knownEventLog: trip.eventLog,
        queueOffline: offlineFallback,
      );
      if (!mounted) return;
      final appendedEvent = TripEventEntry(
        status: nextStatus.dbValue,
        actor: 'driver',
        timestamp: nowUtc,
        offline: !synced,
        note: cancelReason,
      );
      setState(() {
        _optimisticTrip = nextStatus.isTerminal
            ? null
            : trip.copyWith(
                status: nextStatus,
                updatedAt: nowUtc,
                arrivedAt: nextStatus == TripStatus.inDoor
                    ? nowUtc
                    : trip.arrivedAt,
                startedAt: nextStatus == TripStatus.inProgress
                    ? nowUtc
                    : trip.startedAt,
                eventLog: TripEventEntry.mergeChronologicalLogs(
                  trip.eventLog,
                  <TripEventEntry>[appendedEvent],
                ),
              );
      });
      if (!synced) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Sin señal 4G. Guardamos el avance y se subirá al volver la señal.',
            ),
          ),
        );
      } else if (nextStatus == TripStatus.completed) {
        unawaited(_syncDriverBadgesQuietly());
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Viaje finalizado. Seguís en línea.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos guardar el cambio. Probá de nuevo.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _updatingTrip = false);
    }
  }

  Future<void> _syncDriverBadgesQuietly() async {
    try {
      final repo = ref.read(taxiyaRepositoryProvider);
      final trips = await repo.fetchDriverTripsHistory(widget.profile.id);
      final ratings = await repo.fetchDriverRatings(widget.profile.id);
      final badgeConfigs = await repo.fetchBadgeConfigs(
        widget.profile.localityId,
      );
      final weekStart = DriverStatsCalculator.startOfPeriod(
        DateTime.now(),
        StatsPeriod.week,
      );
      final weekHours = ref
          .read(hiveCacheProvider)
          .calculateOnlineHoursSince(weekStart);
      final stats = DriverStatsCalculator.compute(
        driverId: widget.profile.id,
        period: StatsPeriod.week,
        trips: trips,
        ratings: ratings,
        onlineHoursInPeriod: weekHours,
        badgeConfigs: badgeConfigs,
        profileRatingAvg: widget.details.ratingAvg,
      );
      final res = await repo.syncProgressiveDriverBadges(
        driverId: widget.profile.id,
        progressByCode: stats.badgeProgress,
      );
      ref.invalidate(driverBadgesProvider);

      if (res.levelUps.isNotEmpty) {
        final first = res.levelUps.first;
        final title = 'Subiste a nivel ${first.newLevel.labelAr}';
        final body =
            'Desbloqueaste ${first.badgeCode.labelAr} (${first.newLevel.labelAr}). ${first.newLevel.rewardSummaryAr}';
        unawaited(_sound.playChime());
        unawaited(_showLocalAlert(id: 9105, title: title, body: body));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 6),
              content: Text('$title — ${first.badgeCode.labelAr}'),
            ),
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _cancelActiveTrip(Trip trip) async {
    const reasons = <String>[
      'Falla mecánica del vehículo',
      'Calle cortada o zona intransitable',
      'No encontré al pasajero tras esperar',
      'Otro inconveniente',
    ];
    var chosen = reasons.first;
    final picked = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setLocalState) {
            return AlertDialog(
              title: const Text('Cancelar viaje'),
              content: RadioGroup<String>(
                groupValue: chosen,
                onChanged: (String? val) {
                  if (val != null) setLocalState(() => chosen = val);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: reasons
                      .map(
                        (String r) => RadioListTile<String>(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: r,
                          title: Text(r),
                        ),
                      )
                      .toList(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(null),
                  child: const Text('Volver'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: ctx.taxiyaColors.error,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.of(ctx).pop(chosen),
                  child: const Text('Confirmar cancelación'),
                ),
              ],
            );
          },
        );
      },
    );
    if (picked == null || !mounted) return;
    await _advanceTripStatus(
      trip,
      TripStatus.cancelled,
      cancelReason: picked,
      cancelledBy: widget.profile.id,
      offlineFallback: false,
    );
  }

  Future<void> _handleDriverPanic(Trip trip) async {
    final driverName = widget.profile.fullName?.trim().isNotEmpty == true
        ? widget.profile.fullName!
        : widget.profile.id;
    await showTaxiyaEmergencySheet(
      context: context,
      repository: ref.read(taxiyaRepositoryProvider),
      cache: ref.read(hiveCacheProvider),
      trip: trip,
      role: TaxiyaRole.driver,
      userName: driverName,
      counterpartName: _passengerProfile?.fullName ?? 'Pasajero asignado',
      plateNumber: widget.details.plateNumber,
      fallbackPoint: _latestGps ?? widget.details.currentLocation ?? _localityCenter(),
      resolveLiveGps: DriverLocationController.getCurrentGeoPoint,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.taxiyaColors;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final locality = _currentLocality();
    final company = _currentCompany();
    final isOnline = widget.details.isOnline;

    final searchingTrips =
        ref.watch(searchingTripsProvider).value ?? const <Trip>[];
    final streamActiveTrip = ref.watch(activeDriverTripProvider).value;
    final badges =
        ref.watch(driverBadgesProvider).value ?? const <DriverBadge>[];
    final activeTrip =
        _optimisticTrip != null && !_optimisticTrip!.status.isTerminal
        ? (_optimisticTrip!)
        : streamActiveTrip;
    if (streamActiveTrip != null && _optimisticTrip != null) {
      if (streamActiveTrip.status == _optimisticTrip!.status ||
          streamActiveTrip.status.isTerminal) {
        _optimisticTrip = null;
      }
    }

    if (activeTrip != null && activeTrip.passengerId != _loadedPassengerId) {
      unawaited(_loadPassengerForTrip(activeTrip.passengerId));
    }

    final incomingOrder = activeTrip == null
        ? _selectEligibleIncomingOrder(searchingTrips, badges)
        : null;
    if (incomingOrder != null &&
        incomingOrder.passengerId != _loadedIncomingPassengerId) {
      unawaited(_loadIncomingPassenger(incomingOrder.passengerId));
    }
    unawaited(_syncIncomingOrderAlert(incomingOrder));

    final pendingMutationsCount = ref
        .watch(hiveCacheProvider)
        .loadPendingTripMutations()
        .length;

    final isStreetBusy = isOnline && widget.details.isStreetBusy;
    final docExpiryReport = DriverDocumentExpiryEvaluator.evaluate(
      widget.details,
    );
    final isNightShift = TaxiyaDateUtils.isNightShift();
    final currentGps = _latestGps ?? widget.details.currentLocation;
    final activeRouteLeg = activeTrip != null
        ? resolveActiveTripRouteLeg(activeTrip, currentGps)
        : null;
    _scheduleActiveRouteSyncIfNeeded(activeTrip, activeRouteLeg, currentGps);
    if (activeTrip == null) {
      _tripSheetMinimized = false;
      _scheduleIncomingOrderPreviewIfNeeded(incomingOrder);
    } else {
      _previewedIncomingOrderId = null;
    }

    return Scaffold(
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Row(
                  children: [
                    TaxiyaAvatar(
                      avatarUrl: widget.profile.avatarUrl,
                      fullName: widget.profile.fullName,
                      radius: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.profile.fullName ?? 'Chofer TaxiYa',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.profile.subscriptionTier.shortTitleAr,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: widget.profile.isPremium
                                  ? scheme.primary
                                  : colors.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.workspace_premium_outlined),
                title: const Text('Planes y Suscripciones'),
                subtitle: Text(widget.profile.subscriptionTier.priceLabelAr),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const TaxiyaPlansScreen(role: TaxiyaRole.driver),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.local_fire_department_outlined),
                title: const Text('Rendimiento y zonas'),
                subtitle: const Text('Insignias y mapa de calor local'),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => DriverPerformanceScreen(
                        profile: widget.profile,
                        details: widget.details,
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.speed_rounded),
                title: const Text('Taxímetro de referencia'),
                subtitle: const Text('Cálculo privado local en tu teléfono'),
                onTap: () {
                  Navigator.of(context).pop();
                  setState(() => _showFloatingTaximeter = true);
                  if (_followUserLocation && currentGps != null) {
                    unawaited(_followDriverPosition(currentGps));
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.battery_saver_rounded),
                title: const Text('Evitar cierre en segundo plano'),
                subtitle: Text(
                  _backgroundHealth?.isFullyHealthy == false
                      ? 'Revisar batería y permisos en segundo plano'
                      : 'Estado de batería y GPS',
                ),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const DriverBackgroundDiagnosticScreen(),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.help_outline_rounded),
                title: const Text('Ayuda y guía de uso'),
                onTap: () {
                  Navigator.of(context).pop();
                  openDriverHelpScreen(
                    context: context,
                    profile: widget.profile,
                    localityName: locality?.name ?? 'Catamarca',
                    activeTripId: activeTrip?.id,
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.settings_outlined),
                title: const Text('Configuración'),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => DriverSettingsScreen(
                        onEditDossier: widget.onEditDossier,
                      ),
                    ),
                  );
                },
              ),
              const Spacer(),
              if (widget.profile.showsAds)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TaxiyaAdBannerWidget(
                    localityId: locality?.id ?? widget.profile.localityId ?? '',
                    subscriptionTier: widget.profile.subscriptionTier,
                    role: TaxiyaRole.driver,
                    compact: true,
                    onOpenSettings: () {
                      Navigator.of(context).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DriverSettingsScreen(
                            onEditDossier: widget.onEditDossier,
                          ),
                        ),
                      );
                    },
                    onOpenHelp: () {
                      Navigator.of(context).pop();
                      openDriverHelpScreen(
                        context: context,
                        profile: widget.profile,
                        localityName: locality?.name ?? 'Catamarca',
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            TaxiyaAvatar(
              avatarUrl: widget.profile.avatarUrl,
              fullName: widget.profile.fullName,
              radius: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.profile.fullName ?? 'Chofer TaxiYa',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    locality?.name ?? 'Catamarca',
                    style: TextStyle(fontSize: 12, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Tu rendimiento y logros',
            icon: const Icon(Icons.emoji_events_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DriverPerformanceScreen(
                    profile: widget.profile,
                    details: widget.details,
                  ),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Ayuda y guía de uso',
            icon: const Icon(Icons.help_outline_rounded),
            onPressed: () {
              openDriverHelpScreen(
                context: context,
                profile: widget.profile,
                localityName: locality?.name ?? 'Catamarca',
                activeTripId: activeTrip?.id,
              );
            },
          ),
          IconButton(
            tooltip: 'Configuración',
            icon: const Icon(Icons.settings_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      DriverSettingsScreen(onEditDossier: widget.onEditDossier),
                ),
              );
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          MapWidget(
            key: ValueKey<String>(widget.profile.id),
            styleUri: isDark ? MapboxStyles.DARK : MapboxStyles.MAPBOX_STREETS,
            viewport: CameraViewportState(
              center: Point(
                coordinates: Position(
                  _initialCameraCenter.lng,
                  _initialCameraCenter.lat,
                ),
              ),
              zoom: 14.5,
            ),
            onMapCreated: _onMapCreated,
          ),

          // Banners superiores (Ruta activa, Turno Nocturno, vencimiento, fallo 4G, batería)
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (activeTrip != null && _activeRouteInfo != null) ...[
                  _StatusPillBanner(
                    icon: Icons.route_rounded,
                    color: _activeRouteLegKind == DriverRouteLegKind.destination
                        ? scheme.secondary
                        : scheme.primary,
                    text:
                        '${_activeRouteInfo!.etaLabel} · ${_activeRouteInfo!.distanceLabel} · ${_activeRouteLabel ?? 'Ruta activa'}',
                  ).animate().fadeIn(duration: 200.ms),
                  const SizedBox(height: 8),
                ],
                if (_showFloatingTaximeter) ...[
                  DriverFloatingTaximeterOverlay(
                    onClose: () {
                      setState(() => _showFloatingTaximeter = false);
                      if (_followUserLocation && currentGps != null) {
                        unawaited(_followDriverPosition(currentGps));
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                ],
                if (isNightShift)
                  _StatusPillBanner(
                    icon: Icons.nights_stay_rounded,
                    color: scheme.secondary,
                    text:
                        'Turno Nocturno (${TaxiyaDateUtils.nightShiftRangeLabel(context)})',
                  ),
                if (docExpiryReport.hasAlerts) ...[
                  if (isNightShift) const SizedBox(height: 8),
                  DriverDocumentExpiryBanner(
                    details: widget.details,
                    onUpdateDocs: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DriverSettingsScreen(
                            onEditDossier: widget.onEditDossier,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                if (_gpsSyncError) ...[
                  const SizedBox(height: 8),
                  _StatusPillBanner(
                    icon: Icons.signal_wifi_bad_rounded,
                    color: colors.warning,
                    text: _ghostPausedOffline
                        ? 'Sin señal 4G. Pausamos la liberación automática y subimos tu avance al volver la señal.'
                        : 'Sin señal 4G. Guardamos tu ubicación y reintentamos al volver.',
                  ),
                ],
                if (isOnline &&
                    _backgroundHealth != null &&
                    !_backgroundHealth!.ignoringBatteryOptimizations) ...[
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              const DriverBackgroundDiagnosticScreen(),
                        ),
                      );
                    },
                    child: _StatusPillBanner(
                      icon: Icons.battery_alert_rounded,
                      color: colors.warning,
                      text:
                          'Configuración pendiente: evitá que Android cierre TaxiYa',
                      trailingIcon: Icons.chevron_right_rounded,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Dock inferior dinámico: botones flotantes + viaje activo / pedido entrante / interruptor en línea
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (incomingOrder == null)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (activeTrip == null) ...[
                                FloatingActionButton.extended(
                                  heroTag: 'driver_quick_taximeter',
                                  backgroundColor: _showFloatingTaximeter
                                      ? const Color(0xFF0B0F19)
                                      : scheme.surface,
                                  foregroundColor: _showFloatingTaximeter
                                      ? const Color(0xFFF59E0B)
                                      : scheme.onSurface,
                                  onPressed: () {
                                    setState(
                                      () => _showFloatingTaximeter =
                                          !_showFloatingTaximeter,
                                    );
                                    if (_followUserLocation &&
                                        currentGps != null) {
                                      unawaited(
                                        _followDriverPosition(currentGps),
                                      );
                                    }
                                  },
                                  icon: Icon(
                                    Icons.speed_rounded,
                                    color: _showFloatingTaximeter
                                        ? const Color(0xFFF59E0B)
                                        : scheme.primary,
                                  ),
                                  label: Text(
                                    _showFloatingTaximeter
                                        ? 'Ocultar taxímetro'
                                        : 'Taxímetro',
                                  ),
                                ),
                                if (!_followUserLocation)
                                  const SizedBox(width: 8),
                              ],
                              if (!_followUserLocation)
                                Tooltip(
                                  message: 'Mi ubicación',
                                  child: SizedBox(
                                    width: 48,
                                    height: 48,
                                    child: FloatingActionButton(
                                      heroTag: 'driver_recenter',
                                      shape: const CircleBorder(),
                                      onPressed: _recenterOnDriver,
                                      child: const Icon(
                                        Icons.my_location_rounded,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (activeTrip != null)
                      DriverActiveTripPanel(
                        trip: activeTrip,
                        passengerProfile: _passengerProfile,
                        driverLocation: currentGps,
                        pendingSyncCount: pendingMutationsCount,
                        busy: _updatingTrip,
                        minimized: _tripSheetMinimized,
                        onMinimizedChanged: (bool value) {
                          setState(() => _tripSheetMinimized = value);
                          if (_followUserLocation && currentGps != null) {
                            unawaited(_followDriverPosition(currentGps));
                          }
                        },
                        onAdvanceStatus: (TripStatus nextStatus) =>
                            _advanceTripStatus(activeTrip, nextStatus),
                        onLongWaitChoiceWait: () => _advanceTripStatus(
                          activeTrip,
                          TripStatus.waitingReturn,
                        ),
                        onLongWaitChoiceRelease: () => _advanceTripStatus(
                          activeTrip,
                          TripStatus.completed,
                          cancelReason: 'driver_released_wait',
                        ),
                        onOpenChat: () {
                          showTaxiyaTripChatSheet(
                            context: context,
                            tripId: activeTrip.id,
                            currentUserId: widget.profile.id,
                            counterpartName:
                                _passengerProfile?.fullName ?? 'Pasajero',
                            counterpartPhone: _passengerProfile?.phone,
                            quickReplies: const <String>[
                              'Estoy afuera',
                              'Estoy en la puerta',
                              'Llego en 2 minutos',
                              'Salgo para allá',
                            ],
                          );
                        },
                        onNavigate: activeRouteLeg == null
                            ? null
                            : () {
                                unawaited(
                                  TaxiyaExternalLauncher.openExternalNavigation(
                                    target: activeRouteLeg.target,
                                    label: activeRouteLeg.addressLabel,
                                  ),
                                );
                              },
                        onPanic: () => _handleDriverPanic(activeTrip),
                        onCancel: () => _cancelActiveTrip(activeTrip),
                        onOpenTaximeter: () {
                          setState(
                            () => _showFloatingTaximeter =
                                !_showFloatingTaximeter,
                          );
                          if (_followUserLocation && currentGps != null) {
                            unawaited(_followDriverPosition(currentGps));
                          }
                        },
                      )
                    else if (incomingOrder != null)
                      DriverIncomingOrderCard(
                        key: ValueKey<String>(incomingOrder.id),
                        trip: incomingOrder,
                        driverLocation: currentGps,
                        passengerProfile: _incomingPassengerProfile,
                        prioritySeconds: _maxPrioritySeconds(badges),
                        accepting: _acceptingOrder,
                        onAccept: () => _acceptIncomingOrder(incomingOrder),
                        onDismiss: () async {
                          await _stopIncomingOrderAlert();
                          if (mounted) {
                            setState(() {
                              _dismissedOrderIds.add(incomingOrder.id);
                              _followUserLocation = true;
                            });
                          }
                        },
                      )
                    else ...[
                      Card(
                        elevation: 4,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          company != null
                                              ? company.name
                                              : 'Taxista independiente',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${widget.details.carBrand ?? ''} ${widget.details.carModel ?? ''} · ${widget.details.plateNumber ?? ''}'
                                              .trim(),
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          (isStreetBusy
                                                  ? colors.warning
                                                  : (isOnline
                                                        ? colors.success
                                                        : colors.textSecondary))
                                              .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      isStreetBusy
                                          ? 'OCUPADO (CALLE)'
                                          : (isOnline
                                                ? 'EN LÍNEA'
                                                : 'FUERA DE LÍNEA'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: isStreetBusy
                                            ? colors.warning
                                            : (isOnline
                                                  ? colors.success
                                                  : colors.textSecondary),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(
                                    Icons.gps_fixed_rounded,
                                    size: 16,
                                    color: isOnline && !isStreetBusy
                                        ? colors.success
                                        : colors.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      isStreetBusy
                                          ? 'Sin pedidos de app · Seguís sumando horas'
                                          : (isOnline
                                                ? TaxiyaDateUtils.driverGpsStatusLabel(
                                                    _lastSyncAt ??
                                                        widget
                                                            .details
                                                            .lastLocationAt,
                                                  )
                                                : 'GPS pausado hasta que te conectes'),
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: isOnline && !isStreetBusy
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: isOnline && !isStreetBusy
                                            ? colors.success
                                            : colors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (isOnline) ...[
                                const SizedBox(height: 12),
                                SizedBox(
                                  height: 50,
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: isStreetBusy
                                          ? colors.warning.withValues(
                                              alpha: 0.16,
                                            )
                                          : null,
                                      foregroundColor: isStreetBusy
                                          ? colors.warning
                                          : null,
                                      side: BorderSide(
                                        color: isStreetBusy
                                            ? colors.warning
                                            : colors.border,
                                        width: 1.5,
                                      ),
                                    ),
                                    onPressed: _togglingStreetBusy
                                        ? null
                                        : _toggleStreetBusy,
                                    icon: _togglingStreetBusy
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Icon(
                                            isStreetBusy
                                                ? Icons.taxi_alert_rounded
                                                : Icons.hail_rounded,
                                          ),
                                    label: Text(
                                      isStreetBusy
                                          ? 'Ocupado (viaje de la calle) · Liberar'
                                          : 'Ocupado (viaje de la calle)',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              DriverOnlineToggleButton(
                                isOnline: isOnline,
                                busy: _togglingStatus,
                                onTap: _toggleOnline,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (widget.profile.showsAds) ...[
                        const SizedBox(height: 8),
                        TaxiyaAdBannerWidget(
                          localityId:
                              locality?.id ?? widget.profile.localityId ?? '',
                          subscriptionTier: widget.profile.subscriptionTier,
                          role: TaxiyaRole.driver,
                          onOpenSettings: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => DriverSettingsScreen(
                                  onEditDossier: widget.onEditDossier,
                                ),
                              ),
                            );
                          },
                          onOpenHelp: () {
                            openDriverHelpScreen(
                              context: context,
                              profile: widget.profile,
                              localityName: locality?.name ?? 'Catamarca',
                            );
                          },
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPillBanner extends StatelessWidget {
  const _StatusPillBanner({
    required this.icon,
    required this.color,
    required this.text,
    this.trailingIcon,
  });

  final IconData icon;
  final Color color;
  final String text;
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(14),
      elevation: 2,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.7), width: 1.2),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: 6),
              Icon(trailingIcon, color: color, size: 20),
            ],
          ],
        ),
      ),
    );
  }
}
