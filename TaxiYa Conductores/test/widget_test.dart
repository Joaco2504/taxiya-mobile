import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taxiya_conductores/src/features/battery/driver_background_diagnostic_screen.dart';
import 'package:taxiya_conductores/src/features/trips/driver_trip_widgets.dart';
import 'package:taxiya_conductores/src/screens/driver_status_gate_screen.dart';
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
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Equipaje grande'), findsNWidgets(2));
      expect(find.text('Silla de ruedas'), findsNWidgets(2));
      expect(find.text('Viajo con mascota'), findsNWidgets(2));
      expect(find.text('Pasajero tercero: Ana Pérez'), findsNWidgets(2));
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Llamar'), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);

      await tester.ensureVisible(find.text('Llamar'));
      await tester.tap(find.text('Llamar'));
      await tester.ensureVisible(find.text('WhatsApp'));
      await tester.tap(find.text('WhatsApp'));
      expect(calledThirdParty, isTrue);
      expect(whatsAppThirdParty, isTrue);
    },
  );
}
