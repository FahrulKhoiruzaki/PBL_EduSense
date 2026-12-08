import 'dart:async';

import 'package:edu_sense/core/network/api_exception.dart';
import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/features/guru/screens/attendance_screen.dart';
import 'package:edu_sense/features/guru/screens/main_layout.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:edu_sense/widgets/app_overlays.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/test_env.dart';

void main() {
  final errors = captureErrors();

  testWidgets('summary reflects all five actual attendance statuses', (
    tester,
  ) async {
    await _prepare(tester);
    final repository = _AttendanceRepository();
    repository.classes['5A'] = _classDataWithAllStatuses;
    await _openClassAttendance(tester, repository);

    expect(find.text('Absensi Kelas'), findsOneWidget);
    expect(find.text('Kelas 5A'), findsWidgets);
    expect(find.text('5 siswa'), findsOneWidget);
    expect(find.text('8 Des 2026'), findsOneWidget);
    expect(find.text('Ringkasan Kehadiran'), findsOneWidget);
    expect(find.text('40% kehadiran tercatat'), findsOneWidget);
    expect(find.text('(20%)'), findsNWidgets(5));
    expect(find.text('Hadir'), findsWidgets);
    expect(find.text('Terlambat'), findsWidgets);
    expect(find.text('Izin'), findsWidgets);
    expect(find.text('Sakit'), findsWidgets);
    expect(find.text('Alpa'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Face Recognition'), 200);
    await tester.tap(find.text('Face Recognition'));
    await tester.pumpAndSettle();
    expect(find.text('Izin kamera diperlukan'), findsOneWidget);
    await tester.tap(find.text('Kembali'));
    await tester.pumpAndSettle();
    expect(errors, isEmpty);
  });

  testWidgets(
    'finishing attendance shows confirmation and loading until success',
    (tester) async {
      await _prepare(tester);
      final gate = Completer<void>();
      final repository = _AttendanceRepository(finishGate: gate);
      await _openClassAttendance(tester, repository);

      expect(find.text('Face Recognition'), findsOneWidget);
      await _scrollToFinishButton(tester);
      await tester.tap(find.text('Selesaikan Absensi'));
      await tester.pumpAndSettle();
      expect(find.text('Selesaikan absensi Kelas 5A?'), findsOneWidget);

      await tester.tap(find.text('Selesaikan').last);
      await tester.pump();
      expect(find.text('Menyimpan...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(repository.finishedClasses, ['5A']);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Absensi Kelas 5A selesai.'), findsOneWidget);
      expect(errors, isEmpty);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'finish failure shows backend error and does not report success',
    (tester) async {
      await _prepare(tester);
      final repository = _AttendanceRepository(
        finishError: const ApiException(
          type: ApiErrorType.validation,
          message: 'Masih ada siswa yang belum tercatat.',
        ),
      );
      await _openClassAttendance(tester, repository);

      expect(find.text('Face Recognition'), findsOneWidget);
      await _scrollToFinishButton(tester);
      await tester.tap(find.text('Selesaikan Absensi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Selesaikan').last);
      await tester.pumpAndSettle();

      expect(find.text('Masih ada siswa yang belum tercatat.'), findsOneWidget);
      expect(find.text('Absensi Kelas 5A selesai.'), findsNothing);
      expect(repository.finishedClasses, ['5A']);
      expect(errors, isEmpty);
      await tester.pump(const Duration(seconds: 3));
    },
  );
}

Future<void> _prepare(WidgetTester tester) async {
  await prepareFonts();
  tester.view
    ..physicalSize = const Size(320, 1000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _scrollToFinishButton(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('Selesaikan Absensi'),
    250,
    scrollable: find.byType(Scrollable).first,
  );
}

Future<void> _openClassAttendance(
  WidgetTester tester,
  _AttendanceRepository repository,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        guruRepositoryProvider.overrideWithValue(repository),
        currentUserIdProvider.overrideWithValue(1),
        myClassesProvider.overrideWithValue(['5A']),
        selectedClassProvider.overrideWith(_SelectedClassNotifier.new),
        todayProvider.overrideWithValue(DateTime(2026, 12, 8)),
      ],
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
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
  await tester.ensureVisible(find.text('Lanjutkan'));
  await tester.tap(find.text('Lanjutkan'));
  await tester.pumpAndSettle();
  expect(find.byType(AttendanceClassScreen), findsOneWidget);
}

const _classDataWithAllStatuses = ClassData(
  students: [
    Student(
      id: 1,
      name: 'Siswa Hadir',
      classification: null,
      status: AttendanceStatus.hadir,
      literasi: 0,
      numerasi: 0,
    ),
    Student(
      id: 2,
      name: 'Siswa Terlambat',
      classification: null,
      status: AttendanceStatus.terlambat,
      literasi: 0,
      numerasi: 0,
    ),
    Student(
      id: 3,
      name: 'Siswa Izin',
      classification: null,
      status: AttendanceStatus.izin,
      literasi: 0,
      numerasi: 0,
    ),
    Student(
      id: 4,
      name: 'Siswa Sakit',
      classification: null,
      status: AttendanceStatus.sakit,
      literasi: 0,
      numerasi: 0,
    ),
    Student(
      id: 5,
      name: 'Siswa Alpa',
      classification: null,
      status: AttendanceStatus.alpa,
      literasi: 0,
      numerasi: 0,
    ),
  ],
  grades: [],
  averageLiterasi: 0,
  averageNumerasi: 0,
  literasiTrend: [],
  numerasiTrend: [],
  attendanceTrend: [],
);

class _AttendanceRepository extends FakeGuruRepository {
  _AttendanceRepository({this.finishGate, this.finishError});

  final Completer<void>? finishGate;
  final Object? finishError;
  final finishedClasses = <String>[];

  @override
  Future<void> finishAttendance(String classCode) async {
    finishedClasses.add(classCode);
    if (finishGate != null) await finishGate!.future;
    if (finishError != null) throw finishError!;
  }
}

class _SelectedClassNotifier extends SelectedClassNotifier {
  @override
  String build() => '5A';
}
