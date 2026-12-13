import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:taxiya_core/taxiya_core.dart';

void main() {
  final sampleLocalities = <Locality>[
    const Locality(
      id: '6d4de2a8-9e44-45f0-a1ac-5ac12a2a087d',
      name: 'Belén',
      province: 'Catamarca',
      center: CatamarcaDefaults.belen,
      radiusKm: 12,
      isActive: true,
    ),
    const Locality(
      id: 'dd97e662-feff-42db-a84a-bf3752e9e714',
      name: 'Andalgalá',
      province: 'Catamarca',
      center: CatamarcaDefaults.andalgala,
      radiusKm: 12,
      isActive: true,
    ),
  ];

  group('CoreLocalityNormalizer (anti-UUID & slug resolution)', () {
    test('normalizes accented names and spaces into valid core slugs', () {
      expect(CoreLocalityNormalizer.normalizeSlug('Andalgalá'), 'andalgala');
      expect(CoreLocalityNormalizer.normalizeSlug('Belén'), 'belen');
      expect(
        CoreLocalityNormalizer.normalizeSlug('Santa María'),
        'santa_maria',
      );
      expect(CoreLocalityNormalizer.normalizeSlug('  Bele\u0301n  '), 'belen');
      expect(CoreLocalityNormalizer.normalizeSlug(''), isNull);
      expect(CoreLocalityNormalizer.normalizeSlug('   '), isNull);
      expect(CoreLocalityNormalizer.normalizeSlug(null), isNull);
    });

    test('never leaks raw UUIDs when localities are missing or unmatched', () {
      const belenUuid = '6d4de2a8-9e44-45f0-a1ac-5ac12a2a087d';
      const unknownUuid = '11111111-2222-3333-4444-555555555555';

      expect(CoreLocalityNormalizer.isUuid(belenUuid), isTrue);
      expect(CoreLocalityNormalizer.normalizeSlug(belenUuid), isNull);
      expect(
        CoreLocalityNormalizer.resolveLocalitySlug(
          localityIdOrName: belenUuid,
          localities: const <Locality>[],
        ),
        isNull,
      );
      expect(
        CoreLocalityNormalizer.resolveLocalitySlug(
          localityIdOrName: unknownUuid,
          localities: sampleLocalities,
        ),
        isNull,
      );
    });

    test('resolves taxiya.localities UUIDs to normalized slugs', () {
      expect(
        CoreLocalityNormalizer.resolveLocalitySlug(
          localityIdOrName: '6d4de2a8-9e44-45f0-a1ac-5ac12a2a087d',
          localities: sampleLocalities,
        ),
        'belen',
      );
      expect(
        CoreLocalityNormalizer.resolveLocalitySlug(
          localityIdOrName: 'dd97e662-feff-42db-a84a-bf3752e9e714',
          localities: sampleLocalities,
        ),
        'andalgala',
      );
    });
  });

  group('CoreSemverHelper & gate priority / active trip deferral', () {
    test('compares major.minor.patch numerically and strips build suffix', () {
      expect(CoreSemverHelper.extractSemanticVersion('1.2.3+45'), '1.2.3');
      expect(
        CoreSemverHelper.isUpdateRequired(
          installedVersion: '1.0.0+1',
          minVersion: '1.0.1',
        ),
        isTrue,
      );
      expect(
        CoreSemverHelper.isUpdateRequired(
          installedVersion: '1.2.9',
          minVersion: '1.10.0',
        ),
        isTrue,
      );
      expect(
        CoreSemverHelper.isUpdateRequired(
          installedVersion: '1.0.0+15',
          minVersion: '1.0.0',
        ),
        isFalse,
      );
      expect(
        CoreSemverHelper.isUpdateRequired(
          installedVersion: '2.0.0',
          minVersion: '1.9.9',
        ),
        isFalse,
      );
      expect(
        CoreSemverHelper.isUpdateRequired(
          installedVersion: '1.0.0',
          minVersion: null,
        ),
        isFalse,
      );
    });

    test(
      'applies strict gate priority and preserves pending_verification in conductores',
      () {
        // 1) Mantenimiento tiene prioridad sobre min_version y baneo.
        final maintenanceSnapshot =
            CoreActivitySnapshot.tryParse(<String, dynamic>{
              'app_status': 'maintenance',
              'maintenance_message': 'Actualizando servidores',
              'min_version': '9.9.9',
              'global_status': 'banned',
              'membership_status': 'suspended',
            })!;
        final maintenanceGate = CoreAppGateState.fromActivity(
          maintenanceSnapshot,
          currentVersion: '1.0.0',
          appId: CoreAppIds.pasajeros,
        );
        expect(maintenanceGate.reason, CoreGateReason.maintenance);
        expect(maintenanceGate.message, 'Actualizando servidores');
        expect(maintenanceGate.deferDuringActiveTrip, isTrue);

        // 2) min_version tiene prioridad sobre cuenta suspendida.
        final updateSnapshot = CoreActivitySnapshot.tryParse(<String, dynamic>{
          'app_status': 'active',
          'min_version': '1.2.0',
          'global_status': 'banned',
          'membership_status': 'suspended',
        })!;
        final updateGate = CoreAppGateState.fromActivity(
          updateSnapshot,
          currentVersion: '1.1.0',
          appId: CoreAppIds.pasajeros,
        );
        expect(updateGate.reason, CoreGateReason.updateRequired);
        expect(updateGate.deferDuringActiveTrip, isTrue);

        // 3) Cuenta baneada o suspendida bloquea sin diferirse como mantenimiento.
        final blockedSnapshot = CoreActivitySnapshot.tryParse(<String, dynamic>{
          'app_status': 'active',
          'min_version': '1.0.0',
          'global_status': 'active',
          'membership_status': 'suspended',
        })!;
        final blockedGate = CoreAppGateState.fromActivity(
          blockedSnapshot,
          currentVersion: '1.0.0',
          appId: CoreAppIds.pasajeros,
        );
        expect(blockedGate.reason, CoreGateReason.accountBlocked);
        expect(blockedGate.deferDuringActiveTrip, isFalse);

        // 4) En conductores, pending_verification NO se confunde con suspensión.
        final pendingDriverSnapshot =
            CoreActivitySnapshot.tryParse(<String, dynamic>{
              'app_status': 'active',
              'min_version': '1.0.0',
              'global_status': 'active',
              'membership_status': 'pending_verification',
            })!;
        final pendingDriverGate = CoreAppGateState.fromActivity(
          pendingDriverSnapshot,
          currentVersion: '1.0.0',
          appId: CoreAppIds.conductores,
        );
        expect(pendingDriverGate.reason, CoreGateReason.allowed);
        expect(pendingDriverGate.isBlocked, isFalse);
      },
    );

    test('defers maintenance/update gates during active trips', () {
      Trip buildTrip(TripStatus status) => Trip(
        id: 'trip-1',
        passengerId: 'p1',
        driverId: 'd1',
        localityId: 'loc-1',
        status: status,
        originAddress: 'Plaza',
        originPoint: null,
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

      expect(CoreTripSafetyHelper.shouldDeferGateForTrip(null), isFalse);
      expect(
        CoreTripSafetyHelper.shouldDeferGateForTrip(
          buildTrip(TripStatus.searching),
        ),
        isFalse,
      );
      expect(
        CoreTripSafetyHelper.shouldDeferGateForTrip(
          buildTrip(TripStatus.accepted),
        ),
        isTrue,
      );
      expect(
        CoreTripSafetyHelper.shouldDeferGateForTrip(
          buildTrip(TripStatus.arriving),
        ),
        isTrue,
      );
      expect(
        CoreTripSafetyHelper.shouldDeferGateForTrip(
          buildTrip(TripStatus.inProgress),
        ),
        isTrue,
      );
      expect(
        CoreTripSafetyHelper.shouldDeferGateForTrip(
          buildTrip(TripStatus.completed),
        ),
        isFalse,
      );
      expect(
        CoreTripSafetyHelper.shouldDeferGateForTrip(
          buildTrip(TripStatus.cancelled),
        ),
        isFalse,
      );
    });
  });

  group('CorePlatformService — throttle, FCM tokens & ad tracking', () {
    test(
      'enforces 15-minute throttle, resolves locality slug and caches version',
      () async {
        var now = DateTime.utc(2026, 12, 8, 12, 0, 0);
        var versionLoads = 0;
        final rpcCalls = <Map<String, dynamic>>[];

        final service = CorePlatformService(
          config: CoreAppConfig.pasajeros,
          hasActiveSessionOverride: true,
          currentUserIdOverride: 'user-1',
          clock: () => now,
          appVersionLoader: () async {
            versionLoads++;
            return '1.2.3+10';
          },
          rpcExecutor: (String fnName, Map<String, dynamic> params) async {
            rpcCalls.add(<String, dynamic>{'fn': fnName, ...params});
            return <String, dynamic>{
              'app_status': 'active',
              'min_version': '1.0.0',
              'membership_status': 'active',
              'global_status': 'active',
            };
          },
        );

        // Primera llamada: resuelve UUID de Belén a slug 'belen' y cachea versión.
        final first = await service.recordActivity(
          localityIdOrName: '6d4de2a8-9e44-45f0-a1ac-5ac12a2a087d',
          localities: sampleLocalities,
        );
        expect(first, isNotNull);
        expect(first!.skippedByThrottle, isFalse);
        expect(first.gateState.reason, CoreGateReason.allowed);
        expect(rpcCalls.length, 1);
        expect(rpcCalls.first['fn'], 'record_activity');
        expect(rpcCalls.first['p_app_id'], CoreAppIds.pasajeros);
        expect(rpcCalls.first['p_locality_id'], 'belen');
        expect(rpcCalls.first['p_app_version'], '1.2.3');
        expect(versionLoads, 1);

        // A los 10 minutos se aplica el throttle en memoria (no llama al RPC).
        now = now.add(const Duration(minutes: 10));
        final throttled = await service.recordActivity(
          localityIdOrName: '6d4de2a8-9e44-45f0-a1ac-5ac12a2a087d',
          localities: sampleLocalities,
        );
        expect(throttled, isNotNull);
        expect(throttled!.skippedByThrottle, isTrue);
        expect(rpcCalls.length, 1);

        // `force: true` omite el throttle (ej. botón Reintentar) y nunca pasa UUID sin resolver.
        final forced = await service.recordActivity(
          localityIdOrName: '99999999-9999-9999-9999-999999999999',
          localities: sampleLocalities,
          force: true,
        );
        expect(forced!.skippedByThrottle, isFalse);
        expect(rpcCalls.length, 2);
        expect(rpcCalls.last['p_locality_id'], isNull);
        expect(versionLoads, 1);

        // Pasados 15 minutos desde la última ejecución vuelve a llamar al RPC.
        now = now.add(const Duration(minutes: 15));
        final afterWindow = await service.recordActivity(
          localityIdOrName: 'dd97e662-feff-42db-a84a-bf3752e9e714',
          localities: sampleLocalities,
        );
        expect(afterWindow!.skippedByThrottle, isFalse);
        expect(rpcCalls.length, 3);
        expect(rpcCalls.last['p_locality_id'], 'andalgala');

        await service.dispose();
      },
    );

    test(
      'upserts FCM token with onConflict, syncs refresh and deletes only current device/app on sign-out',
      () async {
        final refreshController = StreamController<String>.broadcast();
        final upserts = <Map<String, dynamic>>[];
        final legacySaves = <Map<String, String>>[];
        final deletes = <Map<String, String>>[];

        final service = CorePlatformService(
          config: CoreAppConfig.conductores,
          hasActiveSessionOverride: true,
          currentUserIdOverride: 'driver-42',
          platformOverride: 'android',
          fcmTokenFetcher: () async => 'fcm-token-initial-123',
          tokenRefreshStream: refreshController.stream,
          deviceTokenUpserter:
              (Map<String, dynamic> payload, String onConflict) async {
                upserts.add(<String, dynamic>{
                  'payload': payload,
                  'onConflict': onConflict,
                });
              },
          legacyProfileTokenSaver: (String userId, String token) async {
            legacySaves.add(<String, String>{'userId': userId, 'token': token});
          },
          deviceTokenDeleter:
              ({
                required String userId,
                required String appId,
                required String fcmToken,
              }) async {
                deletes.add(<String, String>{
                  'userId': userId,
                  'appId': appId,
                  'fcmToken': fcmToken,
                });
              },
        );

        final synced = await service.syncFcmToken(userId: 'driver-42');
        expect(synced, 'fcm-token-initial-123');
        expect(upserts.length, 1);
        expect(upserts.first['onConflict'], 'user_id,app_id,fcm_token');
        final firstPayload = upserts.first['payload'] as Map<String, dynamic>;
        expect(firstPayload['user_id'], 'driver-42');
        expect(firstPayload['app_id'], CoreAppIds.conductores);
        expect(firstPayload['fcm_token'], 'fcm-token-initial-123');
        expect(firstPayload['platform'], 'android');
        expect(legacySaves.length, 1);
        expect(legacySaves.first['token'], 'fcm-token-initial-123');

        // Al refrescar token vía onTokenRefresh actualiza ambos destinos.
        refreshController.add('fcm-token-refreshed-456');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(upserts.length, 2);
        expect(
          (upserts.last['payload'] as Map<String, dynamic>)['fcm_token'],
          'fcm-token-refreshed-456',
        );
        expect(legacySaves.length, 2);

        // Al cerrar sesión elimina solo este dispositivo y solo `taxiya_conductores`.
        final removed = await service.unregisterCurrentDeviceToken();
        expect(removed, isTrue);
        expect(deletes.length, 1);
        expect(deletes.first, <String, String>{
          'userId': 'driver-42',
          'appId': CoreAppIds.conductores,
          'fcmToken': 'fcm-token-refreshed-456',
        });

        await refreshController.close();
        await service.dispose();
      },
    );

    test(
      'deduplicates ad impressions in memory and tracks clicks with strict literals',
      () async {
        final adEvents = <Map<String, dynamic>>[];

        final service = CorePlatformService(
          config: CoreAppConfig.pasajeros,
          hasActiveSessionOverride: true,
          currentUserIdOverride: 'user-1',
          rpcExecutor: (String fnName, Map<String, dynamic> params) async {
            adEvents.add(<String, dynamic>{'fn': fnName, ...params});
            return <String, dynamic>{'ok': true};
          },
        );

        // La misma campaña se registra una sola vez para 'impression'.
        final imp1 = await service.trackAdImpression('camp-uuid-1');
        final imp2 = await service.trackAdImpression('camp-uuid-1');
        final imp3 = await service.trackAdImpression('camp-uuid-2');
        expect(imp1, isTrue);
        expect(imp2, isFalse);
        expect(imp3, isTrue);

        // 'click' se registra cada vez que el usuario toca el banner.
        final click1 = await service.trackAdClick('camp-uuid-1');
        final click2 = await service.trackAdClick('camp-uuid-1');
        expect(click1, isTrue);
        expect(click2, isTrue);

        // Literales inválidos son rechazados antes de invocar el RPC.
        final invalid = await service.trackAdEvent(
          campaignId: 'camp-uuid-1',
          eventType: 'view',
        );
        expect(invalid, isFalse);

        expect(adEvents.length, 4);
        expect(adEvents[0]['fn'], 'track_ad_event');
        expect(adEvents[0]['p_event_type'], 'impression');
        expect(adEvents[0]['p_campaign_id'], 'camp-uuid-1');
        expect(adEvents[1]['p_event_type'], 'impression');
        expect(adEvents[1]['p_campaign_id'], 'camp-uuid-2');
        expect(adEvents[2]['p_event_type'], 'click');
        expect(adEvents[3]['p_event_type'], 'click');

        await service.dispose();
      },
    );

    test(
      'resolves all core ad action_types safely (whatsapp, url, deep_link, none)',
      () {
        final waFromPhone = CoreAdActionResolver.resolveExternalUri(
          actionType: 'whatsapp',
          actionValue: '03835412345',
          campaignTitle: 'Panadería Sur',
        );
        expect(waFromPhone.toString(), contains('https://wa.me/5493835412345'));

        final waNoScheme = CoreAdActionResolver.resolveExternalUri(
          actionType: 'whatsapp',
          actionValue: 'wa.me/5493835400000?text=Hola',
        );
        expect(waNoScheme.toString(), 'https://wa.me/5493835400000?text=Hola');

        final webNoScheme = CoreAdActionResolver.resolveExternalUri(
          actionType: 'url',
          actionValue: 'taxiya.com.ar/promo',
        );
        expect(webNoScheme.toString(), 'https://taxiya.com.ar/promo');

        final unsafeJs = CoreAdActionResolver.resolveExternalUri(
          actionType: 'url',
          actionValue: 'javascript:alert(1)',
        );
        expect(unsafeJs, isNull);

        expect(
          CoreAdActionResolver.resolveDeepLink('taxiya://plans'),
          CoreDeepLinkTarget.plans,
        );
        expect(
          CoreAdActionResolver.resolveDeepLink('/ayuda'),
          CoreDeepLinkTarget.help,
        );
        expect(
          CoreAdActionResolver.hasExecutableAction(
            actionType: 'none',
            actionValue: 'https://example.com',
          ),
          isFalse,
        );
      },
    );
  });
}
