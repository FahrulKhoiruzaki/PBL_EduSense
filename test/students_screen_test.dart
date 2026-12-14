import 'dart:io';
import 'dart:ui' as ui;

import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/features/guru/screens/students_screen.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:edu_sense/repositories/admin_repository.dart';
import 'package:edu_sense/repositories/auth_repository.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

// Halaman Daftar Siswa memakai data TEST repository: yang diperiksa tata letak,
// pencarian, filter kategori, dan navigasi detail — bukan autentikasi/persistensi.
class _Teacher extends SessionNotifier {
  @override
  Session build() => const Session(
        status: AuthStatus.signedIn,
        role: TeacherRole.guruMapel,
        classes: ['5A'],
        user: AuthUser(
          id: 7,
          name: 'Guru Uji',
          email: 'qa@example.invalid',
          mustChangePassword: false,
        ),
      );
}

Future<void> _capture(WidgetTester t, GlobalKey key, String name) async {
  final dest = Platform.environment['EDUSENSE_QA_PNG'];
  if (dest == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final img = await boundary.toImage();
    try {
      final raw = (await img.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$dest/$name.png').writeAsBytes(
        raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
      );
    } finally {
      img.dispose();
    }
  });
}

ProviderContainer _container() => ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        adminRepositoryProvider.overrideWithValue(FakeAdminRepository()),
        guruRepositoryProvider.overrideWithValue(FakeGuruRepository()),
        sessionProvider.overrideWith(_Teacher.new),
      ],
    );

Finder _chip(String label) => find.text(label).first;

Future<void> _tapChip(WidgetTester t, String label) async {
  await t.ensureVisible(_chip(label));
  await t.pumpAndSettle();
  await t.tap(_chip(label));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  for (final (themeName, theme) in [
    ('dark', AppTheme.dark),
    ('light', AppTheme.light),
  ]) {
    for (final (label, width, height) in [
      ('412', 412.0, 915.0),
      ('320', 320.0, 640.0),
    ]) {
      testWidgets('students page keeps search, category filter, and detail route '
          '($themeName $label)', (t) async {
        t.view
          ..devicePixelRatio = 1
          ..physicalSize = Size(width, height);
        addTearDown(t.view.reset);

        final c = _container();
        addTearDown(c.dispose);
        c.read(selectedClassProvider.notifier).select('5A');

        final key = GlobalKey();
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: RepaintBoundary(
              key: key,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: theme,
                home: const Scaffold(body: StudentsScreen()),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Daftar Siswa'), findsOneWidget);
        expect(find.text('Kelas 5A'), findsWidgets);
        expect(find.text('3 siswa'), findsOneWidget);

        // Filter kriteria disusun grid 2 x 2 tanpa scroll horizontal:
        // Semua | Mahir, lalu Cukup | Perlu Pendampingan.
        const filterKeys = ['all', 'M', 'C', 'P'];
        final rects = [
          for (final k in filterKeys)
            t.getRect(find.byKey(ValueKey('student-filter-$k'))),
        ];
        for (final r in rects) {
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(width));
          expect(r.width, moreOrLessEquals(rects.first.width));
          expect(r.height, moreOrLessEquals(rects.first.height));
        }
        expect(rects[0].top, moreOrLessEquals(rects[1].top));
        expect(rects[2].top, moreOrLessEquals(rects[3].top));
        expect(rects[2].top, greaterThan(rects[0].bottom));
        expect(rects[2].left, moreOrLessEquals(rects[0].left));
        expect(rects[3].left, moreOrLessEquals(rects[1].left));
        expect(find.byType(SingleChildScrollView), findsNothing);
        final perluPill = find.byKey(const ValueKey('student-filter-P'));
        final perluText = t.getRect(
          find.descendant(
            of: perluPill,
            matching: find.text('Perlu Pendampingan'),
          ),
        );
        final perluPillRect = t.getRect(perluPill);
        expect(perluText.left, greaterThanOrEqualTo(perluPillRect.left));
        expect(perluText.right, lessThanOrEqualTo(perluPillRect.right));
        await _capture(t, key, 'students-$themeName-$label-semua');

        // Filter kategori: hanya siswa berklasifikasi Perlu Pendampingan.
        await _tapChip(t, 'Perlu Pendampingan');
        expect(c.read(filterProvider(Scopes.students)), 'P');
        expect(find.text('Dimas Arya'), findsOneWidget);
        expect(find.text('Ahmad Rizky'), findsNothing);
        expect(find.text('Menampilkan 1 dari 3 siswa'), findsOneWidget);
        await _capture(t, key, 'students-$themeName-$label-perlu');

        // Kondisi kosong saat pencarian tidak menemukan siswa.
        await _tapChip(t, 'Semua');
        expect(c.read(filterProvider(Scopes.students)), 'all');
        await t.enterText(find.byType(TextField), 'zzz');
        await t.pumpAndSettle();
        expect(
          find.text(
            'Tidak ada siswa yang cocok dengan pencarian atau filter ini.',
          ),
          findsOneWidget,
        );
        await _capture(t, key, 'students-$themeName-$label-kosong');

        // Pencarian dan filter dipakai bersamaan.
        await t.enterText(find.byType(TextField), 'a');
        await t.pumpAndSettle();
        await _tapChip(t, 'Mahir');
        expect(find.text('Siti Aulia'), findsOneWidget);
        await _capture(t, key, 'students-$themeName-$label-cari-filter');

        // Navigasi detail siswa tetap berfungsi.
        await t.tap(find.text('Siti Aulia'));
        await t.pumpAndSettle();
        expect(find.text('Detail Siswa'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  }
}
