import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'services/store.dart';
import 'services/vpn_controller.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  // Any unexpected Dart error is logged instead of closing the app.
  await runZonedGuarded<Future<void>>(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        debugPrint('FlutterError: ${details.exceptionAsString()}');
      };
      final store = await Store.open();
      final controller = VpnController(store);
      runApp(ZebStreamVpnApp(controller: controller));
      // Engine start is async; the UI shows a spinner until ready.
      unawaited(
        controller.init().catchError((Object e) {
          debugPrint('init failed: $e');
        }),
      );
    },
    (error, stack) {
      debugPrint('Unhandled error: $error');
    },
  );
}

class ZebStreamVpnApp extends StatelessWidget {
  const ZebStreamVpnApp({super.key, required this.controller});
  final VpnController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZEB Stream VPN',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Shell(controller: controller),
    );
  }
}
