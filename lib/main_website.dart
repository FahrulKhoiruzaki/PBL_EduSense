import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'core/theme.dart';
import 'core/theme_preference.dart';
import 'features/web_auth/screens/web_shell.dart';
import 'widgets/app_overlays.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [themePrefsProvider.overrideWithValue(prefs)],
      child: const WebsiteApp(),
    ),
  );
}

class WebsiteApp extends ConsumerWidget {
  const WebsiteApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'SDN 02 Pakunden Kota Blitar',
      debugShowCheckedModeBanner: false,
      navigatorKey: rootNavigatorKey,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(appThemeModeProvider),
      home: const WebShell(),
    );
  }
}
