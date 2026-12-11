import 'package:edu_sense/features/guru/screens/main_layout.dart';
import 'package:edu_sense/main.dart';
import 'package:edu_sense/models/academic_models.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/repositories/auth_repository.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:edu_sense/widgets/custom_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/test_env.dart';

void main() {
  final errors = captureErrors();

  testWidgets('dashboard keeps its sections and notification route', (
    tester,
  ) async {
    await prepareFonts();
    final guruRepository = FakeGuruRepository();
    guruRepository.activities = const [
      ActivityItem(
        title: 'Absensi kelas 5A',
        when: 'Hari ini · 07.15',
        target: NavTarget(AppRoute.attendanceClass),
      ),
    ];
    guruRepository.classReport = ClassReport(
      period: guruRepository.periods.first,
      subjects: const [
        ClassReportSubject(
          id: 1,
          code: 'BIN',
          name: 'Bahasa Indonesia',
          type: SubjectType.umum,
          complete: 2,
          incomplete: 1,
          notGraded: 0,
          average: 80,
        ),
        ClassReportSubject(
          id: 2,
          code: 'MTK',
          name: 'Matematika',
          type: SubjectType.umum,
          complete: 1,
          incomplete: 1,
          notGraded: 1,
          average: 70,
        ),
      ],
      students: const [],
      note: null,
    );
    tester.view
      ..physicalSize = const Size(640, 1688)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          guruRepositoryProvider.overrideWithValue(guruRepository),
        ],
        child: const AplikasiGuruApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guru Mapel'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'pak.andi@contoh.id');
    await tester.enterText(find.byType(TextField).at(1), 'Guru12345');
    await tester.tap(find.text('Masuk').last);
    await tester.pumpAndSettle();

    expect(find.byType(MainLayout), findsOneWidget);
    expect(find.text('Pak Andi'), findsNWidgets(2));
    expect(find.text('Guru Mapel'), findsOneWidget);
    expect(find.text('Ringkasan Hari Ini'), findsOneWidget);
    expect(find.text('Perkembangan Kelas'), findsOneWidget);
    expect(find.text('75'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('3 dari 6 penilaian lengkap'), findsOneWidget);
    expect(find.text('Aksi Cepat'), findsOneWidget);
    expect(find.text('Nilai'), findsOneWidget);
    expect(find.text('Statistik Pembelajaran'), findsOneWidget);
    expect(find.text('Ringkasan Kelas'), findsOneWidget);
    expect(find.text('Daftar Siswa'), findsOneWidget);
    expect(find.text('Perlu Perhatian'), findsOneWidget);
    expect(find.text('Aktivitas Terbaru'), findsOneWidget);
    expect(find.text('Absensi kelas 5A'), findsOneWidget);
    expect(find.text('Kelas aktif'), findsOneWidget);

    await tester.tap(find.text('Kelas aktif'));
    await tester.pumpAndSettle();
    expect(find.text('Pilih Kelas'), findsOneWidget);
    await tester.tap(find.text('Kelas 5B'));
    await tester.pumpAndSettle();
    expect(find.text('Kelas 5B'), findsOneWidget);

    await tester.tap(find.byTooltip('Notifikasi'));
    await tester.pumpAndSettle();
    expect(find.text('Notifikasi'), findsOneWidget);
    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();

    final summaryCard = find.ancestor(
      of: find.text('Ringkasan Kelas').last,
      matching: find.byType(CustomCard),
    );
    tester.widget<CustomCard>(summaryCard).onTap!();
    await tester.pumpAndSettle();
    expect(find.text('Ringkasan Kelas'), findsOneWidget);
    expect(find.text('Kehadiran Hari Ini'), findsOneWidget);
    expect(find.text('Aktivitas Terbaru'), findsNothing);
    expect(find.text('Akses Cepat'), findsNothing);

    expect(errors, isEmpty);
  });
}
