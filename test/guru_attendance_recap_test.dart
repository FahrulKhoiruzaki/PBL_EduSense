import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/features/guru/screens/attendance_recap_screen.dart';
import 'package:edu_sense/features/guru/screens/main_layout.dart';
import 'package:edu_sense/features/orang_tua/data/parent_models.dart';
import 'package:edu_sense/models/academic_models.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/test_env.dart';

void main() {
  final errors = captureErrors();

  testWidgets(
    'recap opens from attendance picker and displays actual daily summary',
    (tester) async {
      await _prepare(tester);
      final repository = FakeGuruRepository();
      _setAttendanceTrend(repository);
      await _openRecap(tester, repository);

      expect(find.text('Rekap Absensi'), findsOneWidget);
      expect(find.textContaining('Kelas 5A'), findsOneWidget);
      expect(find.text('2 / 3 siswa'), findsOneWidget);
      expect(find.text('1 siswa belum diabsen'), findsNothing);
      expect(find.text('Statistik Kehadiran'), findsOneWidget);
      expect(find.text('Hadir'), findsWidgets);
      expect(find.text('Terlambat'), findsWidgets);
      expect(find.text('Alpa'), findsWidgets);
      expect(errors, isEmpty);
    },
  );

  testWidgets(
    'period tabs use available backend data and show honest empty states',
    (tester) async {
      await _prepare(tester);
      final repository = FakeGuruRepository();
      _setAttendanceTrend(repository);
      await _openRecap(tester, repository);

      await tester.tap(find.text('Mingguan'));
      await tester.pumpAndSettle();
      expect(find.text('Kehadiran Mingguan'), findsOneWidget);
      expect(find.text('Tren Kehadiran'), findsOneWidget);

      await tester.tap(find.text('Bulanan'));
      await tester.pumpAndSettle();
      expect(find.text('Rekap bulanan belum tersedia'), findsOneWidget);
      expect(find.text('Tren bulanan belum tersedia'), findsOneWidget);
      expect(errors, isEmpty);
    },
  );

  testWidgets(
    'search, status filter, and student history detail work with real models',
    (tester) async {
      await _prepare(tester);
      final repository = FakeGuruRepository()
        ..studentHistory = [
          HistoryItem(
            kind: HistoryKind.kehadiran,
            date: DateTime(2026, 12, 7),
            title: 'Terlambat',
            description: 'Tiba pukul 07:22.',
          ),
        ];
      await _openRecap(tester, repository);

      final searchField = find.descendant(
        of: find.byType(AttendanceRecapScreen),
        matching: find.byType(TextField),
      );
      await tester.scrollUntilVisible(
        searchField,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(searchField, 'Siti');
      await tester.pumpAndSettle();
      expect(find.text('Siti Aulia'), findsOneWidget);
      expect(find.text('Ahmad Rizky'), findsNothing);

      await tester.enterText(searchField, '');
      await tester.pumpAndSettle();
      final lateFilter = find.widgetWithText(ChoiceChip, 'Terlambat');
      await tester.scrollUntilVisible(
        lateFilter,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(lateFilter);
      await tester.pumpAndSettle();
      expect(find.text('Siti Aulia'), findsOneWidget);
      expect(find.text('Ahmad Rizky'), findsNothing);

      await tester.tap(find.text('Siti Aulia'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Riwayat kehadiran'), findsOneWidget);
      final historyRow = find.byKey(
        const ValueKey('attendance-history-2026-12-07T00:00:00.000'),
      );
      expect(historyRow, findsOneWidget);
      expect(
        find.descendant(
          of: historyRow,
          matching: find.text('7 Des 2026 · Terlambat'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: historyRow,
          matching: find.text('Tiba pukul 07:22.'),
        ),
        findsOneWidget,
      );
      expect(errors, isEmpty);
    },
  );

  testWidgets('export button offers three recap choices', (tester) async {
    await _prepare(tester);
    final repository = FakeGuruRepository();
    _setAttendanceTrend(repository);
    await _openRecap(tester, repository);

    await tester.tap(find.text('Unduh Rekap Excel'));
    await tester.pumpAndSettle();

    expect(find.text('Rekap kehadiran'), findsOneWidget);
    expect(find.text('Rekap akurasi'), findsOneWidget);
    expect(find.text('Keduanya'), findsOneWidget);
    expect(find.textContaining('Status absensi tanggal'), findsOneWidget);
    expect(
      find.textContaining('Log semua percobaan pindai'),
      findsOneWidget,
    );
    expect(errors, isEmpty);
  });

  for (final part in AttendanceRecapPart.values) {
    testWidgets('export sheet requests the ${part.wire} recap', (tester) async {
      await _prepare(tester);
      final repository = FakeGuruRepository();
      _setAttendanceTrend(repository);
      await _openRecap(tester, repository);

      await tester.tap(find.text('Unduh Rekap Excel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('recap-export-${part.wire}')));
      await tester.pump(const Duration(seconds: 1));

      expect(repository.recapRequests, [part]);
      expect(errors, isEmpty);
    });
  }
}

void _setAttendanceTrend(FakeGuruRepository repository) {
  final data = repository.classes['5A']!;
  repository.classes['5A'] = ClassData(
    students: data.students,
    grades: data.grades,
    averageLiterasi: data.averageLiterasi,
    averageNumerasi: data.averageNumerasi,
    literasiTrend: data.literasiTrend,
    numerasiTrend: data.numerasiTrend,
    attendanceTrend: data.attendanceTrend,
    period: data.period,
    trendPoints: TrendSet(
      attendance: [
        TrendPoint(weekStart: DateTime(2026, 12, 1), value: 82, count: 12),
        TrendPoint(weekStart: DateTime(2026, 12, 7), value: 87, count: 15),
      ],
    ),
  );
}

Future<void> _prepare(WidgetTester tester) async {
  await prepareFonts();
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1
    ..viewPadding = const FakeViewPadding(bottom: 52);
  addTearDown(tester.view.reset);
}

Future<void> _openRecap(
  WidgetTester tester,
  FakeGuruRepository repository,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        guruRepositoryProvider.overrideWithValue(repository),
        studentHistoryProvider.overrideWith(
          (ref, key) async => repository.studentHistory,
        ),
        currentUserIdProvider.overrideWithValue(1),
        myClassesProvider.overrideWithValue(['5A']),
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
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Absen'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Kelas 5A'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('Lihat Rekap Absensi'),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.text('Lihat Rekap Absensi'));
  await tester.pumpAndSettle();
  expect(find.byType(AttendanceRecapScreen), findsOneWidget);
}

class _SelectedClassNotifier extends SelectedClassNotifier {
  @override
  String build() => '5A';
}
