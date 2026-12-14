import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:taxiya_conductores/src/features/battery/driver_background_diagnostic_screen.dart';
import 'package:taxiya_conductores/src/features/documents/driver_document_alerts_banner.dart';
import 'package:taxiya_conductores/src/features/onboarding/driver_welcome_onboarding_screen.dart';
import 'package:taxiya_conductores/src/features/stats/driver_performance_screen.dart';
import 'package:taxiya_conductores/src/features/support/driver_help_screen.dart';
import 'package:taxiya_conductores/src/features/taximeter/driver_taximeter_controller.dart';
import 'package:taxiya_conductores/src/features/taximeter/driver_taximeter_screen.dart';
import 'package:taxiya_conductores/src/features/trips/driver_trip_widgets.dart';
import 'package:taxiya_conductores/src/screens/driver_auth_screen.dart';
import 'package:taxiya_conductores/src/screens/driver_onboarding_screen.dart';
import 'package:taxiya_conductores/src/screens/driver_settings_screen.dart';
import 'package:taxiya_conductores/src/screens/driver_status_gate_screen.dart';
import 'package:taxiya_conductores/src/services/driver_map_pin_renderer.dart';
import 'package:taxiya_conductores/src/services/driver_tts_service.dart';
import 'package:taxiya_conductores/src/widgets/driver_home_skeleton.dart';
import 'package:taxiya_core/taxiya_core.dart';

void main() {
  testWidgets('DriverStatusGateScreen displays pending review state', (
    WidgetTester tester,
  ) async {
    const profile = Profile(
      id: 'driver-1',
      fullName: 'Carlos Mendoza',
      phone: '+54 9 3835 412345',
      email: 'carlos@taxiya.ar',
      role: TaxiyaRole.driver,
      accountStatus: TaxiyaAccountStatus.pending,
      localityId: 'belen',
      avatarUrl: null,
      subscriptionTier: SubscriptionTier.free,
      subscriptionExpiresAt: null,
      fcmToken: null,
      themeMode: 'light',
      notifyPromos: true,
      createdAt: null,
      updatedAt: null,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: TaxiyaTheme.light,
          home: const DriverStatusGateScreen(profile: profile),
        ),
      ),
    );

    expect(find.text('Tu legajo está en revisión'), findsOneWidget);
    expect(find.text('Cerrar sesión'), findsOneWidget);
  });

  testWidgets(
    'DriverActiveTripPanel prompts decision when round-trip wait > 10 min',
    (WidgetTester tester) async {
      const trip = Trip(
        id: 'trip-2',
        passengerId: 'p1',
        driverId: 'd1',
        localityId: 'belen',
        status: TripStatus.inProgress,
        originAddress: 'Centro',
        originPoint: GeoPoint(lat: -27.6514, lng: -67.0286),
        destAddress: 'Terminal',
        destPoint: null,
        isRoundTrip: true,
        waitMinutes: 15,
        scheduledFor: null,
        cancelReason: null,
        cancelledBy: null,
        acceptedAt: null,
        startedAt: null,
        completedAt: null,
        createdAt: null,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: Scaffold(
            body: DriverActiveTripPanel(
              trip: trip,
              passengerProfile: null,
              driverLocation: null,
              pendingSyncCount: 1,
              busy: false,
              onAdvanceStatus: (_) {},
              onLongWaitChoiceWait: () {},
              onLongWaitChoiceRelease: () {},
              onOpenChat: () {},
              onPanic: () {},
              onCancel: () {},
            ),
          ),
        ),
      );

      expect(find.text('Liberar y trabajar'), findsOneWidget);
      expect(find.text('Esperar regreso'), findsOneWidget);
      expect(find.textContaining('1 cambio(s) en cola sin 4G'), findsOneWidget);
    },
  );

  testWidgets(
    'Phase 6A: DriverBackgroundDiagnosticScreen renders Motorola, Samsung & Xiaomi guides and disclosure flow',
    (WidgetTester tester) async {
      const channel = MethodChannel(
        'ar.com.taxiya.conductores/device_settings',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        switch (call.method) {
          case 'hasBackgroundLocationPermission':
            return false;
          case 'isIgnoringBatteryOptimizations':
            return false;
          case 'getDeviceManufacturer':
            return 'motorola';
          default:
            return null;
        }
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: Builder(
            builder: (BuildContext context) {
              return Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(
                      onPressed: () {
                        showBackgroundLocationDisclosureScreen(context);
                      },
                      child: const Text('Abrir divulgación'),
                    ),
                    const Expanded(child: DriverBackgroundDiagnosticScreen()),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Evitar cierre en segundo plano'), findsOneWidget);
      expect(find.text('Desactivar optimización de batería'), findsOneWidget);
      expect(find.text('Permitir ubicación todo el tiempo'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Xiaomi (MIUI / HyperOS)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Motorola'), findsOneWidget);
      expect(find.text('Samsung'), findsOneWidget);
      expect(find.text('Xiaomi (MIUI / HyperOS)'), findsOneWidget);

      await tester.tap(find.text('Abrir divulgación'));
      await tester.pumpAndSettle();

      expect(
        find.text('Necesitamos tu ubicación aunque bloquees la pantalla'),
        findsOneWidget,
      );
      expect(find.text('Continuar y conceder'), findsOneWidget);
    },
  );

  testWidgets(
    'Phase 6B: DriverIncomingOrderCard and DriverActiveTripPanel show trip needs and third-party rider',
    (WidgetTester tester) async {
      const trip = Trip(
        id: 'trip-6b-drv',
        passengerId: 'pas-1',
        driverId: 'drv-1',
        localityId: 'belen',
        status: TripStatus.accepted,
        originAddress: 'Terminal Belén',
        originPoint: GeoPoint(lat: -27.6514, lng: -67.0286),
        destAddress: 'Hospital Belén',
        destPoint: null,
        isRoundTrip: false,
        waitMinutes: null,
        scheduledFor: null,
        cancelReason: null,
        cancelledBy: null,
        acceptedAt: null,
        startedAt: null,
        completedAt: null,
        createdAt: null,
        tripNeeds: <String>['large_luggage', 'wheelchair', 'pet'],
        riderName: 'Ana Pérez',
        riderPhone: '+5493835411223',
      );

      var calledThirdParty = false;
      var whatsAppThirdParty = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  DriverIncomingOrderCard(
                    trip: trip,
                    driverLocation: const GeoPoint(lat: -27.6500, lng: -67.0280),
                    prioritySeconds: 0,
                    accepting: false,
                    onAccept: () {},
                    onDismiss: () {},
                  ),
                  const SizedBox(height: 12),
                  DriverActiveTripPanel(
                    trip: trip,
                    passengerProfile: null,
                    driverLocation: null,
                    pendingSyncCount: 0,
                    busy: false,
                    onAdvanceStatus: (_) {},
                    onLongWaitChoiceWait: () {},
                    onLongWaitChoiceRelease: () {},
                    onOpenChat: () {},
                    onPanic: () {},
                    onCancel: () {},
                    onCallThirdParty: () => calledThirdParty = true,
                    onWhatsAppThirdParty: () => whatsAppThirdParty = true,
                    onOpenTaximeter: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Equipaje grande'), findsNWidgets(2));
      expect(find.text('Silla de ruedas'), findsNWidgets(2));
      expect(find.text('Viajo con mascota'), findsNWidgets(2));
      expect(find.text('Pasajero tercero: Ana Pérez'), findsNWidgets(2));
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Taxímetro'), findsOneWidget);
      expect(find.text('Llamar'), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);
      final acceptSize = tester.getSize(find.text('Aceptar viaje'));
      expect(acceptSize.width, greaterThan(100));

      await tester.ensureVisible(find.text('Llamar'));
      await tester.tap(find.text('Llamar'));
      await tester.ensureVisible(find.text('WhatsApp'));
      await tester.tap(find.text('WhatsApp'));
      expect(calledThirdParty, isTrue);
      expect(whatsAppThirdParty, isTrue);
    },
  );

  testWidgets(
    'Phase 6C: TTS announcement, document expiry banner & local private taximeter screen work cleanly',
    (WidgetTester tester) async {
      const incoming = Trip(
        id: 'trip-tts',
        passengerId: 'pas-1',
        driverId: null,
        localityId: 'belen',
        status: TripStatus.searching,
        originAddress: 'Hospital Zonal',
        originPoint: GeoPoint(lat: -27.6514, lng: -67.0286),
        destAddress: 'Terminal',
        destPoint: null,
        isRoundTrip: false,
        waitMinutes: null,
        scheduledFor: null,
        cancelReason: null,
        cancelledBy: null,
        acceptedAt: null,
        startedAt: null,
        completedAt: null,
        createdAt: null,
        tripNeeds: <String>['large_luggage'],
      );

      final announcement = DriverTtsFormatter.buildIncomingTripAnnouncement(
        incoming,
      );
      expect(announcement, contains('Hospital Zonal'));
      expect(announcement, contains('Terminal'));
      expect(announcement, contains('equipaje grande'));

      const meterSample = DriverTaximeterState(
        baseFareArs: 1500,
        per100mArs: 150,
        perWaitMinuteArs: 100,
        distanceMeters: 540, // 5 fichas -> 750
        waitSeconds: 125, // 2 min -> 200
      );
      expect(meterSample.fichasCount, 5);
      expect(meterSample.billableWaitMinutes, 2);
      expect(meterSample.totalArs, closeTo(2450.0, 0.01));
      expect(DriverTaximeterState.formatArs(meterSample.totalArs), r'$ 2.450,00');

      final now = DateTime(2026, 12, 13);
      final expiringDetails = DriverDetails(
        userId: 'drv-1',
        companyId: null,
        dni: '30123456',
        carBrand: 'Fiat',
        carModel: 'Cronos',
        carColor: 'Blanco',
        carType: 'Sedán',
        carPhotoUrl: null,
        plateNumber: 'AE123CD',
        selfieUrl: null,
        licenseFrontUrl: null,
        licenseBackUrl: null,
        municipalPermitUrl: null,
        permitExpiryDate: DateTime(2026, 12, 10), // vencida
        licenseExpiryDate: DateTime(2026, 12, 23), // 10 días (naranja)
        insuranceExpiryDate: DateTime(2027, 1, 8), // 26 días (amarillo)
        rtvExpiryDate: DateTime(2027, 8, 1), // ok
        showPlatePublic: true,
        showPermitPublic: true,
        isOnline: false,
        currentLocation: null,
        lastLocationAt: null,
        ratingAvg: null,
        totalTrips: 0,
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: TaxiyaTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  DriverDocumentExpiryBanner(
                    details: expiringDetails,
                    nowOverride: now,
                  ),
                  const Expanded(child: DriverTaximeterScreen()),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Habilitación municipal vencida'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Herramienta referencial de uso interno. Respetá las tarifas oficiales vigentes de tu municipio',
        ),
        findsOneWidget,
      );
      expect(find.text('Iniciar conteo'), findsOneWidget);
      await tester.tap(find.byTooltip('Configurar tarifas locales'));
      await tester.pumpAndSettle();
      expect(find.text('Valores de ordenanza local'), findsOneWidget);
      expect(find.text('Guardar tarifas locales'), findsOneWidget);
    },
  );

  test('UX-1: detectDriverPhoneBrand classifies Xiaomi, Motorola, Samsung and other', () {
    expect(detectDriverPhoneBrand('Xiaomi'), DriverPhoneBrand.xiaomi);
    expect(detectDriverPhoneBrand('Redmi Note 13'), DriverPhoneBrand.xiaomi);
    expect(detectDriverPhoneBrand('POCO X6'), DriverPhoneBrand.xiaomi);
    expect(detectDriverPhoneBrand('motorola edge'), DriverPhoneBrand.motorola);
    expect(detectDriverPhoneBrand('samsung galaxy'), DriverPhoneBrand.samsung);
    expect(detectDriverPhoneBrand('TCL 40'), DriverPhoneBrand.other);
  });

  testWidgets(
    'UX-1: DriverAuthScreen removes SegmentedButton, shows register link & Crear cuenta flow',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            supabaseClientProvider.overrideWithValue(_FakeSupabaseClient()),
            localitiesProvider.overrideWith(
              (_) async => const <Locality>[
                Locality(
                  id: 'loc-belen',
                  name: 'Belén',
                  province: 'Catamarca',
                  center: GeoPoint(lat: -27.6514, lng: -67.0286),
                  radiusKm: 12.0,
                  isActive: true,
                ),
                Locality(
                  id: 'loc-andal',
                  name: 'Andalgalá',
                  province: 'Catamarca',
                  center: GeoPoint(lat: -27.5819, lng: -66.3161),
                  radiusKm: 12.0,
                  isActive: true,
                ),
              ],
            ),
          ],
          child: MaterialApp(
            theme: TaxiyaTheme.light,
            home: const DriverAuthScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SegmentedButton<bool>), findsNothing);
      expect(find.text('Ingresar'), findsOneWidget);
      expect(find.text('¿No tenés cuenta? Registrate acá'), findsOneWidget);

      await tester.ensureVisible(
        find.text('¿No tenés cuenta? Registrate acá'),
      );
      await tester.tap(find.text('¿No tenés cuenta? Registrate acá'));
      await tester.pumpAndSettle();

      expect(find.text('Crear cuenta'), findsOneWidget);
      expect(find.text('Nombre y apellido'), findsOneWidget);
      expect(find.text('Celular'), findsOneWidget);
    },
  );

  testWidgets('UX-1: DriverHomeSkeleton renders pulsing placeholders cleanly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: TaxiyaTheme.light,
        home: const DriverHomeSkeleton(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Preparando mapa y datos...'), findsOneWidget);
  });

  testWidgets(
    'UX-1: DriverOnboardingScreen starts on Paso 1 de 3 with DNI and advances to Paso 2 de 3',
    (WidgetTester tester) async {
      const pendingProfile = Profile(
        id: 'drv-onb-1',
        fullName: 'Carlos Mendoza',
        phone: '+5493835412345',
        email: 'carlos@taxiya.ar',
        role: TaxiyaRole.driver,
        accountStatus: TaxiyaAccountStatus.pending,
        localityId: 'loc-belen',
        avatarUrl: null,
        subscriptionTier: SubscriptionTier.free,
        subscriptionExpiresAt: null,
        fcmToken: null,
        themeMode: 'light',
        notifyPromos: true,
        createdAt: null,
        updatedAt: null,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hiveCacheProvider.overrideWithValue(_InMemoryOnboardingCache()),
            localitiesProvider.overrideWith(
              (_) async => const <Locality>[
                Locality(
                  id: 'loc-belen',
                  name: 'Belén',
                  province: 'Catamarca',
                  center: GeoPoint(lat: -27.6514, lng: -67.0286),
                  radiusKm: 12.0,
                  isActive: true,
                ),
              ],
            ),
            taxiCompaniesProvider.overrideWith(
              (_) async => const <TaxiCompany>[],
            ),
          ],
          child: MaterialApp(
            theme: TaxiyaTheme.light,
            home: const DriverOnboardingScreen(profile: pendingProfile),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Paso 1 de 3 · Tus datos y modalidad'),
        findsOneWidget,
      );
      expect(find.text('DNI del titular'), findsOneWidget);
      expect(find.text('Siguiente'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'DNI del titular'),
        '30123456',
      );
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();

      expect(find.text('Paso 2 de 3 · Tu vehículo'), findsOneWidget);
      expect(find.text('Foto frontal o lateral del auto'), findsOneWidget);
      expect(find.text('Anterior'), findsOneWidget);
    },
  );

  testWidgets(
    'UX-1: DriverWelcomeOnboardingScreen walks 4 slides into Permissions/Battery Assistant',
    (WidgetTester tester) async {
      const channel = MethodChannel(
        'ar.com.taxiya.conductores/device_settings',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        switch (call.method) {
          case 'hasBackgroundLocationPermission':
            return false;
          case 'isIgnoringBatteryOptimizations':
            return false;
          case 'getDeviceManufacturer':
            return 'Xiaomi';
          default:
            return null;
        }
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      var finished = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: DriverWelcomeOnboardingScreen(
            onFinished: () => finished = true,
            manufacturerLoader: () async => 'Xiaomi',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Conexión en vivo y mapa libre'), findsOneWidget);
      expect(find.text('Omitir'), findsOneWidget);

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(
        find.text('Aceptá con un toque y lectura por voz'),
        findsOneWidget,
      );

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(
        find.text('Ocupado en la calle y taxímetro privado'),
        findsOneWidget,
      );

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('30 insignias y Turno Nocturno'), findsOneWidget);
      expect(find.text('Configurar permisos'), findsOneWidget);

      await tester.tap(find.text('Configurar permisos'));
      await tester.pumpAndSettle();

      expect(find.text('Evitar cierre en segundo plano'), findsOneWidget);
      expect(find.text('Empezar a manejar'), findsOneWidget);

      await tester.tap(find.text('Empezar a manejar'));
      await tester.pump();
      expect(finished, isTrue);
    },
  );

  test(
    'UX-2: resolveActiveTripRouteLeg switches pickup -> destination -> return and heat helpers format cleanly',
    () {
      const driverPos = GeoPoint(lat: -27.6520, lng: -67.0290);
      const originPos = GeoPoint(lat: -27.6514, lng: -67.0286);
      const destPos = GeoPoint(lat: -27.6480, lng: -67.0240);

      const baseTrip = Trip(
        id: 'trip-route-1',
        passengerId: 'p1',
        driverId: 'd1',
        localityId: 'belen',
        status: TripStatus.accepted,
        originAddress: 'Plaza Belén',
        originPoint: originPos,
        destAddress: 'Terminal',
        destPoint: destPos,
        isRoundTrip: true,
        waitMinutes: 10,
        scheduledFor: null,
        cancelReason: null,
        cancelledBy: null,
        acceptedAt: null,
        startedAt: null,
        completedAt: null,
        createdAt: null,
      );

      final pickupLeg = resolveActiveTripRouteLeg(baseTrip, driverPos);
      expect(pickupLeg?.kind, DriverRouteLegKind.pickup);
      expect(pickupLeg?.start, driverPos);
      expect(pickupLeg?.target, originPos);

      final destLeg = resolveActiveTripRouteLeg(
        baseTrip.copyWith(status: TripStatus.inProgress),
        driverPos,
      );
      expect(destLeg?.kind, DriverRouteLegKind.destination);
      expect(destLeg?.start, originPos);
      expect(destLeg?.target, destPos);

      final returnLeg = resolveActiveTripRouteLeg(
        baseTrip.copyWith(status: TripStatus.waitingReturn),
        driverPos,
      );
      expect(returnLeg?.kind, DriverRouteLegKind.returnOrigin);
      expect(returnLeg?.start, destPos);
      expect(returnLeg?.target, originPos);

      expect(formatHeatHourLabel(0), '00:00');
      expect(formatHeatHourLabel(9), '09:00');
      expect(formatHeatHourLabel(23), '23:00');
      expect(
        heatCircleColorForIntensity(0.0).toARGB32(),
        const Color(0xFFFACC15).toARGB32(),
      );
      expect(
        heatCircleColorForIntensity(1.0).toARGB32(),
        const Color(0xFFEF4444).toARGB32(),
      );
    },
  );

  testWidgets(
    'UX-2: DriverActiveTripPanel Navegar toolbar, compact Apariencia selector & Help 4-step banner render cleanly',
    (WidgetTester tester) async {
      var navigateTapped = false;
      var selectedTheme = ThemeMode.system;

      const trip = Trip(
        id: 'trip-nav-1',
        passengerId: 'p1',
        driverId: 'd1',
        localityId: 'belen',
        status: TripStatus.inProgress,
        originAddress: 'Plaza',
        originPoint: GeoPoint(lat: -27.6514, lng: -67.0286),
        destAddress: 'Hospital',
        destPoint: GeoPoint(lat: -27.6480, lng: -67.0240),
        isRoundTrip: false,
        waitMinutes: null,
        scheduledFor: null,
        cancelReason: null,
        cancelledBy: null,
        acceptedAt: null,
        startedAt: null,
        completedAt: null,
        createdAt: null,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              return Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    DriverActiveTripPanel(
                      trip: trip,
                      passengerProfile: null,
                      driverLocation: const GeoPoint(
                        lat: -27.6500,
                        lng: -67.0270,
                      ),
                      pendingSyncCount: 0,
                      busy: false,
                      onAdvanceStatus: (_) {},
                      onLongWaitChoiceWait: () {},
                      onLongWaitChoiceRelease: () {},
                      onOpenChat: () {},
                      onNavigate: () => navigateTapped = true,
                      onPanic: () {},
                      onCancel: () {},
                      onOpenTaximeter: () {},
                    ),
                    const SizedBox(height: 12),
                    DriverCompactThemeSelector(
                      selected: selectedTheme,
                      onChanged: (ThemeMode m) {
                        setState(() => selectedTheme = m);
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Navegar'), findsOneWidget);
      await tester.tap(find.text('Navegar'));
      expect(navigateTapped, isTrue);

      expect(find.text('Claro'), findsOneWidget);
      expect(find.text('Oscuro'), findsOneWidget);
      expect(find.text('Sistema'), findsOneWidget);
      await tester.tap(find.text('Oscuro'));
      await tester.pumpAndSettle();
      expect(selectedTheme, ThemeMode.dark);

      const driverProfile = Profile(
        id: 'drv-help-1',
        fullName: 'Carlos Gómez',
        phone: '+5493835400001',
        email: 'chofer@taxiya.com',
        role: TaxiyaRole.driver,
        accountStatus: TaxiyaAccountStatus.active,
        localityId: 'loc-belen',
        avatarUrl: null,
        subscriptionTier: SubscriptionTier.free,
        subscriptionExpiresAt: null,
        fcmToken: null,
        themeMode: 'light',
        notifyPromos: true,
        createdAt: null,
        updatedAt: null,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taxiyaRepositoryProvider.overrideWithValue(_StubSupportRepo()),
          ],
          child: MaterialApp(
            theme: TaxiyaTheme.light,
            home: Builder(
              builder: (BuildContext context) {
                return Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () {
                        openDriverHelpScreen(
                          context: context,
                          profile: driverProfile,
                          localityName: 'Belén',
                        );
                      },
                      child: const Text('Abrir ayuda'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir ayuda'));
      await tester.pumpAndSettle();

      expect(find.text('Ver guía inicial de 4 pasos'), findsOneWidget);
      const faqQ1 = '¿Para qué sirve el botón Ocupado (viaje de la calle)?';
      const faqQ2 = '¿Cómo funciona el Taxímetro de referencia privado?';
      const faqQ3 =
          '¿Cómo activo o desactivo la lectura de pedidos en voz alta?';
      const faqQ4 =
          '¿Cómo funcionan los 6 niveles de insignias (Madera a Obsidiana)?';
      const faqQ5 = '¿Cómo uso el taxímetro sin perder de vista el mapa?';
      const faqQ6 =
          '¿Cómo minimizo la tarjeta del viaje para ver el mapa más grande?';
      for (final q in <String>[faqQ1, faqQ2, faqQ3, faqQ4, faqQ5, faqQ6]) {
        await tester.scrollUntilVisible(
          find.text(q),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(q), findsOneWidget);
      }
    },
  );

  testWidgets(
    'UX-2B: ic_stat_taxiya resources, camera padding, passenger header, visual route & asset fallbacks',
    (WidgetTester tester) async {
      for (final density in <String>[
        'mdpi',
        'hdpi',
        'xhdpi',
        'xxhdpi',
        'xxxhdpi',
      ]) {
        final iconFile = File(
          'android/app/src/main/res/drawable-$density/ic_stat_taxiya.png',
        );
        expect(
          iconFile.existsSync(),
          isTrue,
          reason: 'Falta ic_stat_taxiya.png en drawable-$density',
        );
      }

      final manifestXml = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(
        manifestXml,
        contains('com.google.firebase.messaging.default_notification_icon'),
      );
      expect(manifestXml, contains('@drawable/ic_stat_taxiya'));
      expect(
        manifestXml,
        contains('com.google.firebase.messaging.default_notification_color'),
      );

      final incomingPadding = computeDriverMapCameraPadding(
        hasActiveTrip: false,
        hasIncomingOrder: true,
        screenHeight: 800,
      );
      final activePadding = computeDriverMapCameraPadding(
        hasActiveTrip: true,
        hasIncomingOrder: false,
        screenHeight: 800,
      );
      expect(incomingPadding.bottom, greaterThanOrEqualTo(320));
      expect(activePadding.bottom, greaterThanOrEqualTo(300));

      const passengerProfile = Profile(
        id: 'pas-ux2b',
        fullName: 'María Fernanda Soria',
        phone: '+5493835499887',
        email: 'maria@taxiya.ar',
        role: TaxiyaRole.passenger,
        accountStatus: TaxiyaAccountStatus.active,
        localityId: 'belen',
        avatarUrl: 'avatar:pasajero_fem_2',
        subscriptionTier: SubscriptionTier.free,
        subscriptionExpiresAt: null,
        fcmToken: null,
        themeMode: 'light',
        notifyPromos: true,
        createdAt: null,
        updatedAt: null,
      );

      const sampleTrip = Trip(
        id: 'trip-ux2b',
        passengerId: 'pas-ux2b',
        driverId: 'drv-1',
        localityId: 'belen',
        status: TripStatus.accepted,
        originAddress: 'Plaza Olmos de Aguilera',
        originPoint: GeoPoint(lat: -27.6514, lng: -67.0286),
        destAddress: 'Hospital Zonal Belén',
        destPoint: GeoPoint(lat: -27.6480, lng: -67.0240),
        isRoundTrip: false,
        waitMinutes: null,
        scheduledFor: null,
        cancelReason: null,
        cancelledBy: null,
        acceptedAt: null,
        startedAt: null,
        completedAt: null,
        createdAt: null,
      );

      var calledPassenger = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                DriverIncomingOrderCard(
                  trip: sampleTrip,
                  passengerProfile: passengerProfile,
                  driverLocation: const GeoPoint(lat: -27.6520, lng: -67.0290),
                  prioritySeconds: 5,
                  accepting: false,
                  onAccept: () {},
                  onDismiss: () {},
                ),
                const SizedBox(height: 12),
                DriverActiveTripPanel(
                  trip: sampleTrip,
                  passengerProfile: passengerProfile,
                  driverLocation: const GeoPoint(lat: -27.6520, lng: -67.0290),
                  pendingSyncCount: 0,
                  busy: false,
                  onAdvanceStatus: (_) {},
                  onLongWaitChoiceWait: () {},
                  onLongWaitChoiceRelease: () {},
                  onOpenChat: () {},
                  onCallPassenger: () => calledPassenger = true,
                  onPanic: () {},
                  onCancel: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('María Fernanda Soria'), findsNWidgets(2));
      expect(find.text('Subida'), findsNWidgets(2));
      expect(find.text('Destino'), findsNWidgets(2));
      expect(find.text('Plaza Olmos de Aguilera'), findsNWidgets(2));
      expect(find.text('Hospital Zonal Belén'), findsNWidgets(2));
      expect(find.byType(TaxiyaAvatar), findsNWidgets(2));

      final callBtn = find.byIcon(Icons.call_rounded).first;
      await tester.ensureVisible(callBtn);
      await tester.tap(callBtn);
      expect(calledPassenger, isTrue);

      // Verificamos fallback visual de los 4 pasos de bienvenida y guías por marca.
      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: DriverWelcomeOnboardingScreen(
            onFinished: () {},
            initialBrand: DriverPhoneBrand.xiaomi,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Conexión en vivo y mapa libre'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();
      }
      expect(find.text('30 insignias y Turno Nocturno'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: const DriverBackgroundDiagnosticScreen(
            initialBrand: DriverPhoneBrand.motorola,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Guía paso a paso según tu teléfono'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Pasá batería a "Sin restricciones"'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Pasá batería a "Sin restricciones"'), findsOneWidget);
    },
  );

  testWidgets(
    'UX-2B fix: high-DPI 3x pins & accurate passenger status subtitle across trip stages',
    (WidgetTester tester) async {
      expect(DriverMapPinRenderer.pinRenderScale, 3.0);
      expect(DriverMapPinRenderer.defaultTaxiIconSize, greaterThanOrEqualTo(1.0));
      expect(
        DriverMapPinRenderer.defaultTripPinIconSize,
        greaterThanOrEqualTo(1.0),
      );

      final renderer = DriverMapPinRenderer();
      await tester.runAsync(() async {
        final taxiBytes = await renderer.taxiPin(isOnline: true);
        final pickupBytes = await renderer.pickupPin();
        final destBytes = await renderer.destinationPin();

        for (final bytes in <Uint8List>[taxiBytes, pickupBytes, destBytes]) {
          final ihdr = ByteData.sublistView(bytes);
          // Verifica firma PNG (0x89504E47) y dimensiones >= 180x120 px (3x).
          expect(ihdr.getUint32(0), 0x89504E47);
          final width = ihdr.getUint32(16);
          final height = ihdr.getUint32(20);
          expect(width, greaterThanOrEqualTo(180));
          expect(height, greaterThanOrEqualTo(120));
        }
      });

      Trip tripWithStatus(TripStatus status) => Trip(
        id: 'trip-sub-${status.name}',
        passengerId: 'pas-sub-1',
        driverId: 'drv-1',
        localityId: 'belen',
        status: status,
        originAddress: 'Plaza Belén',
        originPoint: const GeoPoint(lat: -27.6514, lng: -67.0286),
        destAddress: 'Hospital',
        destPoint: const GeoPoint(lat: -27.6480, lng: -67.0240),
        isRoundTrip: false,
        waitMinutes: null,
        scheduledFor: null,
        cancelReason: null,
        cancelledBy: null,
        acceptedAt: null,
        startedAt: null,
        completedAt: null,
        createdAt: null,
      );

      expect(
        resolveActiveTripPassengerSubtitle(tripWithStatus(TripStatus.accepted)),
        'Esperando recogida',
      );
      expect(
        resolveActiveTripPassengerSubtitle(tripWithStatus(TripStatus.arriving)),
        'Esperando recogida',
      );
      expect(
        resolveActiveTripPassengerSubtitle(tripWithStatus(TripStatus.inDoor)),
        'En la puerta',
      );
      expect(
        resolveActiveTripPassengerSubtitle(
          tripWithStatus(TripStatus.inProgress),
        ),
        'Pasajero a bordo',
      );
      expect(
        resolveActiveTripPassengerSubtitle(
          tripWithStatus(TripStatus.waitingReturn),
        ),
        'En espera para regreso',
      );

      for (final pair in <(TripStatus, String)>[
        (TripStatus.accepted, 'Esperando recogida'),
        (TripStatus.inDoor, 'En la puerta'),
        (TripStatus.inProgress, 'Pasajero a bordo'),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: TaxiyaTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: DriverActiveTripPanel(
                  trip: tripWithStatus(pair.$1),
                  passengerProfile: null,
                  driverLocation: null,
                  pendingSyncCount: 0,
                  busy: false,
                  onAdvanceStatus: (_) {},
                  onLongWaitChoiceWait: () {},
                  onLongWaitChoiceRelease: () {},
                  onOpenChat: () {},
                  onPanic: () {},
                  onCancel: () {},
                ),
              ),
            ),
          ),
        );
        expect(find.text(pair.$2), findsOneWidget);
        if (pair.$1 != TripStatus.inProgress) {
          expect(find.text('Pasajero a bordo'), findsNothing);
        }
      }
    },
  );

  testWidgets(
    'UX-2C: minimizable trip panel, floating taximeter overlay, dynamic padding & online toggle animation',
    (WidgetTester tester) async {
      final minPadding = computeDriverMapCameraPadding(
        hasActiveTrip: true,
        hasIncomingOrder: false,
        screenHeight: 800,
        isTripSheetMinimized: true,
        hasFloatingTaximeter: true,
      );
      expect(minPadding.bottom, 196.0);
      expect(minPadding.top, greaterThanOrEqualTo(220.0));

      const activeTrip = Trip(
        id: 'trip-ux2c',
        passengerId: 'pas-1',
        driverId: 'drv-1',
        localityId: 'belen',
        status: TripStatus.accepted,
        originAddress: 'Plaza Belén',
        originPoint: GeoPoint(lat: -27.6514, lng: -67.0286),
        destAddress: 'Hospital Belén',
        destPoint: GeoPoint(lat: -27.6480, lng: -67.0240),
        isRoundTrip: false,
        waitMinutes: null,
        scheduledFor: null,
        cancelReason: null,
        cancelledBy: null,
        acceptedAt: null,
        startedAt: null,
        completedAt: null,
        createdAt: null,
      );

      var closedOverlay = false;
      var onlineState = false;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: TaxiyaTheme.light,
            home: StatefulBuilder(
              builder: (BuildContext context, StateSetter setLocal) {
                return Scaffold(
                  body: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      DriverFloatingTaximeterOverlay(
                        onClose: () => closedOverlay = true,
                      ),
                      const SizedBox(height: 12),
                      DriverActiveTripPanel(
                        trip: activeTrip,
                        passengerProfile: null,
                        driverLocation: null,
                        pendingSyncCount: 0,
                        busy: false,
                        onAdvanceStatus: (_) {},
                        onLongWaitChoiceWait: () {},
                        onLongWaitChoiceRelease: () {},
                        onOpenChat: () {},
                        onNavigate: () {},
                        onOpenTaximeter: () {},
                        onPanic: () {},
                        onCancel: () {},
                      ),
                      const SizedBox(height: 12),
                      DriverOnlineToggleButton(
                        isOnline: onlineState,
                        busy: false,
                        onTap: () => setLocal(() => onlineState = !onlineState),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Cápsula digital flotante: dígitos ámbar + botones compactos + engranaje -> hoja de tarifas.
      expect(find.text('DETENIDO'), findsOneWidget);
      expect(find.text('Iniciar'), findsOneWidget);
      expect(find.text('Reiniciar'), findsOneWidget);
      await tester.tap(find.byTooltip('Configurar tarifas locales'));
      await tester.pumpAndSettle();
      expect(find.text('Valores de ordenanza local'), findsOneWidget);
      await tester.tap(find.text('Guardar tarifas locales'));
      await tester.pumpAndSettle();
      expect(
        find.text('Valores locales guardados en tu teléfono.'),
        findsOneWidget,
      );
      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold)),
      ).clearSnackBars();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Cerrar taxímetro'));
      await tester.pump();
      expect(closedOverlay, isTrue);

      // Panel minimizable: al minimizar oculta detalle pero conserva botón principal y Tab Bar de 5 íconos.
      expect(find.text('Plaza Belén'), findsOneWidget);
      expect(find.text('Voy en camino al origen'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Minimizar tarjeta'));
      await tester.tap(find.byTooltip('Minimizar tarjeta'));
      await tester.pumpAndSettle();

      expect(find.text('Plaza Belén'), findsNothing);
      expect(find.text('Voy en camino al origen'), findsOneWidget);
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Navegar'), findsOneWidget);
      expect(find.text('Taxímetro'), findsOneWidget);
      expect(find.text('Pánico'), findsOneWidget);
      expect(find.text('Cancelar'), findsOneWidget);

      await tester.tap(find.byTooltip('Expandir tarjeta'));
      await tester.pumpAndSettle();
      expect(find.text('Plaza Belén'), findsOneWidget);

      // Botón animado En línea / Fuera de línea.
      expect(find.text('Fuera de línea · Tocá para conectarte'), findsOneWidget);
      await tester.ensureVisible(find.byType(DriverOnlineToggleButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DriverOnlineToggleButton));
      await tester.pumpAndSettle();
      expect(find.text('En línea · Tocá para desconectarte'), findsOneWidget);
    },
  );
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}

class _StubSupportRepo extends TaxiyaRepository {
  _StubSupportRepo()
    : super(client: _FakeSupabaseClient(), cache: const HiveCacheService());

  @override
  Future<List<SupportTicket>> fetchMySupportTickets(String userId) async =>
      const <SupportTicket>[];
}

class _InMemoryOnboardingCache extends HiveCacheService {
  @override
  String? get driverMobileUnit => null;

  @override
  Future<void> setDriverMobileUnit(String? value) async {}
}
