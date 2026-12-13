import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:taxiya_core/taxiya_core.dart';
import 'package:taxiya_pasajeros/src/features/simple_mode/passenger_simple_home_view.dart';
import 'package:taxiya_pasajeros/src/features/trips/passenger_active_trip_card.dart';
import 'package:taxiya_pasajeros/src/features/trips/passenger_trip_history_screen.dart';
import 'package:taxiya_pasajeros/src/screens/passenger_blocked_screen.dart';

void main() {
  testWidgets('PassengerBlockedScreen shows suspended account message', (
    WidgetTester tester,
  ) async {
    const profile = Profile(
      id: 'passenger-1',
      fullName: 'Lucía Carrizo',
      phone: '+54 9 3835 412345',
      email: 'lucia@taxiya.ar',
      role: TaxiyaRole.passenger,
      accountStatus: TaxiyaAccountStatus.suspended,
      localityId: 'andalgala',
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
          home: const PassengerBlockedScreen(profile: profile),
        ),
      ),
    );

    expect(find.text('Tu cuenta está suspendida'), findsOneWidget);
    expect(find.text('Cerrar sesión'), findsOneWidget);
  });

  testWidgets(
    'PassengerActiveTripCard displays driver info and privacy-masked plate',
    (WidgetTester tester) async {
      const trip = Trip(
        id: 'trip-1',
        passengerId: 'p1',
        driverId: 'd1',
        localityId: 'belen',
        status: TripStatus.arriving,
        originAddress: 'Plaza Olmos',
        originPoint: GeoPoint(lat: -27.6514, lng: -67.0286),
        destAddress: 'Hospital Belén',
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

      const summary = DriverPublicSummary(
        driverId: 'd1',
        fullName: 'Carlos Gómez',
        phone: '+5493835400001',
        avatarUrl: null,
        companyName: null,
        companyBadgeColor: null,
        carBrand: 'Fiat',
        carModel: 'Cronos',
        carColor: 'Blanco',
        carType: 'Sedán',
        carPhotoUrl: null,
        plateNumber: 'AE123CD',
        municipalMobileNum: '01',
        showPlatePublic: false,
        showPermitPublic: true,
        ratingAvg: 4.9,
        totalTrips: 25,
        currentLocation: null,
        lastLocationAt: null,
        activeBadges: <DriverBadge>[
          DriverBadge(
            id: 'b1',
            driverId: 'd1',
            rawCode: 'local_fav',
            badgeCode: DriverBadgeCode.localFav,
            level: BadgeLevel.oro,
            awardedAt: null,
            expiresAt: null,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: Scaffold(
            body: PassengerActiveTripCard(
              trip: trip,
              driverSummary: summary,
              onOpenChat: () {},
              onShareWhatsApp: () {},
              onPanic: () {},
              onCancelTrip: () {},
              onInspectCarPhoto: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Carlos Gómez'), findsOneWidget);
      expect(find.textContaining('Favorito del Pueblo · Oro'), findsOneWidget);
      expect(
        find.textContaining('Patente oculta por privacidad'),
        findsOneWidget,
      );
      expect(find.text('Ida y vuelta (15 min)'), findsOneWidget);
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Compartir'), findsOneWidget);
      expect(find.text('Pánico'), findsOneWidget);
    },
  );

  testWidgets(
    'Phase 6A: Pasajeros omits ACCESS_BACKGROUND_LOCATION and keeps Pánico accessible when assigned',
    (WidgetTester tester) async {
      final manifest = File('android/app/src/main/AndroidManifest.xml');
      expect(manifest.existsSync(), isTrue);
      final xml = manifest.readAsStringSync();
      expect(xml.contains('ACCESS_FINE_LOCATION'), isTrue);
      expect(xml.contains('ACCESS_COARSE_LOCATION'), isTrue);
      expect(xml.contains('ACCESS_BACKGROUND_LOCATION'), isFalse);

      const tripWithoutSummaryLoaded = Trip(
        id: 'trip-2',
        passengerId: 'p1',
        driverId: 'd1',
        localityId: 'belen',
        status: TripStatus.inProgress,
        originAddress: 'Plaza Olmos',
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
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: Scaffold(
            body: PassengerActiveTripCard(
              trip: tripWithoutSummaryLoaded,
              driverSummary: null,
              onOpenChat: () {},
              onShareWhatsApp: () {},
              onPanic: () {},
              onCancelTrip: () {},
              onInspectCarPhoto: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Pánico'), findsOneWidget);
    },
  );

  testWidgets(
    'Phase 6B: Reinforced driver card displays security banner, plate box & 2-min fallback',
    (WidgetTester tester) async {
      final launchedUris = <Uri>[];
      const assignedTrip = Trip(
        id: 'trip-6b-card',
        passengerId: 'p1',
        driverId: 'd1',
        localityId: 'belen',
        status: TripStatus.accepted,
        originAddress: 'Plaza Olmos',
        originPoint: GeoPoint(lat: -27.6514, lng: -67.0286),
        destAddress: 'Hospital',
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
        tripNeeds: <String>['wheelchair'],
        riderName: 'Rosa Díaz',
        riderPhone: '3835445566',
      );

      const summary = DriverPublicSummary(
        driverId: 'd1',
        fullName: 'Carlos Gómez',
        phone: '+5493835400001',
        avatarUrl: null,
        companyName: null,
        companyBadgeColor: null,
        carBrand: 'Fiat',
        carModel: 'Cronos',
        carColor: 'Blanco',
        carType: 'Sedán',
        carPhotoUrl: null,
        plateNumber: 'AE123CD',
        municipalMobileNum: '01',
        showPlatePublic: true,
        showPermitPublic: true,
        ratingAvg: 4.9,
        totalTrips: 25,
        currentLocation: null,
        lastLocationAt: null,
        activeBadges: <DriverBadge>[],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  PassengerActiveTripCard(
                    trip: assignedTrip,
                    driverSummary: summary,
                    onOpenChat: () {},
                    onShareWhatsApp: () {},
                    onPanic: () {},
                    onCancelTrip: () {},
                    onInspectCarPhoto: (_) {},
                  ),
                  const SizedBox(height: 12),
                  PassengerActiveTripCard(
                    trip: const Trip(
                      id: 'trip-6b-search',
                      passengerId: 'p1',
                      driverId: null,
                      localityId: 'belen',
                      status: TripStatus.searching,
                      originAddress: 'Terminal Belén',
                      originPoint: GeoPoint(lat: -27.6514, lng: -67.0286),
                      destAddress: null,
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
                    ),
                    driverSummary: null,
                    showNoDriverFallback: true,
                    localityName: 'Belén',
                    localityCompanies: const <TaxiCompany>[
                      TaxiCompany(
                        id: 'c1',
                        localityId: 'belen',
                        name: 'Empresa Privada Belén 1',
                        badgeColor: '#0284C7',
                        logoUrl: null,
                        isActive: true,
                        phone: '+5493835412345',
                      ),
                    ],
                    urlLauncherOverride: (Uri uri) async {
                      launchedUris.add(uri);
                      return true;
                    },
                    onOpenChat: () {},
                    onShareWhatsApp: () {},
                    onPanic: () {},
                    onCancelTrip: () {},
                    onInspectCarPhoto: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(
        find.text('Comprobá la patente y el color del auto antes de subir'),
        findsOneWidget,
      );
      expect(find.text('Taxi independiente'), findsOneWidget);
      expect(find.textContaining('PATENTE AE123CD'), findsOneWidget);
      expect(find.textContaining('Color: Blanco'), findsOneWidget);
      expect(find.text('Silla de ruedas'), findsOneWidget);
      expect(find.textContaining('Viaja: Rosa Díaz'), findsOneWidget);

      expect(find.text('Pasaron 2 minutos sin respuesta'), findsOneWidget);
      expect(find.text('Empresa Privada Belén 1'), findsOneWidget);
      await tester.ensureVisible(find.text('WhatsApp soporte'));
      await tester.tap(find.text('WhatsApp soporte'));
      await tester.pump();
      expect(launchedUris.any((Uri u) => u.host == 'wa.me'), isTrue);
    },
  );

  testWidgets(
    'Phase 6B: History lost-item button appears only within 24h & Simple Mode renders giant buttons cleanly',
    (WidgetTester tester) async {
      final now = DateTime(2026, 12, 13, 18, 0);
      const profile = Profile(
        id: 'p1',
        fullName: 'Laura Díaz',
        phone: '+5493835400002',
        email: 'laura@taxiya.ar',
        role: TaxiyaRole.passenger,
        accountStatus: TaxiyaAccountStatus.active,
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

      final fakeRepo = _FakePassengerHistoryRepo();
      final trips = <Trip>[
        Trip(
          id: 't-recent',
          passengerId: 'p1',
          driverId: 'd1',
          localityId: 'belen',
          status: TripStatus.completed,
          originAddress: 'Plaza Belén',
          originPoint: const GeoPoint(lat: -27.6514, lng: -67.0286),
          destAddress: 'Hospital',
          destPoint: null,
          isRoundTrip: false,
          waitMinutes: null,
          scheduledFor: null,
          cancelReason: null,
          cancelledBy: null,
          acceptedAt: null,
          startedAt: null,
          completedAt: now.subtract(const Duration(hours: 2)),
          createdAt: now.subtract(const Duration(hours: 2)),
        ),
        Trip(
          id: 't-old',
          passengerId: 'p1',
          driverId: 'd1',
          localityId: 'belen',
          status: TripStatus.completed,
          originAddress: 'Terminal',
          originPoint: const GeoPoint(lat: -27.6514, lng: -67.0286),
          destAddress: 'Barrio Sur',
          destPoint: null,
          isRoundTrip: false,
          waitMinutes: null,
          scheduledFor: null,
          cancelReason: null,
          cancelledBy: null,
          acceptedAt: null,
          startedAt: null,
          completedAt: now.subtract(const Duration(hours: 30)),
          createdAt: now.subtract(const Duration(hours: 30)),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: TaxiyaTheme.light,
            home: PassengerTripHistoryScreen(
              profile: profile,
              localityName: 'Belén',
              tripsOverride: trips,
              nowOverride: now,
              repositoryOverride: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Olvidé algo en este auto'), findsOneWidget);
      expect(
        find.textContaining('vence a las 24 hs de finalizado'),
        findsOneWidget,
      );

      await tester.tap(find.text('Olvidé algo en este auto'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'Dejé una campera negra en el asiento de atrás',
      );
      await tester.tap(find.text('Enviar reporte'));
      await tester.pumpAndSettle();
      expect(fakeRepo.createdTickets, 1);
      expect(find.text('Escribir a soporte TaxiYa'), findsOneWidget);

      var exitedSimple = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: TaxiyaTheme.applySimpleMode(TaxiyaTheme.light),
          builder: (BuildContext context, Widget? child) {
            return MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.25)),
              child: child!,
            );
          },
          home: PassengerSimpleHomeView(
            profile: profile,
            locality: const Locality(
              id: 'belen',
              name: 'Belén',
              province: 'Catamarca',
              center: CatamarcaDefaults.belen,
              radiusKm: 12,
              isActive: true,
            ),
            onlineDriversCount: 4,
            activeTrip: null,
            assignedDriverSummary: null,
            homeLandmark: null,
            pendingReturnBase: null,
            submittingTrip: false,
            showNoDriverFallback: false,
            localityCompanies: const <TaxiCompany>[],
            isFavoriteDriver: false,
            onExitSimpleMode: () => exitedSimple = true,
            onRequestHomeTrip: (_) {},
            onConfigureHomeLandmark: () {},
            onRequestHereTrip: () {},
            onRequestPriorityReturn: (_) {},
            onOpenHistory: () {},
            onOpenSettings: () {},
            onOpenHelp: () {},
            onOpenChat: () {},
            onShareWhatsApp: () {},
            onPanic: () {},
            onCancelTrip: () {},
            onInspectCarPhoto: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mandame un taxi a casa'), findsOneWidget);
      expect(find.text('Pedir taxi donde estoy ahora'), findsOneWidget);
      expect(find.text('Modo normal'), findsOneWidget);
      await tester.tap(find.text('Modo normal'));
      expect(exitedSimple, isTrue);
    },
  );
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}

class _FakePassengerHistoryRepo extends TaxiyaRepository {
  _FakePassengerHistoryRepo()
    : super(client: _FakeSupabaseClient(), cache: const HiveCacheService());

  int createdTickets = 0;

  @override
  Future<DriverPublicSummary?> fetchDriverAssignedSummary(
    String driverId,
  ) async => null;

  @override
  Future<SupportTicket> createSupportTicket({
    required String userId,
    String? tripId,
    String? localityId,
    required String category,
    required String description,
    bool isEmergency = false,
  }) async {
    createdTickets++;
    return SupportTicket(
      id: 'ticket-$createdTickets',
      userId: userId,
      tripId: tripId,
      localityId: localityId,
      category: category,
      description: description,
      isEmergency: isEmergency,
      status: SupportTicketStatus.open,
      createdAt: DateTime.now(),
    );
  }
}
