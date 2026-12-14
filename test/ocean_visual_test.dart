import 'dart:io';
import 'dart:ui' as ui;

import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/core/theme_preference.dart';
import 'package:edu_sense/features/admin/screens/admin_main_layout.dart';
import 'package:edu_sense/features/guru/screens/login_screen.dart';
import 'package:edu_sense/features/guru/screens/main_layout.dart';
import 'package:edu_sense/features/guru/screens/native_role_selection_screen.dart';
import 'package:edu_sense/features/orang_tua/providers/parent_providers.dart'
    as parent;
import 'package:edu_sense/features/orang_tua/screens/parent_main_layout.dart';
import 'package:edu_sense/features/web_auth/screens/web_role_selection_screen.dart';
import 'package:edu_sense/features/website/data/website_models.dart' as model;
import 'package:edu_sense/features/website/providers/website_providers.dart'
    as site;
import 'package:edu_sense/features/website/screens/website_main_layout.dart';
import 'package:edu_sense/main.dart' as native;
import 'package:edu_sense/main_website.dart' as web;
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:edu_sense/repositories/academic_admin_repository.dart';
import 'package:edu_sense/repositories/admin_repository.dart';
import 'package:edu_sense/repositories/auth_repository.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:edu_sense/repositories/parent_repository.dart';
import 'package:edu_sense/widgets/axis_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

// Screens are production widgets. All academic data here is from TEST
// repositories: the captures exercise layout, not authentication or persistence of grades.
class _VisualTeacher extends SessionNotifier {
  _VisualTeacher(this.role);
  final TeacherRole role;
  @override
  Session build() => Session(status: AuthStatus.signedIn, role: role, classes: const ['5A'], user: const AuthUser(id: 7, name: 'Guru Uji', email: 'qa@example.invalid', mustChangePassword: false));
}

ProviderContainer _container(SharedPreferences prefs, [TeacherRole? role]) =>
    ProviderContainer(
      overrides: [
        themePrefsProvider.overrideWithValue(prefs),
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        adminRepositoryProvider.overrideWithValue(FakeAdminRepository()),
        academicAdminRepositoryProvider.overrideWithValue(
          FakeAcademicAdminRepository(),
        ),
        guruRepositoryProvider.overrideWithValue(FakeGuruRepository()),
        parentRepositoryProvider.overrideWithValue(FakeParentRepository()),
        if (role != null) sessionProvider.overrideWith(() => _VisualTeacher(role)),
        site.schoolInfoProvider.overrideWith(
          (_) async => model.SchoolInfo.empty,
        ),
        site.newsProvider.overrideWith((_) async => []),
        site.activitiesProvider.overrideWith((_) async => []),
        site.facilitiesProvider.overrideWith((_) async => []),
        site.sitePagesProvider.overrideWith((_) async => {}),
        site.faqProvider.overrideWith((_) async => []),
      ],
    );

Future<void> _capture(WidgetTester t, GlobalKey key, String name) async {
  final dest = Platform.environment['EDUSENSE_QA_PNG'];
  if (dest == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final img = await boundary.toImage();
    try {
      final raw = (await img.toByteData(format: ui.ImageByteFormat.png))!;
      final target = File('$dest/$name.png');
      await target.create(exclusive: true);
      await target.writeAsBytes(
        raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
      );
    } finally {
      img.dispose();
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, path) in [
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  testWidgets(
    'device preference reopens across native and website entrypoints',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      for (final (app, surface, before, after)
          in <(Widget, Type, ThemeMode, ThemeMode)>[
            (
              const native.AplikasiGuruApp(),
              NativeRoleSelectionScreen,
              ThemeMode.system,
              ThemeMode.dark,
            ),
            (
              const web.WebsiteApp(),
              WebsiteMainLayout,
              ThemeMode.dark,
              ThemeMode.light,
            ),
            (
              const native.AplikasiGuruApp(),
              NativeRoleSelectionScreen,
              ThemeMode.light,
              ThemeMode.system,
            ),
          ]) {
        final c = _container(prefs);
        await t.pumpWidget(UncontrolledProviderScope(container: c, child: app));
        await t.pumpAndSettle();
        expect(
          t.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          before,
        );
        expect(
          Theme.of(t.element(find.byType(surface))).brightness,
          before == ThemeMode.dark ? Brightness.dark : Brightness.light,
        );
        expect(
          await c.read(appThemeModeProvider.notifier).choose(after),
          isTrue,
        );
        await t.pumpAndSettle();
        expect(
          t.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          after,
        );
        expect(prefs.getString(themeModeKey), after.name);
        await t.pumpWidget(const SizedBox());
        c.dispose();
      }
    },
  );
  for (final name in [
    'website',
    'selector',
    'login',
    'guru',
    'wali',
    'admin',
    'parent',
    'chart-table',
  ]) {
    for (final width in [320, 1440]) {
      testWidgets('Ocean $name $width', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width.toDouble(), width == 320 ? 760 : 900);
        addTearDown(t.view.reset);
        t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
        SharedPreferences.setMockInitialValues({});
        final c = _container(
          await SharedPreferences.getInstance(),
          switch (name) {
            'guru' => TeacherRole.guruMapel,
            'wali' => TeacherRole.waliKelas,
            _ => null,
          },
        );
        addTearDown(c.dispose);
        c.read(selectedClassProvider.notifier).select('5A');
        if (name == 'chart-table') {
          c
              .read(parent.activeTabProvider.notifier)
              .openSubPage(parent.ParentSubPage.statistik);
        }
        final screen = switch (name) {
          'website' => const WebsiteMainLayout(),
          'selector' => const WebRoleSelectionScreen(),
          'login' => const LoginScreen(
            initialRole: TeacherRole.guruMapel,
            allowRoleSwitch: false,
          ),
          'admin' => const AdminMainLayout(),
          'guru' || 'wali' => const MainLayout(),
          _ => const ParentMainLayout(),
        };
        final key = GlobalKey();
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: RepaintBoundary(
              key: key,
              child: Consumer(
                builder: (_, ref, _) => MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: ref.watch(appThemeModeProvider),
                  home: screen,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        if (name == 'chart-table') {
          expect(find.byType(AxisChart), findsWidgets);
          await Scrollable.ensureVisible(
            t.element(find.byType(AxisChart).first),
            alignment: 0.55,
          );
          await t.pumpAndSettle();
        }
        for (final mode in [
          ThemeMode.light,
          ThemeMode.dark,
          ThemeMode.system,
        ]) {
          expect(
            await c.read(appThemeModeProvider.notifier).choose(mode),
            isTrue,
          );
          await t.pumpAndSettle();
          expect(
            Theme.of(t.element(find.byWidget(screen))).brightness,
            mode == ThemeMode.light ? Brightness.light : Brightness.dark,
          );
          expect(t.takeException(), isNull);
          await _capture(t, key, '$name-$width-${mode.name}');
        }
        if (name == 'chart-table') {
          final toggle = find.text('Lihat tabel').first;
          await t.ensureVisible(toggle);
          await t.pumpAndSettle();
          await t.tap(toggle);
          await t.pumpAndSettle();
          expect(find.byType(DataTable), findsWidgets);
          await Scrollable.ensureVisible(
            t.element(find.byType(DataTable).first),
            alignment: 0.5,
          );
          await t.pumpAndSettle();
          await _capture(t, key, 'numbers-$width');
          expect(t.takeException(), isNull);
        }
      });
    }
  }
}
