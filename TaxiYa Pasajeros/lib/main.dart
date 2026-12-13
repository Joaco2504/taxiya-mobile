import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:taxiya_core/taxiya_core.dart';

import 'src/passenger_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeTaxiyaCore();
  await CorePlatformService.initializeFirebaseSafely();
  unawaited(TaxiyaAdRuntime.ensureInitialized());
  if (TaxiyaEnv.mapboxAccessToken.isNotEmpty) {
    MapboxOptions.setAccessToken(TaxiyaEnv.mapboxAccessToken);
  }

  runApp(
    ProviderScope(
      overrides: [
        coreAppConfigProvider.overrideWithValue(CoreAppConfig.pasajeros),
      ],
      child: const PassengerApp(),
    ),
  );
}
