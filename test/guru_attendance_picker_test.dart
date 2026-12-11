import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/features/guru/screens/attendance_screen.dart';
import 'package:edu_sense/features/guru/screens/main_layout.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:edu_sense/widgets/custom_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_env.dart';

void main() {
  final errors = captureErrors();

  testWidgets('search, class selection, and continue use the existing route', (
    tester,
  ) async {
    await prepareFonts();
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myClassesProvider.overrideWithValue(['5A', '5B']),
          classSummariesProvider.overrideWith(
            (ref) async => const [
              ClassInfo(code: '5A', studentCount: 32, attendancePercent: 92),
              ClassInfo(code: '5B', studentCount: 30, attendancePercent: 88),
              ClassInfo(code: '6C', studentCount: 28, attendancePercent: 85),
            ],
          ),
          selectedClassProvider.overrideWith(_SelectedClassNotifier.new),
          todayProvider.overrideWithValue(DateTime(2026, 12, 8)),
        ],
        child: MaterialApp(
          theme: AppTheme.guruMapelDark,
          home: const MainLayout(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openAttendanceTab(tester);

    expect(
      find.text('Pilih kelas yang akan melakukan absensi'),
      findsOneWidget,
    );
    expect(find.text('Absensi Hari Ini'), findsOneWidget);
    expect(find.text('Selasa, 8 Desember 2026'), findsOneWidget);
    expect(find.text('32 siswa  •  92% hadir'), findsOneWidget);
    expect(find.text('Kelas 6C'), findsNothing);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byType(AttendancePickerScreen),
        matching: find.byType(TextField),
      ),
      '5b',
    );
    await tester.pumpAndSettle();
    expect(find.text('Kelas 5A'), findsNothing);
    expect(find.text('Kelas 5B'), findsOneWidget);

    await tester.tap(find.text('Kelas 5B'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    await tester.ensureVisible(find.text('Lanjutkan'));
    await tester.tap(find.text('Lanjutkan'));
    await tester.pumpAndSettle();

    expect(find.text('Input Absensi Manual'), findsOneWidget);
    expect(find.textContaining('Kelas 5B'), findsOneWidget);
    expect(errors, isEmpty);
  });

  testWidgets('no assigned classes shows empty state and disables continuing', (
    tester,
  ) async {
    await prepareFonts();
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myClassesProvider.overrideWithValue(const []),
          classSummariesProvider.overrideWith((ref) async => const []),
          selectedClassProvider.overrideWith(_NoSelectedClassNotifier.new),
        ],
        child: MaterialApp(
          theme: AppTheme.guruMapelDark,
          home: const MainLayout(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openAttendanceTab(tester);

    expect(find.text('Belum ada kelas tersedia'), findsOneWidget);
    expect(
      tester.widget<CustomButton>(find.byType(CustomButton).last).onPressed,
      isNull,
    );
    expect(errors, isEmpty);
  });

  testWidgets('unmatched search has an empty state and requires selection', (
    tester,
  ) async {
    await prepareFonts();
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          myClassesProvider.overrideWithValue(['5A']),
          classSummariesProvider.overrideWith(
            (ref) async => const [
              ClassInfo(code: '5A', studentCount: 32, attendancePercent: 92),
            ],
          ),
          selectedClassProvider.overrideWith(_NoSelectedClassNotifier.new),
        ],
        child: MaterialApp(
          theme: AppTheme.guruMapelDark,
          home: const MainLayout(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openAttendanceTab(tester);

    await tester.enterText(
      find.descendant(
        of: find.byType(AttendancePickerScreen),
        matching: find.byType(TextField),
      ),
      '9Z',
    );
    await tester.pumpAndSettle();
    expect(find.text('Kelas tidak ditemukan'), findsOneWidget);
    expect(
      tester.widget<CustomButton>(find.byType(CustomButton).last).onPressed,
      isNull,
    );
    expect(errors, isEmpty);
  });
}

Future<void> _openAttendanceTab(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Absen'),
    ),
  );
  await tester.pumpAndSettle();
}

class _SelectedClassNotifier extends SelectedClassNotifier {
  @override
  String build() => '5A';
}

class _NoSelectedClassNotifier extends SelectedClassNotifier {
  @override
  String build() => '';
}
