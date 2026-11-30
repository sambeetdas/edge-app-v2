import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'providers/app_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('Edged FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Edged UncaughtError: $error\n$stack');
    return true;
  };

  final savedTheme = await ThemeModeNotifier.loadSavedThemeMode();
  runApp(
    ProviderScope(
      overrides: [
        initialThemeModeProvider.overrideWithValue(savedTheme),
      ],
      child: const EdgedApp(),
    ),
  );
}
