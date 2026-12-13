import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:taxiya_core/taxiya_core.dart';

void main() {
  group('PostGIS & Catamarca coordinates', () {
    test('parses EWKT/WKT and GeoJSON points accurately', () {
      final fromWkt = parsePostGisPoint('SRID=4326;POINT(-67.0286 -27.6514)');
      expect(fromWkt, isNotNull);
      expect(fromWkt!.lat, closeTo(-27.6514, 0.0001));
      expect(fromWkt.lng, closeTo(-67.0286, 0.0001));

      final fromGeoJson = parsePostGisPoint(<String, dynamic>{
        'type': 'Point',
        'coordinates': <double>[-66.3161, -27.5819],
      });
      expect(fromGeoJson, isNotNull);
      expect(fromGeoJson!.lat, closeTo(-27.5819, 0.0001));
      expect(fromGeoJson.lng, closeTo(-66.3161, 0.0001));
    });

    test('builds valid PostGIS EWKT point string', () {
      final ewkt = toPostGisEwkt(-27.6514, -67.0286);
      expect(ewkt, 'SRID=4326;POINT(-67.0286 -27.6514)');
    });

    test('calculates Haversine distance > 0 between Belén and Andalgalá', () {
      final meters = haversineDistanceMeters(
        CatamarcaDefaults.belen.lat,
        CatamarcaDefaults.belen.lng,
        CatamarcaDefaults.andalgala.lat,
        CatamarcaDefaults.andalgala.lng,
      );
      expect(meters, greaterThan(60000));
      expect(meters, lessThan(90000));
    });
  });

  group('Catalogs, Models & Date formatting', () {
    test(
      'provides 12 passenger and 12 driver avatars with package asset paths',
      () {
        expect(TaxiyaAvatars.passengerCatalog.length, 12);
        expect(TaxiyaAvatars.driverCatalog.length, 12);
        expect(TaxiyaAvatars.allCatalog.length, 24);
        expect(
          TaxiyaAvatars.passengerCatalog.first.assetPath,
          'packages/taxiya_core/assets/avatars/pasajero_masc_1.png',
        );
        expect(
          TaxiyaAvatars.driverCatalog.first.assetPath,
          'packages/taxiya_core/assets/avatars/conductor_masc_1.png',
        );
        expect(
          TaxiyaAvatars.fromUri('preset://pasajero_fem_6')?.fileName,
          'pasajero_fem_6.png',
        );
        expect(
          TaxiyaAvatars.fromUri('preset://conductor_fem_4')?.fileName,
          'conductor_fem_4.png',
        );
        expect(
          TaxiyaAvatars.fromUri('preset://avatar_01')?.id,
          'conductor_masc_1',
        );
        expect(TaxiyaAvatars.fromUri('preset://unknown'), isNull);
      },
    );

    test('parses DriverDetails dni and checks hasCompleteDossier', () {
      final complete = DriverDetails.fromJson(<String, dynamic>{
        'user_id': 'u1',
        'dni': '30123456',
        'municipal_mobile_num': 'Móvil 01',
        'selfie_url': 'u1/selfie.png',
        'license_front_url': 'u1/front.png',
        'license_back_url': 'u1/back.png',
        'municipal_permit_url': 'u1/permit.png',
        'car_photo_url': 'https://example.com/car.png',
        'plate_number': 'AE123CD',
        'permit_expiry_date': '2027-05-18',
      });
      expect(complete.dni, '30123456');
      expect(complete.municipalMobileNum, 'Móvil 01');
      expect(complete.hasCompleteDossier, isTrue);

      final missingDni = DriverDetails.fromJson(<String, dynamic>{
        'user_id': 'u2',
        'selfie_url': 'u2/selfie.png',
        'license_front_url': 'u2/front.png',
        'license_back_url': 'u2/back.png',
        'municipal_permit_url': 'u2/permit.png',
        'car_photo_url': 'https://example.com/car.png',
        'plate_number': 'AE123CD',
        'permit_expiry_date': '2027-05-18',
      });
      expect(missingDni.hasCompleteDossier, isFalse);
    });

    test('detects Turno Nocturno window 00:00 to 06:00', () {
      expect(TaxiyaDateUtils.isNightShift(DateTime(2026, 1, 1, 2, 30)), isTrue);
      expect(
        TaxiyaDateUtils.isNightShift(DateTime(2026, 1, 1, 14, 0)),
        isFalse,
      );
      expect(
        TaxiyaDateUtils.formatDateAr(DateTime(2026, 11, 17)),
        '17/11/2026',
      );
    });
  });

  group('Phase 4 Trip, Gamification, Audio & External Launchers', () {
    test(
      'parses Trip with Fase 4 statuses, round-trip wait_minutes and chat 15m lock',
      () {
        final now = DateTime.now();
        final recentCompleted = Trip.fromJson(<String, dynamic>{
          'id': 't1',
          'passenger_id': 'p1',
          'driver_id': 'd1',
          'locality_id': 'loc1',
          'status': 'completed',
          'origin_address': 'Plaza Olmos',
          'origin_point': 'SRID=4326;POINT(-67.0286 -27.6514)',
          'dest_address': 'Hospital Belén',
          'dest_point': 'SRID=4326;POINT(-67.0300 -27.6540)',
          'is_round_trip': true,
          'wait_minutes': 15,
          'completed_at': now
              .subtract(const Duration(minutes: 10))
              .toIso8601String(),
          'created_at': now
              .subtract(const Duration(minutes: 20))
              .toIso8601String(),
        });
        expect(recentCompleted.status, TripStatus.completed);
        expect(recentCompleted.isRoundTrip, isTrue);
        expect(recentCompleted.waitMinutes, 15);
        expect(recentCompleted.isChatWritable, isTrue);

        final oldCancelled = Trip.fromJson(<String, dynamic>{
          'id': 't2',
          'passenger_id': 'p1',
          'driver_id': 'd1',
          'status': 'cancelled',
          'completed_at': now
              .subtract(const Duration(minutes: 18))
              .toIso8601String(),
        });
        expect(oldCancelled.status, TripStatus.cancelled);
        expect(oldCancelled.isChatWritable, isFalse);

        expect(TripStatus.fromString('searching'), TripStatus.searching);
        expect(TripStatus.fromString('in_door'), TripStatus.inDoor);
        expect(
          TripStatus.fromString('waiting_return'),
          TripStatus.waitingReturn,
        );
      },
    );

    test('evaluates scheduled dispatch 30-minute threshold accurately', () {
      final refNow = DateTime(2026, 11, 18, 10, 0);
      final futureScheduled = Trip.fromJson(<String, dynamic>{
        'id': 's1',
        'passenger_id': 'p1',
        'status': 'searching',
        'is_round_trip': false,
        'scheduled_for': DateTime(2026, 11, 18, 11, 0).toIso8601String(),
      });
      expect(futureScheduled.isScheduledStillDormant(refNow), isTrue);
      expect(futureScheduled.isReadyForDriverDispatch(refNow), isFalse);

      final dueSoon = Trip.fromJson(<String, dynamic>{
        'id': 's2',
        'passenger_id': 'p1',
        'status': 'searching',
        'is_round_trip': false,
        'scheduled_for': DateTime(2026, 11, 18, 10, 25).toIso8601String(),
      });
      expect(dueSoon.isScheduledStillDormant(refNow), isFalse);
      expect(dueSoon.isReadyForDriverDispatch(refNow), isTrue);
    });

    test('computes driver metrics, night shift count and badges cleanly', () {
      final refNow = DateTime(2026, 11, 18, 14, 0);
      final trips = <Trip>[
        for (var i = 0; i < 20; i++)
          Trip(
            id: 'trip-$i',
            passengerId: 'p1',
            driverId: 'd1',
            localityId: 'loc1',
            status: TripStatus.completed,
            originAddress: 'Centro',
            originPoint: null,
            destAddress: 'Barrio Sur',
            destPoint: null,
            isRoundTrip: false,
            waitMinutes: null,
            scheduledFor: null,
            cancelReason: null,
            cancelledBy: null,
            acceptedAt: i < 5
                ? DateTime(2026, 11, 18, 2, 10)
                : DateTime(2026, 11, 18, 12 + (i % 6), 0),
            startedAt: i < 5
                ? DateTime(2026, 11, 18, 2, 15)
                : DateTime(2026, 11, 18, 12 + (i % 6), 4),
            completedAt: refNow.subtract(Duration(minutes: i * 10)),
            createdAt: refNow.subtract(Duration(minutes: i * 10)),
          ),
      ];
      final ratings = List<TripRating>.generate(
        15,
        (int i) => TripRating(
          id: 'r-$i',
          tripId: 'trip-$i',
          passengerId: 'p1',
          driverId: 'd1',
          stars: 5,
          comment: null,
          createdAt: refNow,
        ),
      );

      final stats = DriverStatsCalculator.compute(
        driverId: 'd1',
        period: StatsPeriod.week,
        trips: trips,
        ratings: ratings,
        onlineHoursInPeriod: 12.5,
        now: refNow,
      );

      expect(stats.completedTrips, 20);
      expect(stats.nightShiftTrips, 5);
      expect(stats.noCancelStreak, 20);
      expect(stats.averageRating, 5.0);
      expect(stats.earnedBadgeCodes, containsAll(DriverBadgeCode.values));
      expect(
        stats.badgeProgress[DriverBadgeCode.punctual]?.currentLevel,
        BadgeLevel.cobre,
      );
      expect(
        stats.badgeProgress[DriverBadgeCode.nightShift]?.currentLevel,
        BadgeLevel.madera,
      );
      expect(stats.maxPriorityAdvantageSeconds, 2);
      expect(stats.hasOrderPriorityReward, isTrue);
      expect(stats.hasGoldBorderReward, isFalse);
      expect(stats.hasZoneStatsReward, isFalse);

      // Con umbrales personalizados menores se desbloquea Diamante/Obsidiana y recompensas máximas
      final customCfgs = <DriverBadgeCode, BadgeConfig>{
        for (final code in DriverBadgeCode.values)
          code: BadgeConfig(
            id: 'c-${code.code}',
            localityId: 'loc1',
            badgeCode: code,
            thresholds: const <int>[1, 2, 3, 4, 5, 10],
          ),
      };
      final maxed = DriverStatsCalculator.compute(
        driverId: 'd1',
        period: StatsPeriod.week,
        trips: trips,
        ratings: ratings,
        onlineHoursInPeriod: 12.5,
        badgeConfigs: customCfgs,
        now: refNow,
      );
      expect(maxed.highestBadgeLevel, BadgeLevel.obsidiana);
      expect(maxed.maxPriorityAdvantageSeconds, 8);
      expect(maxed.orderHoldDelaySeconds, 0);
      expect(maxed.hasGoldBorderReward, isTrue);
      expect(maxed.hasZoneStatsReward, isTrue);

      expect(
        DriverBadgeCode.punctual.assetFileName(BadgeLevel.madera),
        'puntual_1_madera.png',
      );
      expect(
        DriverBadgeCode.localFav.assetFileName(BadgeLevel.cobre),
        'favorito_2_cobre.png',
      );
      expect(
        DriverBadgeCode.impeccable.assetFileName(BadgeLevel.oro),
        'impecable_4_oro.png',
      );
      expect(
        DriverBadgeCode.nightShift.assetFileName(BadgeLevel.diamante),
        'nocturno_5_diamante.png',
      );
      expect(
        DriverBadgeCode.veteran.assetFileName(BadgeLevel.obsidiana),
        'veterano_6_obsidiana.png',
      );
    });

    test('synthesizes valid PCM WAV headers and formats WhatsApp URLs', () {
      final wav = TaxiyaSoundGenerator.buildChimeWav();
      expect(wav.length, greaterThan(44));
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');

      final waUri = TaxiyaExternalLauncher.buildWhatsAppUri(
        phoneDigits: '03835412345',
        message: 'Hola soporte',
      );
      expect(waUri.toString(), contains('https://wa.me/5493835412345'));
      expect(waUri.queryParameters['text'], 'Hola soporte');
    });
  });

  group('Phase 5 Badges, Subscriptions, Ads & Heat Analytics', () {
    test(
      'all 30 badge PNG assets exist in assets/badges matching code & level',
      () {
        for (final code in DriverBadgeCode.values) {
          for (final level in BadgeLevel.unlockableLevels) {
            final fileName = code.assetFileName(level);
            final file = File('assets/badges/$fileName');
            expect(
              file.existsSync(),
              isTrue,
              reason:
                  'Falta archivo oficial de insignia: assets/badges/$fileName',
            );
          }
        }
      },
    );

    test(
      'parses CoreBannerAd safely and preserves FavoriteDriver priority coding',
      () {
        final coreBanner = CoreBannerAd.tryParse(<String, dynamic>{
          'campaign_id': 'ad1',
          'title': 'Despensa Belén',
          'image_url': 'https://example.com/ad.webp',
          'action_type': 'whatsapp',
          'action_value': '3835400111',
          'is_house_ad': false,
        });
        expect(coreBanner, isNotNull);
        expect(coreBanner!.campaignId, 'ad1');
        expect(coreBanner.actionLabelAr, 'WhatsApp');

        final encoded = TaxiyaTripPriorityUtils.encodePreferredDrivers(
          const <String>['drv-1', 'drv-2', 'drv-1'],
        );
        expect(encoded, 'fav:drv-1,drv-2');
        expect(TaxiyaTripPriorityUtils.parsePreferredDrivers(encoded), <String>[
          'drv-1',
          'drv-2',
        ]);
        expect(TaxiyaTripPriorityUtils.isRealCancelReason(encoded), isFalse);
        expect(
          TaxiyaTripPriorityUtils.isRealCancelReason('Demora en origen'),
          isTrue,
        );
      },
    );

    test(
      'Phase 6A: parses claim_trip RPC responses, Trip event_log/arrived_at/updated_at, and sorts offline queue',
      () {
        expect(TaxiyaRepository.parseClaimTripResponse(null), isNull);
        expect(
          TaxiyaRepository.parseClaimTripResponse(const <dynamic>[]),
          isNull,
        );

        final claimed = TaxiyaRepository.parseClaimTripResponse(<dynamic>[
          <String, dynamic>{
            'id': 't-claim-1',
            'passenger_id': 'p1',
            'driver_id': 'd1',
            'locality_id': 'loc1',
            'status': 'accepted',
            'origin_address': 'Plaza Belén',
            'arrived_at': '2026-12-12T10:05:00Z',
            'updated_at': '2026-12-12T10:06:00Z',
            'event_log': <Map<String, dynamic>>[
              <String, dynamic>{
                'status': 'searching',
                'actor': 'passenger',
                'timestamp': '2026-12-12T10:00:00Z',
              },
              <String, dynamic>{
                'status': 'accepted',
                'actor': 'driver',
                'timestamp': '2026-12-12T10:02:00Z',
              },
            ],
          },
        ]);
        expect(claimed, isNotNull);
        expect(claimed!.driverId, 'd1');
        expect(claimed.arrivedAt, isNotNull);
        expect(claimed.updatedAt, isNotNull);
        expect(claimed.eventLog.length, 2);
        expect(claimed.eventLog.last.status, 'accepted');

        final sorted = TaxiyaRepository.sortMutationsChronologically(
          <Map<String, dynamic>>[
            <String, dynamic>{
              'trip_id': 't1',
              'created_at': '2026-12-12T10:15:00Z',
              'event': <String, dynamic>{
                'status': 'completed',
                'actor': 'driver',
                'timestamp': '2026-12-12T10:15:00Z',
                'offline': true,
              },
            },
            <String, dynamic>{
              'trip_id': 't1',
              'created_at': '2026-12-12T10:05:00Z',
              'event': <String, dynamic>{
                'status': 'in_door',
                'actor': 'driver',
                'timestamp': '2026-12-12T10:05:00Z',
                'offline': true,
              },
            },
            <String, dynamic>{
              'trip_id': 't1',
              'created_at': '2026-12-12T10:07:00Z',
              'event': <String, dynamic>{
                'status': 'in_progress',
                'actor': 'driver',
                'timestamp': '2026-12-12T10:07:00Z',
                'offline': true,
              },
            },
          ],
        );
        expect(
          sorted.map((e) => (e['event'] as Map)['status']).toList(),
          <String>['in_door', 'in_progress', 'completed'],
        );
      },
    );

    test(
      'Phase 6A: DriverGhostWatchdogEvaluator pauses during 4G outage (>45s) and builds emergency SMS URI',
      () {
        final watchdog = DriverGhostWatchdogEvaluator();
        const origin = GeoPoint(lat: -27.6514, lng: -67.0286);
        const stagnantDriver = GeoPoint(lat: -27.6650, lng: -67.0286);
        var now = DateTime(2026, 12, 12, 12, 0, 0);

        // Inicia seguimiento con conexión fresca (<45s)
        var decision = watchdog.evaluate(
          tripId: 't-ghost',
          origin: origin,
          driverLocation: stagnantDriver,
          lastLocationAt: now,
          gpsSyncError: false,
          now: now,
        );
        expect(decision.hasRecentConnection, isTrue);
        expect(decision.shouldAutoRelease, isFalse);

        // Acumula 190 s con señal activa -> avisa 3 min, sin liberar
        for (var i = 0; i < 19; i++) {
          now = now.add(const Duration(seconds: 10));
          decision = watchdog.evaluate(
            tripId: 't-ghost',
            origin: origin,
            driverLocation: stagnantDriver,
            lastLocationAt: now.subtract(const Duration(seconds: 5)),
            gpsSyncError: false,
            now: now,
          );
        }
        expect(decision.connectedStagnantSeconds, 190);
        expect(decision.shouldAutoRelease, isFalse);

        // Se corta 4G por 3 minutos (`last_location_at` >= 45s): NO avanza contador ni libera
        final staleSync = now;
        for (var i = 0; i < 18; i++) {
          now = now.add(const Duration(seconds: 10));
          decision = watchdog.evaluate(
            tripId: 't-ghost',
            origin: origin,
            driverLocation: stagnantDriver,
            lastLocationAt: staleSync,
            gpsSyncError: true,
            now: now,
          );
        }
        expect(decision.hasRecentConnection, isFalse);
        expect(decision.pausedByOfflineSignal, isTrue);
        expect(decision.shouldAutoRelease, isFalse);
        expect(decision.connectedStagnantSeconds, 190);

        // Recién después de recuperar conexión y superar 240s conectados libera
        for (var i = 0; i < 6; i++) {
          now = now.add(const Duration(seconds: 10));
          decision = watchdog.evaluate(
            tripId: 't-ghost',
            origin: origin,
            driverLocation: stagnantDriver,
            lastLocationAt: now.subtract(const Duration(seconds: 3)),
            gpsSyncError: false,
            now: now,
          );
        }
        expect(decision.shouldAutoRelease, isTrue);

        final smsUri = TaxiyaExternalLauncher.buildEmergencySmsUri(
          body: 'EMERGENCIA GPS -27.65140, -67.02860',
        );
        expect(smsUri.scheme, 'sms');
        expect(smsUri.queryParameters['body'], contains('EMERGENCIA GPS'));
      },
    );

    test(
      'synthesizes distinct WAV tones for all DriverOrderSoundPreset modes and computes heat zones',
      () {
        for (final preset in DriverOrderSoundPreset.values) {
          final bytes = TaxiyaSoundGenerator.buildTripRequestRingWav(preset);
          expect(bytes.length, greaterThan(44));
          expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
        }

        final landmarks = <Landmark>[
          Landmark(
            id: 'lm1',
            localityId: 'loc1',
            name: 'Plaza Olmos',
            category: 'Plaza',
            location: const GeoPoint(lat: -27.6514, lng: -67.0286),
            isPublic: true,
            status: 'approved',
            createdBy: null,
            createdAt: null,
          ),
        ];
        final trips = <Trip>[
          Trip(
            id: 't1',
            passengerId: 'p1',
            driverId: 'd1',
            localityId: 'loc1',
            status: TripStatus.completed,
            originAddress: 'Plaza principal',
            originPoint: const GeoPoint(lat: -27.6515, lng: -67.0285),
            destAddress: 'Hospital',
            destPoint: null,
            isRoundTrip: false,
            waitMinutes: null,
            scheduledFor: null,
            cancelReason: null,
            cancelledBy: null,
            acceptedAt: DateTime(2026, 11, 18, 9, 10),
            startedAt: DateTime(2026, 11, 18, 9, 15),
            completedAt: DateTime(2026, 11, 18, 9, 25),
            createdAt: DateTime(2026, 11, 18, 9, 5),
          ),
          Trip(
            id: 't2',
            passengerId: 'p2',
            driverId: null,
            localityId: 'loc1',
            status: TripStatus.cancelled,
            originAddress: 'Cancelado',
            originPoint: const GeoPoint(lat: -27.6515, lng: -67.0285),
            destAddress: null,
            destPoint: null,
            isRoundTrip: false,
            waitMinutes: null,
            scheduledFor: null,
            cancelReason: 'Usuario canceló',
            cancelledBy: 'p2',
            acceptedAt: null,
            startedAt: null,
            completedAt: null,
            createdAt: DateTime(2026, 11, 18, 10, 0),
          ),
        ];

        final analytics = DriverHeatAnalytics.fromTrips(
          trips: trips,
          landmarks: landmarks,
        );
        expect(analytics.totalAnalyzedTrips, 1);
        expect(analytics.topZones.first.label, 'Plaza Olmos');
        expect(analytics.peakHours.first.tripCount, 1);
      },
    );

    testWidgets(
      'hides TaxiyaAdBannerWidget when empty or paid and renders active core campaign with deduplicated impression',
      (WidgetTester tester) async {
        final trackedEvents = <Map<String, dynamic>>[];
        final openedUris = <Uri>[];

        final coreService = CorePlatformService(
          config: CoreAppConfig.pasajeros,
          hasActiveSessionOverride: true,
          currentUserIdOverride: 'user-1',
          rpcExecutor: (String fnName, Map<String, dynamic> params) async {
            if (fnName == 'get_active_banner') {
              if (params['p_locality_id'] == 'belen') {
                return <Map<String, dynamic>>[
                  <String, dynamic>{
                    'campaign_id': 'camp-belen-1',
                    'title': 'Despensa Belén',
                    'image_url': '',
                    'action_type': 'whatsapp',
                    'action_value': 'wa.me/5493835400111',
                    'is_house_ad': false,
                  },
                ];
              }
              return const <Map<String, dynamic>>[];
            }
            trackedEvents.add(<String, dynamic>{'fn': fnName, ...params});
            return <String, dynamic>{'ok': true};
          },
        );

        // 1) Plan gratuito con campaña activa en 'belen': renderiza banner, registra 1 impresión y 1 clic al tocar.
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreAppConfigProvider.overrideWithValue(CoreAppConfig.pasajeros),
              corePlatformServiceProvider.overrideWithValue(coreService),
              localitiesProvider.overrideWith(
                (Ref ref) async => const <Locality>[
                  Locality(
                    id: '6d4de2a8-9e44-45f0-a1ac-5ac12a2a087d',
                    name: 'Belén',
                    province: 'Catamarca',
                    center: CatamarcaDefaults.belen,
                    radiusKm: 12,
                    isActive: true,
                  ),
                ],
              ),
            ],
            child: MaterialApp(
              theme: TaxiyaTheme.light,
              home: Scaffold(
                body: Column(
                  children: [
                    TaxiyaAdBannerWidget(
                      localityId: '6d4de2a8-9e44-45f0-a1ac-5ac12a2a087d',
                      subscriptionTier: SubscriptionTier.free,
                      role: TaxiyaRole.passenger,
                      disablePlatformAdsForTest: true,
                      urlLauncherOverride: (Uri uri) async {
                        openedUris.add(uri);
                        return true;
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Despensa Belén'), findsOneWidget);
        expect(find.text('Quitar anuncios'), findsOneWidget);
        expect(
          trackedEvents.where((e) => e['p_event_type'] == 'impression').length,
          1,
        );

        await tester.tap(find.text('Despensa Belén'));
        await tester.pumpAndSettle();
        expect(
          trackedEvents.where((e) => e['p_event_type'] == 'click').length,
          1,
        );
        expect(openedUris.length, 1);
        expect(openedUris.first.toString(), 'https://wa.me/5493835400111');

        // 2) Sin campañas activas para otra localidad o con planes pagos: oculta sin dejar espacio.
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreAppConfigProvider.overrideWithValue(CoreAppConfig.pasajeros),
              corePlatformServiceProvider.overrideWithValue(coreService),
              localitiesProvider.overrideWith(
                (Ref ref) async => const <Locality>[],
              ),
            ],
            child: MaterialApp(
              theme: TaxiyaTheme.light,
              home: const Scaffold(
                body: Column(
                  children: [
                    TaxiyaAdBannerWidget(
                      localityId: '',
                      subscriptionTier: SubscriptionTier.free,
                      role: TaxiyaRole.passenger,
                      disablePlatformAdsForTest: true,
                    ),
                    TaxiyaAdBannerWidget(
                      localityId: 'belen',
                      subscriptionTier: SubscriptionTier.noAds,
                      role: TaxiyaRole.passenger,
                      disablePlatformAdsForTest: true,
                    ),
                    TaxiyaAdBannerWidget(
                      localityId: 'belen',
                      subscriptionTier: SubscriptionTier.premium,
                      role: TaxiyaRole.driver,
                      disablePlatformAdsForTest: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Quitar anuncios'), findsNothing);
        expect(find.text('Despensa Belén'), findsNothing);
      },
    );

    test(
      'Phase 6A: acceptTripAtomically calls claim_trip RPC and preserves last_known_gps in Hive',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('taxiya_phase6a_');
        Hive.init(tempDir.path);
        await Hive.openBox<dynamic>(TaxiyaEnv.hiveCoreBox);
        await Hive.openBox<dynamic>(TaxiyaEnv.hiveSettingsBox);

        final client = SupabaseClient(
          'https://offline.invalid.local',
          'public-anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );

        try {
          const cache = HiveCacheService();
          await cache.saveLastKnownGps(
            const GeoPoint(lat: -27.65123, lng: -67.02891),
          );
          expect(cache.loadLastKnownGps()?.lat, closeTo(-27.65123, 0.00001));

          final rpcCalls = <Map<String, dynamic>>[];
          final repoEmpty = TaxiyaRepository(
            client: client,
            cache: cache,
            rpcCaller: (String fnName, Map<String, dynamic> params) async {
              rpcCalls.add(<String, dynamic>{'fn': fnName, ...params});
              return const <dynamic>[];
            },
          );
          final missed = await repoEmpty.acceptTripAtomically(
            tripId: 'trip-raced',
            driverId: 'driver-2',
          );
          expect(missed, isNull);
          expect(rpcCalls.single['fn'], 'claim_trip');
          expect(rpcCalls.single['p_trip_id'], 'trip-raced');
          expect(rpcCalls.single['p_driver_id'], 'driver-2');

          final repoClaimed = TaxiyaRepository(
            client: client,
            cache: cache,
            rpcCaller: (String fnName, Map<String, dynamic> params) async {
              return <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'trip-won',
                  'passenger_id': 'pas-1',
                  'driver_id': 'driver-2',
                  'locality_id': 'belen',
                  'status': 'accepted',
                  'origin_address': 'Plaza Belén',
                },
              ];
            },
          );
          final won = await repoClaimed.acceptTripAtomically(
            tripId: 'trip-won',
            driverId: 'driver-2',
          );
          expect(won, isNotNull);
          expect(won!.id, 'trip-won');
          expect(cache.loadActiveTrip()?.id, 'trip-won');
        } finally {
          await client.dispose();
          await Hive.close();
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      },
    );

    testWidgets(
      'Phase 6A: showTaxiyaEmergencySheet triggers 911 & SMS prefilled with Hive GPS when offline',
      (WidgetTester tester) async {
        final cache = _InMemoryEmergencyTestCache(
          lastKnownGps: const GeoPoint(lat: -27.65123, lng: -67.02891),
        );
        final repo = _OfflineFailingEmergencyRepo(cache: cache);

        const activeTrip = Trip(
          id: 'trip-emg',
          passengerId: 'pas-1',
          driverId: 'driver-2',
          localityId: 'belen',
          status: TripStatus.inProgress,
          originAddress: 'Terminal Belén',
          originPoint: GeoPoint(lat: -27.65100, lng: -67.02800),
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
        );

        final launchedUris = <Uri>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: TaxiyaTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (BuildContext context) => Center(
                  child: FilledButton(
                    onPressed: () {
                      showTaxiyaEmergencySheet(
                        context: context,
                        repository: repo,
                        cache: cache,
                        trip: activeTrip,
                        role: TaxiyaRole.passenger,
                        userName: 'Laura Díaz',
                        counterpartName: 'Carlos Gómez',
                        plateNumber: 'AE123CD',
                        urlLauncherOverride: (Uri uri) async {
                          launchedUris.add(uri);
                          return true;
                        },
                      );
                    },
                    child: const Text('Abrir Pánico'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Abrir Pánico'));
        await tester.pumpAndSettle();

        expect(find.text('Asistencia de emergencia'), findsOneWidget);
        expect(find.textContaining('-27.65123, -67.02891'), findsOneWidget);

        await tester.tap(find.text('Enviar alerta al centro TaxiYa'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Sin conexión o tiempo agotado para avisar por internet. Usá Llamar al 911 o Enviar SMS con ubicación ahora.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Llamar al 911'));
        await tester.pump();
        await tester.tap(find.text('Enviar SMS'));
        await tester.pump();

        expect(
          launchedUris.any((Uri u) => u.scheme == 'tel' && u.path == '911'),
          isTrue,
        );
        final smsUri = launchedUris.firstWhere((Uri u) => u.scheme == 'sms');
        expect(smsUri.queryParameters['body'], contains('Laura Díaz'));
        expect(smsUri.queryParameters['body'], contains('Carlos Gómez'));
        expect(smsUri.queryParameters['body'], contains('AE123CD'));
        expect(smsUri.queryParameters['body'], contains('-27.65123'));
      },
    );

    test(
      'Phase 6B: TripNeed, third-party rider, lost-item 24h window & TaxiCompany optional phones',
      () async {
        final now = DateTime(2026, 12, 13, 12, 0);
        final recentTrip = Trip.fromJson(<String, dynamic>{
          'id': 'trip-6b-1',
          'passenger_id': 'pas-1',
          'driver_id': 'drv-1',
          'locality_id': '6d4de2a8-9e44-45f0-a1ac-5ac12a2a087d',
          'status': 'completed',
          'origin_address': 'Plaza Belén',
          'dest_address': 'Terminal',
          'is_round_trip': false,
          'trip_needs': '{large_luggage,pet}',
          'rider_name': 'Ana Pérez',
          'rider_phone': '3835411223',
          'completed_at': now.subtract(const Duration(hours: 6)).toUtc().toIso8601String(),
        });

        expect(recentTrip.parsedTripNeeds, <TripNeed>[
          TripNeed.largeLuggage,
          TripNeed.pet,
        ]);
        expect(recentTrip.hasThirdPartyRider, isTrue);
        expect(recentTrip.riderName, 'Ana Pérez');
        expect(recentTrip.riderPhone, '3835411223');
        expect(recentTrip.isEligibleForLostItemReport(now), isTrue);

        final oldTrip = recentTrip.copyWith(
          completedAt: now.subtract(const Duration(hours: 25)),
        );
        expect(oldTrip.isEligibleForLostItemReport(now), isFalse);

        final cancelledTrip = recentTrip.copyWith(
          status: TripStatus.cancelled,
          completedAt: now.subtract(const Duration(hours: 1)),
        );
        expect(cancelledTrip.isEligibleForLostItemReport(now), isFalse);

        final roundTripped = Trip.fromJson(recentTrip.toCacheJson());
        expect(roundTripped.tripNeeds, <String>['large_luggage', 'pet']);
        expect(roundTripped.riderName, 'Ana Pérez');
        expect(roundTripped.riderPhone, '3835411223');

        final companyWithoutPhones = TaxiCompany.fromJson(<String, dynamic>{
          'id': 'c1',
          'locality_id': 'loc1',
          'name': 'Empresa Privada Belén 1',
          'badge_color': '#0284C7',
          'is_active': true,
        });
        expect(companyWithoutPhones.phone, isNull);
        expect(companyWithoutPhones.bestWhatsAppDigits, isNull);

        final companyWithPhones = TaxiCompany.fromJson(<String, dynamic>{
          'id': 'c2',
          'locality_id': 'loc1',
          'name': 'Empresa Privada Belén 2',
          'badge_color': '#16A34A',
          'phone': '+5493835400111',
          'is_active': true,
        });
        expect(companyWithPhones.phone, '+5493835400111');
        expect(companyWithPhones.bestWhatsAppDigits, '+5493835400111');

        final simpleTheme = TaxiyaTheme.applySimpleMode(TaxiyaTheme.light);
        expect(
          simpleTheme.filledButtonTheme.style?.minimumSize?.resolve(<WidgetState>{}),
          const Size(double.infinity, 62),
        );

        final tempDir = await Directory.systemTemp.createTemp('taxiya_6b_hive_');
        try {
          Hive.init(tempDir.path);
          await Future.wait([
            Hive.openBox<dynamic>(TaxiyaEnv.hiveCoreBox),
            Hive.openBox<dynamic>(TaxiyaEnv.hiveSettingsBox),
          ]);
          const cache = HiveCacheService();
          expect(cache.simpleMode, isFalse);
          await cache.setSimpleMode(true);
          expect(cache.simpleMode, isTrue);

          await cache.savePassengerTripHistory('pas-1', <Trip>[recentTrip]);
          final cachedHistory = cache.loadPassengerTripHistory('pas-1');
          expect(cachedHistory.length, 1);
          expect(cachedHistory.first.riderName, 'Ana Pérez');
        } finally {
          await Hive.close();
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      },
    );

    test(
      'Phase 6C: DriverDetails street busy, document expiry traffic light & Hive TTS/taximeter settings',
      () async {
        final now = DateTime(2026, 12, 13, 10, 0);
        final parsed = DriverDetails.fromJson(<String, dynamic>{
          'user_id': 'drv-6c',
          'company_id': null,
          'dni': '30123456',
          'car_brand': 'Fiat',
          'car_model': 'Cronos',
          'car_color': 'Blanco',
          'car_type': 'sedan',
          'car_photo_url': 'https://example.com/car.jpg',
          'plate_number': 'AE123CD',
          'selfie_url': 'drv-6c/selfie.png',
          'license_front_url': 'drv-6c/lf.png',
          'license_back_url': 'drv-6c/lb.png',
          'municipal_permit_url': 'drv-6c/mp.png',
          'permit_expiry_date': '2027-01-07', // 25 días (amarillo)
          'license_expiry_date': '2026-12-23', // 10 días (naranja)
          'insurance_expiry_date': '2026-12-10', // vencido -3 días (rojo, no bloqueante)
          'rtv_expiry_date': '2027-06-01', // > 30 días (ok)
          'show_plate_public': true,
          'show_permit_public': true,
          'is_online': true,
          'is_street_busy': true,
          'rating_avg': 5.0,
          'total_trips': 12,
        });

        expect(parsed.isStreetBusy, isTrue);
        final roundTripped = DriverDetails.fromJson(parsed.toCacheJson());
        expect(roundTripped.isStreetBusy, isTrue);
        expect(roundTripped.licenseExpiryDate?.day, 23);
        expect(roundTripped.insuranceExpiryDate?.day, 10);
        expect(roundTripped.rtvExpiryDate?.month, 6);

        final report = DriverDocumentExpiryEvaluator.evaluate(parsed, now);
        expect(report.alerts.length, 3);
        expect(report.highestSeverity, DocumentExpirySeverity.expired);
        expect(report.isOperationBlockedByExpiredPermit, isFalse);
        expect(report.alerts[0].type, DriverDocumentType.vehicleInsurance);
        expect(report.alerts[0].severity, DocumentExpirySeverity.expired);
        expect(report.alerts[1].type, DriverDocumentType.driverLicense);
        expect(report.alerts[1].severity, DocumentExpirySeverity.urgent15);
        expect(report.alerts[2].type, DriverDocumentType.municipalPermit);
        expect(report.alerts[2].severity, DocumentExpirySeverity.warning30);

        final blocked = DriverDetails.fromJson(<String, dynamic>{
          ...parsed.toCacheJson(),
          'permit_expiry_date': '2026-12-11',
        });
        final blockedReport = DriverDocumentExpiryEvaluator.evaluate(
          blocked,
          now,
        );
        expect(blockedReport.isOperationBlockedByExpiredPermit, isTrue);

        final tempDir = await Directory.systemTemp.createTemp('taxiya_6c_hive_');
        try {
          Hive.init(tempDir.path);
          await Future.wait([
            Hive.openBox<dynamic>(TaxiyaEnv.hiveCoreBox),
            Hive.openBox<dynamic>(TaxiyaEnv.hiveSettingsBox),
          ]);
          const cache = HiveCacheService();
          expect(cache.driverTtsEnabled, isTrue);
          await cache.setDriverTtsEnabled(false);
          expect(cache.driverTtsEnabled, isFalse);

          await cache.saveTaximeterConfig(
            baseFare: 1500,
            per100m: 150,
            perWaitMinute: 120,
          );
          final meterCfg = cache.loadTaximeterConfig();
          expect(meterCfg['base_fare'], 1500);
          expect(meterCfg['per_100m'], 150);
          expect(meterCfg['per_wait_min'], 120);
        } finally {
          await Hive.close();
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      },
    );

    test(
      'UX-1: TaxiyaTheme tokens (56px/16px/24px), Hive welcome flag & UX widgets',
      () async {
        final lightFilled = TaxiyaTheme.light.filledButtonTheme.style;
        final darkFilled = TaxiyaTheme.dark.filledButtonTheme.style;
        expect(
          lightFilled?.minimumSize?.resolve(<WidgetState>{}),
          const Size(double.infinity, 56),
        );
        expect(
          darkFilled?.minimumSize?.resolve(<WidgetState>{}),
          const Size(double.infinity, 56),
        );
        final lightShape =
            lightFilled?.shape?.resolve(<WidgetState>{})
                as RoundedRectangleBorder?;
        expect(lightShape?.borderRadius, BorderRadius.circular(16));

        final lightSheetShape =
            TaxiyaTheme.light.bottomSheetTheme.shape
                as RoundedRectangleBorder?;
        expect(
          lightSheetShape?.borderRadius,
          const BorderRadius.vertical(top: Radius.circular(24)),
        );

        final simpleFilled = TaxiyaTheme.applySimpleMode(
          TaxiyaTheme.light,
        ).filledButtonTheme.style;
        expect(
          simpleFilled?.minimumSize?.resolve(<WidgetState>{}),
          const Size(double.infinity, 62),
        );

        final tempDir = await Directory.systemTemp.createTemp('taxiya_ux1_');
        try {
          Hive.init(tempDir.path);
          await Future.wait([
            Hive.openBox<dynamic>(TaxiyaEnv.hiveCoreBox),
            Hive.openBox<dynamic>(TaxiyaEnv.hiveSettingsBox),
          ]);
          const cache = HiveCacheService();
          expect(cache.driverWelcomeOnboardingCompleted, isFalse);
          await cache.setDriverWelcomeOnboardingCompleted(true);
          expect(cache.driverWelcomeOnboardingCompleted, isTrue);
        } finally {
          await Hive.close();
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      },
    );

    testWidgets(
      'UX-1: TaxiyaSkeletonBox & TaxiyaTaxiActionButton render idle and launching animation',
      (WidgetTester tester) async {
        var loading = false;
        late StateSetter setLocal;

        await tester.pumpWidget(
          MaterialApp(
            theme: TaxiyaTheme.light,
            home: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                setLocal = setState;
                return Scaffold(
                  body: Column(
                    children: [
                      const TaxiyaSkeletonBox(width: 120, height: 24),
                      TaxiyaTaxiActionButton(
                        label: 'Ingresar',
                        loadingLabel: 'Ingresando...',
                        loading: loading,
                        onPressed: () {},
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byType(TaxiyaSkeletonBox), findsOneWidget);
        expect(find.text('Ingresar'), findsOneWidget);

        setLocal(() => loading = true);
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Ingresando...'), findsOneWidget);
        expect(find.byIcon(Icons.local_taxi_rounded), findsOneWidget);
      },
    );

    test(
      'UX-2: TaxiyaDirectionsService, GPS live status, navigation URI & hourly heat breakdown',
      () async {
        const origin = GeoPoint(lat: -27.6514, lng: -67.0286);
        const dest = GeoPoint(lat: -27.6480, lng: -67.0240);

        final mockClient = MockClient((http.Request req) async {
          expect(req.url.host, 'api.mapbox.com');
          expect(req.url.path, contains('/directions/v5/mapbox/driving/'));
          expect(req.url.queryParameters['geometries'], 'geojson');
          expect(req.url.queryParameters['overview'], 'full');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'routes': <Map<String, dynamic>>[
                <String, dynamic>{
                  'distance': 1520.0,
                  'duration': 210.0,
                  'geometry': <String, dynamic>{
                    'type': 'LineString',
                    'coordinates': <List<double>>[
                      <double>[-67.0286, -27.6514],
                      <double>[-67.0260, -27.6495],
                      <double>[-67.0240, -27.6480],
                    ],
                  },
                },
              ],
            }),
            200,
          );
        });

        final svc = TaxiyaDirectionsService(
          client: mockClient,
          accessTokenOverride: 'test-token-mapbox',
        );
        final route = await svc.fetchDrivingRoute(
          origin: origin,
          destination: dest,
        );
        expect(route.isFallbackStraightLine, isFalse);
        expect(route.points.length, 3);
        expect(route.distanceKm, closeTo(1.52, 0.01));
        expect(route.durationMinutes, closeTo(3.5, 0.01));
        expect(route.distanceLabel, '1.5 km');
        expect(route.etaLabel, '~4 min');

        final failingSvc = TaxiyaDirectionsService(
          client: MockClient((_) async => http.Response('err', 503)),
          accessTokenOverride: 'test-token-mapbox',
        );
        final fallback = await failingSvc.fetchDrivingRoute(
          origin: origin,
          destination: dest,
        );
        expect(fallback.isFallbackStraightLine, isTrue);
        expect(fallback.points.length, 2);
        expect(fallback.distanceKm, greaterThan(0.3));

        final now = DateTime(2026, 12, 13, 15, 0, 30);
        expect(
          TaxiyaDateUtils.driverGpsStatusLabel(
            now.subtract(const Duration(seconds: 8)),
            now: now,
          ),
          'GPS activo en vivo',
        );
        expect(
          TaxiyaDateUtils.driverGpsStatusLabel(
            now.subtract(const Duration(seconds: 40)),
            now: now,
          ),
          'Hace 40 s',
        );

        final navUri = TaxiyaExternalLauncher.buildExternalNavigationUri(
          target: dest,
        );
        expect(navUri.host, 'www.google.com');
        expect(navUri.queryParameters['destination'], '-27.648,-67.024');

        final analytics = DriverHeatAnalytics.fromTrips(
          trips: <Trip>[
            Trip(
              id: 't-h1',
              passengerId: 'p1',
              driverId: 'd1',
              localityId: 'belen',
              status: TripStatus.completed,
              originAddress: 'Plaza Belén',
              originPoint: origin,
              destAddress: 'Terminal',
              destPoint: dest,
              isRoundTrip: false,
              waitMinutes: null,
              scheduledFor: null,
              cancelReason: null,
              cancelledBy: null,
              acceptedAt: null,
              startedAt: null,
              completedAt: null,
              createdAt: DateTime(2026, 12, 13, 14, 15),
            ),
            Trip(
              id: 't-h2',
              passengerId: 'p2',
              driverId: 'd1',
              localityId: 'belen',
              status: TripStatus.completed,
              originAddress: 'Plaza Belén',
              originPoint: origin,
              destAddress: 'Hospital',
              destPoint: dest,
              isRoundTrip: false,
              waitMinutes: null,
              scheduledFor: null,
              cancelReason: null,
              cancelledBy: null,
              acceptedAt: null,
              startedAt: null,
              completedAt: null,
              createdAt: DateTime(2026, 12, 13, 14, 40),
            ),
          ],
          landmarks: const <Landmark>[],
        );
        expect(analytics.tripCountForHour(14), 2);
        expect(analytics.tripCountForHour(9), 0);
        expect(analytics.zonesForHour(14).first.label, 'Plaza Belén');
      },
    );

    test(
      'UX-2B: TaxiyaTaxiActionButton.runWithMinLaunchAnimation enforces >= 750ms',
      () async {
        expect(
          TaxiyaTaxiActionButton.minLaunchDuration,
          const Duration(milliseconds: 750),
        );
        final sw = Stopwatch()..start();
        final result = await TaxiyaTaxiActionButton.runWithMinLaunchAnimation(
          () async => 'logged-in',
        );
        sw.stop();
        expect(result, 'logged-in');
        expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(720));
      },
    );

    testWidgets(
      'UX-2B: TaxiyaTaxiActionButton holds visible animation for at least 750ms',
      (WidgetTester tester) async {
        var loading = false;
        late StateSetter setLocal;

        await tester.pumpWidget(
          MaterialApp(
            theme: TaxiyaTheme.light,
            home: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                setLocal = setState;
                return Scaffold(
                  body: TaxiyaTaxiActionButton(
                    label: 'Ingresar',
                    loadingLabel: 'Ingresando...',
                    loading: loading,
                    onPressed: () {},
                  ),
                );
              },
            ),
          ),
        );

        expect(find.text('Ingresar'), findsOneWidget);

        setLocal(() => loading = true);
        await tester.pump();
        expect(find.text('Ingresando...'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 150));
        setLocal(() => loading = false);
        await tester.pump();
        // Aunque el backend respondió a los 150 ms, sigue visible la carrera.
        expect(find.text('Ingresando...'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 650));
        await tester.pump();
        expect(find.text('Ingresar'), findsOneWidget);
      },
    );
  });
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}

class _OfflineFailingEmergencyRepo extends TaxiyaRepository {
  _OfflineFailingEmergencyRepo({required super.cache})
    : super(client: _FakeSupabaseClient());

  @override
  Future<SupportTicket> createSupportTicket({
    required String userId,
    String? tripId,
    String? localityId,
    required String category,
    required String description,
    bool isEmergency = false,
  }) async {
    throw StateError('Sin conexión');
  }
}

class _InMemoryEmergencyTestCache extends HiveCacheService {
  _InMemoryEmergencyTestCache({this.lastKnownGps});

  GeoPoint? lastKnownGps;

  @override
  GeoPoint? loadLastKnownGps() => lastKnownGps;

  @override
  Future<void> saveLastKnownGps(GeoPoint point) async {
    lastKnownGps = point;
  }

  @override
  GeoPoint? loadPendingGps() => lastKnownGps;
}
