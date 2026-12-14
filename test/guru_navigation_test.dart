import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/core/theme_preference.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:edu_sense/features/guru/screens/main_layout.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_env.dart';

void main() {
  final errors = captureErrors();

  testWidgets('Wali Kelas keeps its original three-tab navigation', (
    tester,
  ) async {
    await prepareFonts();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          teacherRoleProvider.overrideWithValue(TeacherRole.waliKelas),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const MainLayout()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BottomNavigationBar), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Hadir'), findsOneWidget);
    expect(find.text('Kelas'), findsOneWidget);
    expect(errors, isEmpty);
  });

  testWidgets('desktop rail honors the chosen and system modes without changing role or tab', (tester) async {
    await prepareFonts();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    SharedPreferences.setMockInitialValues({themeModeKey: 'light'});
    final storage = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [themePrefsProvider.overrideWithValue(storage)],
      child: Consumer(builder: (context, ref, _) => MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ref.watch(appThemeModeProvider),
        home: const MainLayout(),
      )),
    ));
    await tester.pumpAndSettle();
    final rail = find.byType(NavigationRail);
    expect(tester.widget<NavigationRail>(rail).extended, isTrue);
    expect(Theme.of(tester.element(rail)).brightness, Brightness.light);
    await tester.tap(find.descendant(of: rail, matching: find.text('Jadwal')));
    await tester.pumpAndSettle();
    for (final (before, after, key) in [('Terang','Gelap','dark'), ('Gelap','Sistem','system')]) {
      await tester.tap(find.byTooltip('Tema: $before'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(after));
      await tester.pumpAndSettle();
      expect(storage.getString(themeModeKey), key);
      expect(Theme.of(tester.element(rail)).brightness, Brightness.dark);
      expect(tester.widget<NavigationRail>(rail).selectedIndex, 1);
      expect(find.text('Jadwal Mengajar'), findsOneWidget);
    }
    tester.view.physicalSize = const Size(320, 700);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byTooltip('Tema: Sistem'), findsOneWidget);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 1);
    expect(errors, isEmpty);
  });

  testWidgets(
    'teacher navigation keeps its tabs and changes the selected tab',
    (tester) async {
      await prepareFonts();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(theme: AppTheme.light, home: const MainLayout()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(
        tester
            .widgetList<NavigationDestination>(
              find.byType(NavigationDestination),
            )
            .map((destination) => destination.label)
            .toList(),
        ['Home', 'Jadwal', 'Absen', 'Kelas'],
      );
      final navigationElement = tester.element(find.byType(NavigationBar));
      expect(Theme.of(navigationElement).brightness, Brightness.light);
      expect(Theme.of(navigationElement).scaffoldBackgroundColor, AppColors.light.fo);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Jadwal'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Jadwal Mengajar'), findsOneWidget);
      expect(find.text('Pilih kelas terlebih dahulu.'), findsOneWidget);
      expect(find.text('Sen'), findsOneWidget);
      expect(find.text('Jum'), findsOneWidget);
      expect(find.text('Sab'), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Absen'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pilih Kelas'), findsOneWidget);
      expect(find.text('Belum ada kelas tersedia'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Absen'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        2,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Kelas'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        3,
      );
      expect(errors, isEmpty);
    },
  );
}
