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

  testWidgets(
    'quick attendance shows real summary and filters unrecorded students',
    (tester) async {
      await _prepare(tester);
      final repository = _AttendanceRepository();
      repository.classes['5A'] = _classData;
      await _openClassAttendance(tester, repository);

      expect(find.text('Input Absensi Manual'), findsOneWidget);
      expect(find.textContaining('Kelas 5A'), findsOneWidget);
      expect(find.text('6 siswa'), findsOneWidget);
      expect(find.text('Belum diabsen'), findsWidgets);
      expect(find.text('Belum Diabsen'), findsOneWidget);

      await tester.tap(find.text('Belum Diabsen'));
      await tester.pumpAndSettle();
      expect(find.text('Siswa Belum Absen'), findsOneWidget);
      expect(find.text('Siswa Hadir'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'tidak ada');
      await tester.pumpAndSettle();
      expect(find.text('Siswa tidak ditemukan.'), findsOneWidget);
      expect(errors, isEmpty);
    },
  );

  testWidgets(
    'individual status changes immediately and saves through existing API',
    (tester) async {
      await _prepare(tester);
      final repository = _AttendanceRepository();
      repository.classes['5A'] = _classData;
      await _openClassAttendance(tester, repository);

      await tester.tap(find.text('Belum Diabsen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilih'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sakit').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semua'));
      await tester.pumpAndSettle();
      final noteButton = find.descendant(
        of: find.byKey(const ValueKey('attendance-6')),
        matching: find.text('Tambah catatan'),
      );
      await tester.scrollUntilVisible(
        noteButton,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(noteButton);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Butuh perhatian');
      await tester.pump();

      expect(find.text('Sakit'), findsWidgets);
      expect(find.text('Simpan Absensi (1)'), findsOneWidget);

      await tester.tap(find.text('Simpan Absensi (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Simpan perubahan absensi?'), findsOneWidget);
      expect(find.textContaining('1 Sakit'), findsOneWidget);

      await tester.tap(find.text('Simpan').last);
      await tester.pumpAndSettle();
      expect(repository.attendanceCalls, [
        (6, AttendanceStatus.sakit, 'Butuh perhatian'),
      ]);
      expect(find.text('Absensi berhasil disimpan.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(errors, isEmpty);
    },
  );

  testWidgets(
    'mark all confirms and only changes students without attendance',
    (tester) async {
      await _prepare(tester);
      final repository = _AttendanceRepository();
      repository.classes['5A'] = _classData;
      await _openClassAttendance(tester, repository);

      await tester.tap(find.text('Tandai Semua Hadir'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 siswa yang belum diabsen'), findsOneWidget);

      await tester.tap(find.text('Tandai Hadir'));
      await tester.pumpAndSettle();
      expect(find.text('Simpan Absensi (1)'), findsOneWidget);

      await tester.tap(find.text('Simpan Absensi (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan').last);
      await tester.pumpAndSettle();

      expect(repository.attendanceCalls, [(6, AttendanceStatus.hadir, '')]);
      await tester.pump(const Duration(seconds: 3));
      expect(errors, isEmpty);
    },
  );

  testWidgets('save prevents duplicate submissions while request is pending', (
    tester,
  ) async {
    await _prepare(tester);
    final gate = Completer<void>();
    final repository = _AttendanceRepository(saveGate: gate);
    repository.classes['5A'] = _classData;
    await _openClassAttendance(tester, repository);

    await tester.tap(find.text('Belum Diabsen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilih'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hadir').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan Absensi (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan').last);
    await tester.pump();
    await tester.pump();

    expect(find.text('Menyimpan...'), findsOneWidget);
    expect(repository.attemptedCalls, [(6, AttendanceStatus.hadir, '')]);

    await tester.tap(find.text('Menyimpan...'));
    await tester.pump();
    expect(repository.attemptedCalls.length, 1);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Absensi berhasil disimpan.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(errors, isEmpty);
  });

  testWidgets('save shows backend error and keeps draft changes', (
    tester,
  ) async {
    await _prepare(tester);
    final repository = _AttendanceRepository(
      saveError: const ApiException(
        type: ApiErrorType.validation,
        message: 'Absensi gagal disimpan.',
      ),
    );
    repository.classes['5A'] = _classData;
    await _openClassAttendance(tester, repository);

    await tester.tap(find.text('Belum Diabsen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilih'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Izin').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan Absensi (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan').last);
    await tester.pumpAndSettle();

    expect(find.text('Absensi gagal disimpan.'), findsOneWidget);
    expect(find.text('Simpan Absensi (1)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(errors, isEmpty);
  });
}

Future<void> _prepare(WidgetTester tester) async {
  await prepareFonts();
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1
    ..viewPadding = const FakeViewPadding(bottom: 52);
  addTearDown(tester.view.reset);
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
  await tester.scrollUntilVisible(
    find.text('Lanjutkan'),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.text('Lanjutkan'));
  await tester.pumpAndSettle();
  expect(find.byType(AttendanceClassScreen), findsOneWidget);
}

const _classData = ClassData(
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
    Student(
      id: 6,
      name: 'Siswa Belum Absen',
      classification: null,
      status: AttendanceStatus.alpa,
      literasi: 0,
      numerasi: 0,
      isAttendanceRecorded: false,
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
  _AttendanceRepository({this.saveGate, this.saveError});

  final Completer<void>? saveGate;
  final Object? saveError;
  final attemptedCalls = <(int, AttendanceStatus, String)>[];

  @override
  Future<void> setAttendance({
    required String classCode,
    required int studentId,
    required AttendanceStatus status,
    String note = '',
  }) async {
    attemptedCalls.add((studentId, status, note));
    if (saveGate != null) await saveGate!.future;
    if (saveError != null) throw saveError!;
    await super.setAttendance(
      classCode: classCode,
      studentId: studentId,
      status: status,
      note: note,
    );
  }
}

class _SelectedClassNotifier extends SelectedClassNotifier {
  @override
  String build() => '5A';
}
