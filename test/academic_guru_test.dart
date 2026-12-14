import 'package:edu_sense/features/guru/widgets/period_selector.dart';
import 'package:edu_sense/main.dart';
import 'package:edu_sense/models/academic_models.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/repositories/auth_repository.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:edu_sense/widgets/axis_chart.dart';
import 'package:edu_sense/widgets/custom_button.dart';
import 'package:edu_sense/widgets/custom_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/test_env.dart';

/// Periode bawaan FakeGuruRepository (id 2 = aktif, id 1 = lalu).
final guruPeriods = <AcademicPeriod>[
  AcademicPeriod(
    id: 2,
    academicYear: '2026/2027',
    semester: 1,
    semesterLabel: 'Ganjil',
    label: 'Semester Ganjil 2026/2027',
    start: DateTime(2026, 7, 13),
    end: DateTime(2026, 12, 19),
    active: true,
  ),
  AcademicPeriod(
    id: 1,
    academicYear: '2025/2026',
    semester: 2,
    semesterLabel: 'Genap',
    label: 'Semester Genap 2025/2026',
    start: DateTime(2026, 1, 5),
    end: DateTime(2026, 6, 20),
    active: false,
  ),
];

Future<FakeGuruRepository> _boot(
  WidgetTester t, {
  FakeGuruRepository? guru,
  bool wali = false,
}) async {
  await prepareFonts();
  t.view.physicalSize = const Size(780, 1688);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);

  final repo = guru ?? FakeGuruRepository();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        guruRepositoryProvider.overrideWithValue(repo),
      ],
      child: const AplikasiGuruApp(),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text(wali ? 'Wali Kelas' : 'Guru Mapel'));
  await t.pumpAndSettle();
  await t.enterText(
    find.byType(TextField).at(0),
    wali ? 'bu.rina@contoh.id' : 'pak.andi@contoh.id',
  );
  await t.enterText(find.byType(TextField).at(1), 'Guru12345');
  await t.tap(find.text('Masuk').last);
  await t.pumpAndSettle();
  return repo;
}

Future<void> _openGrades(WidgetTester t) async {
  await t.tap(find.text('Kelas').last);
  await t.pumpAndSettle();
  await t.tap(find.text('Nilai'));
  await t.pumpAndSettle();
}

Future<void> _choose(WidgetTester t, String current, String option) async {
  await t.tap(find.text(current).last);
  await t.pumpAndSettle();
  await t.tap(find.text(option).last);
  await t.pumpAndSettle();
}

Distribution _dist(List<int> n, {String? kelas}) {
  final classified = n.reduce((a, b) => a + b);
  return Distribution(
    total: classified + 2,
    classified: classified,
    incomplete: 1,
    withoutGrades: 1,
    className: kelas,
    categories: [
      for (var i = 0; i < 3; i++)
        CategoryCount(
          classification: Classification.values[i],
          count: n[i],
          percent: double.parse((n[i] / classified * 100).toStringAsFixed(1)),
        ),
    ],
  );
}

/// Periode untuk riwayat pada rapor siswa (mimetik `periode` backend).
AcademicPeriod _period(int id, String year, int semester, DateTime start) =>
    AcademicPeriod(
      id: id,
      academicYear: year,
      semester: semester,
      semesterLabel: semester == 1 ? 'Ganjil' : 'Genap',
      label: 'Semester ${semester == 1 ? 'Ganjil' : 'Genap'} $year',
      start: start,
      end: start.add(const Duration(days: 160)),
      active: false,
    );

/// Rapor siswa dengan riwayat per periode (mimetik respons backend yang sudah difilter sesuai
/// peran — di sini kita menguji UI terhadap data riwayat apa pun yang dikirim server).
StudentReport _reportWithHistory(
  List<({int id, String name, double? score})> Function() perPeriod, {
  required List<AcademicPeriod> periods,
}) {
  return StudentReport(
    studentId: 1,
    name: 'Ahmad Rizky',
    nis: null,
    className: '5A',
    period: periods.last,
    literasi: null,
    numerasi: null,
    classification: null,
    summary: const ReportSummary(
      subjects: 0,
      complete: 0,
      incomplete: 0,
      notGraded: 0,
      noComponents: 0,
      average: null,
    ),
    subjects: const [],
    history: [
      for (final p in periods)
        ReportHistoryPeriod(
          period: p,
          classification: null,
          subjects: [
            for (final m in perPeriod())
              (
                id: m.id,
                name: m.name,
                status: GradeStatus.lengkap,
                finalScore: m.score,
              ),
          ],
        ),
    ],
    legacyGrades: 0,
    attendance: AttendanceTally.fromJson(null),
    trends: TrendSet.empty,
    note: null,
  );
}

void main() {
  final errors = captureErrors();

  testWidgets('attendance class picker keeps manual status entry available', (
    t,
  ) async {
    final guru = FakeGuruRepository();
    await _boot(t, guru: guru);

    await t.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Absen'),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Kelas 5A'), findsOneWidget);

    await t.tap(find.text('Kelas 5A'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Lanjutkan'));
    await t.tap(find.text('Lanjutkan'));
    await t.pumpAndSettle();
    expect(find.text('Input Absensi Manual'), findsOneWidget);
    expect(find.textContaining('Kelas 5A'), findsOneWidget);

    await t.tap(find.byIcon(Icons.keyboard_arrow_down_rounded).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Sakit').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Simpan Absensi (1)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Simpan').last);
    await t.pumpAndSettle();

    expect(guru.attendanceCalls, [(1, AttendanceStatus.sakit, '')]);
    await t.pump(const Duration(seconds: 3));
    expect(errors, isEmpty);
  });

  testWidgets('grade form: subject and component come from the admin setup', (
    t,
  ) async {
    final guru = await _boot(t);
    await _openGrades(t);
    expect(
      find.textContaining('Bahasa Indonesia · Ulangan Harian'),
      findsOneWidget,
    );

    await t.tap(find.text('+ Tambah Nilai'));
    await t.pumpAndSettle();
    expect(find.text('Tugas (bobot 40)'), findsOneWidget);

    // Komponen nonaktif tidak ditawarkan.
    await t.tap(find.text('Tugas (bobot 40)'));
    await t.pumpAndSettle();
    expect(find.text('Lama'), findsNothing);
    await t.tap(find.text('Tugas (bobot 40)').last);
    await t.pumpAndSettle();

    await _choose(t, 'Bahasa Indonesia', 'Bahasa Jawa (Muatan Lokal)');
    expect(find.text('Praktik'), findsOneWidget);
    expect(
      find.text(
        'Komponen ini tidak dihitung untuk nilai akhir berbobot mapel.',
      ),
      findsOneWidget,
    );

    await t.enterText(find.byType(TextField).at(0), '91');
    await t.ensureVisible(find.text('Simpan Nilai').last);
    await t.tap(find.text('Simpan Nilai'));
    await t.pumpAndSettle();
    final sent = guru.createdGrades.single;
    expect((sent.componentId, sent.value, sent.studentId), (110, 91, 1));
    await t.pump(const Duration(seconds: 3));
    expect(errors, isEmpty);
  });

  testWidgets('grade form explains why input is unavailable', (t) async {
    final guru = FakeGuruRepository()
      ..subjects = const [
        ClassSubject(
          id: 10,
          code: 'BIN',
          name: 'Bahasa Indonesia',
          type: SubjectType.umum,
          canInput: true,
          components: [],
        ),
      ];
    await _boot(t, guru: guru);
    await _openGrades(t);
    await t.tap(find.text('+ Tambah Nilai'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Komponen penilaian untuk mapel Anda pada periode ini belum ditetapkan admin.',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Tutup'));
    await t.pumpAndSettle();
    expect(guru.createdGrades, isEmpty);
    expect(errors, isEmpty);
  });

  testWidgets('period filter reloads class data for the chosen semester', (
    t,
  ) async {
    final guru = await _boot(t);
    await _openGrades(t);
    expect(guru.classDataPeriods.last, isNull);

    await _choose(
      t,
      'Semester Ganjil 2026/2027 (aktif)',
      'Semester Genap 2025/2026',
    );
    expect(guru.classDataPeriods.last, 1);
    expect(errors, isEmpty);
  });

  testWidgets(
    'wali: stats screen shows classification counts, percentages and comparison',
    (t) async {
      final guru = FakeGuruRepository();
      guru.classification = ClassificationSummary(
        period: guru.periods.first,
        rule: const ClassificationRule(
          method: ClassificationMethod.average,
          mahirMin: 80,
          cukupMin: 65,
        ),
        overall: _dist([2, 1, 1]),
        perClass: [
          _dist([2, 1, 1], kelas: '5A'),
        ],
        comparison: PeriodComparison(
          period: guru.periods.last,
          before: _dist([1, 2, 1]),
          now: _dist([2, 1, 1]),
          compared: 4,
          up: 1,
          down: 0,
          same: 3,
        ),
        note: null,
      );
      await _boot(t, guru: guru, wali: true);
      await t.tap(find.text('Kelas').last);
      await t.pumpAndSettle();
      await t.tap(
        find.descendant(
          of: find.byType(CustomCard),
          matching: find.text('Statistik Kelas'),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('2 siswa · 50%'), findsOneWidget);
      expect(find.text('1 siswa · 25%'), findsNWidgets(2));
      expect(
        find.textContaining('4 dari 6 siswa terklasifikasi'),
        findsOneWidget,
      );
      expect(find.textContaining('Mahir ≥ 80'), findsOneWidget);
      // Revisi final: grafik tren Literasi/Numerasi kelas diganti grafik akademik
      // (Rekap Semua Mapel); statistik hanya menampilkan tren kehadiran mingguan.
      expect(find.text('Tren nilai Literasi kelas'), findsNothing);
      expect(find.text('Tren nilai Numerasi kelas'), findsNothing);
      await t.scrollUntilVisible(find.text('Naik 1 · Tetap 3 · Turun 0'), 200);
      expect(find.text('Naik 1 · Tetap 3 · Turun 0'), findsOneWidget);
      expect(errors, isEmpty);
    },
  );

  testWidgets('learning stats explains when assigned-subject data is empty', (
    t,
  ) async {
    await _boot(t);
    await t.tap(find.text('Kelas').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Statistik Pembelajaran'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Belum ada mata pelajaran yang ditugaskan'),
      findsOneWidget,
    );
    expect(errors, isEmpty);
  });

  testWidgets('learning stats show actual assigned-subject averages', (
    t,
  ) async {
    final guru = FakeGuruRepository()
      ..classReport = ClassReport(
        period: guruPeriods.first,
        subjects: const [
          ClassReportSubject(
            id: 10,
            code: 'BIN',
            name: 'Bahasa Indonesia',
            type: SubjectType.umum,
            complete: 2,
            incomplete: 1,
            notGraded: 0,
            average: 85.5,
          ),
        ],
        students: const [
          ClassReportStudent(id: 1, name: 'Ahmad Rizky', cells: []),
          ClassReportStudent(id: 2, name: 'Siti Aulia', cells: []),
          ClassReportStudent(id: 3, name: 'Siswa Lima 3', cells: []),
        ],
        note: null,
      );
    await _boot(t, guru: guru);
    await t.tap(find.text('Kelas').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Statistik Pembelajaran'));
    await t.pumpAndSettle();

    expect(find.text('Statistik Pembelajaran'), findsOneWidget);
    expect(find.text('Bahasa Indonesia'), findsOneWidget);
    expect(find.text('Rata-rata Nilai Kelas'), findsOneWidget);
    expect(find.text('Distribusi Nilai'), findsOneWidget);
    expect(find.text('Siswa Performa Terbaik'), findsOneWidget);
    expect(find.textContaining('Mahir'), findsNothing);
    expect(errors, isEmpty);
  });

  testWidgets(
    'guru mapel class summary uses actual class data and quick links',
    (t) async {
      final guru = FakeGuruRepository()
        ..classReport = ClassReport(
          period: guruPeriods.first,
          subjects: const [
            ClassReportSubject(
              id: 10,
              code: 'BIN',
              name: 'Bahasa Indonesia',
              type: SubjectType.umum,
              complete: 2,
              incomplete: 1,
              notGraded: 0,
              average: 85.5,
            ),
          ],
          students: const [
            ClassReportStudent(
              id: 1,
              name: 'Ahmad Rizky',
              cells: [
                SubjectCell(
                  subjectId: 10,
                  status: GradeStatus.lengkap,
                  filled: 2,
                  required: 2,
                  finalScore: 92,
                ),
              ],
            ),
            ClassReportStudent(
              id: 2,
              name: 'Siti Aulia',
              cells: [
                SubjectCell(
                  subjectId: 10,
                  status: GradeStatus.lengkap,
                  filled: 2,
                  required: 2,
                  finalScore: 79,
                ),
              ],
            ),
          ],
          note: null,
        );
      await _boot(t, guru: guru);
      await t.tap(find.text('Kelas').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Ringkasan Kelas'));
      await t.pumpAndSettle();

      expect(find.text('Ringkasan Kelas'), findsOneWidget);
      expect(find.text('Kehadiran Hari Ini'), findsOneWidget);
      expect(find.text('Prestasi Akademik'), findsOneWidget);
      expect(find.text('85.5'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Tren Nilai Kelas'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tren Nilai Kelas'), findsOneWidget);
      expect(find.text('Aktivitas Terbaru'), findsNothing);
      expect(find.text('Akses Cepat'), findsNothing);
      expect(find.text('Rekap Absensi'), findsNothing);

      final thirtyDays = find.byWidgetPredicate(
        (widget) => widget is CustomButton && widget.label == '30 Hari',
      );
      expect(thirtyDays, findsOneWidget);
      await Scrollable.ensureVisible(t.element(thirtyDays), alignment: 0.5);
      await t.pumpAndSettle();
      expect(thirtyDays.hitTestable(), findsOneWidget);
      await t.tap(thirtyDays);
      await t.pumpAndSettle();
      expect(
        find.text('Rata-rata nilai yang tercatat pada 30 hari terakhir.'),
        findsOneWidget,
      );
      expect(errors, isEmpty);
    },
  );

  testWidgets('learning statistics uses tabs and scoped subject data', (
    t,
  ) async {
    final guru = FakeGuruRepository()
      ..classReport = ClassReport(
        period: guruPeriods.first,
        subjects: const [
          ClassReportSubject(
            id: 10,
            code: 'BIN',
            name: 'Bahasa Indonesia',
            type: SubjectType.umum,
            complete: 3,
            incomplete: 0,
            notGraded: 0,
            average: 87.5,
          ),
        ],
        students: const [
          ClassReportStudent(
            id: 1,
            name: 'Ahmad Rizky',
            cells: [
              SubjectCell(
                subjectId: 10,
                status: GradeStatus.lengkap,
                filled: 2,
                required: 2,
                finalScore: 92,
              ),
            ],
          ),
          ClassReportStudent(
            id: 2,
            name: 'Siti Aulia',
            cells: [
              SubjectCell(
                subjectId: 10,
                status: GradeStatus.lengkap,
                filled: 2,
                required: 2,
                finalScore: 85,
              ),
            ],
          ),
          ClassReportStudent(
            id: 3,
            name: 'Dimas Arya',
            cells: [
              SubjectCell(
                subjectId: 10,
                status: GradeStatus.lengkap,
                filled: 2,
                required: 2,
                finalScore: 70,
              ),
            ],
          ),
        ],
        note: null,
      );
    await _boot(t, guru: guru);
    await t.tap(find.text('Kelas').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Statistik Pembelajaran'));
    await t.pumpAndSettle();

    expect(find.text('Statistik Pembelajaran'), findsOneWidget);
    expect(find.text('Rata-rata Nilai Kelas'), findsOneWidget);
    expect(find.text('Distribusi Nilai'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Siswa Performa Terbaik'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Siswa Performa Terbaik'), findsOneWidget);
    expect(find.text('Ahmad Rizky'), findsOneWidget);

    await t.tap(find.text('Ketuntasan'));
    await t.pumpAndSettle();
    expect(find.text('Kelengkapan Penilaian'), findsOneWidget);
    expect(find.textContaining('KKM tidak tersedia'), findsOneWidget);
    expect(
      find.text('Semua siswa memiliki nilai akhir lengkap.'),
      findsOneWidget,
    );

    await t.scrollUntilVisible(
      find.text('Evaluasi'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.text('Evaluasi'));
    await t.pumpAndSettle();
    expect(find.text('Siswa Meningkat'), findsOneWidget);
    expect(find.text('Siswa Menurun'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Perlu Pendampingan'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Perlu Pendampingan'), findsOneWidget);
    expect(
      find.text('Data perbandingan nilai siswa antarperiode belum tersedia.'),
      findsOneWidget,
    );
    expect(errors, isEmpty);
  });

  testWidgets('learning statistics filters assigned subject and period', (
    t,
  ) async {
    final guru = FakeGuruRepository()
      ..subjects = const [
        ClassSubject(
          id: 10,
          code: 'BIN',
          name: 'Bahasa Indonesia',
          type: SubjectType.umum,
          canInput: true,
          components: [],
        ),
        ClassSubject(
          id: 20,
          code: 'MTK',
          name: 'Matematika',
          type: SubjectType.umum,
          canInput: true,
          components: [],
        ),
      ]
      ..classReport = ClassReport(
        period: guruPeriods.first,
        subjects: const [
          ClassReportSubject(
            id: 10,
            code: 'BIN',
            name: 'Bahasa Indonesia',
            type: SubjectType.umum,
            complete: 1,
            incomplete: 0,
            notGraded: 0,
            average: 85,
          ),
          ClassReportSubject(
            id: 20,
            code: 'MTK',
            name: 'Matematika',
            type: SubjectType.umum,
            complete: 1,
            incomplete: 0,
            notGraded: 0,
            average: 82,
          ),
        ],
        students: const [],
        note: null,
      );
    await _boot(t, guru: guru);
    await t.tap(find.text('Kelas').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Statistik Pembelajaran'));
    await t.pumpAndSettle();

    final subjectDropdown = find.byType(DropdownButton<int>);
    await t.tap(subjectDropdown);
    await t.pumpAndSettle();
    await t.tap(find.text('Matematika').last);
    await t.pumpAndSettle();
    expect(t.widget<DropdownButton<int>>(subjectDropdown).value, 20);

    final periodDropdown = find.byType(DropdownButton<int?>);
    await t.tap(periodDropdown);
    await t.pumpAndSettle();
    await t.tap(find.text('Semester Genap 2025/2026').last);
    await t.pumpAndSettle();
    expect(t.widget<DropdownButton<int?>>(periodDropdown).value, 1);
    expect(errors, isEmpty);
  });

  testWidgets('recap per subject lists component averages and final score', (
    t,
  ) async {
    await _boot(t);
    await _openGrades(t);
    await t.tap(find.text('Rekap per Mapel'));
    await t.pumpAndSettle();
    expect(
      find.text('Bahasa Indonesia · Semester Ganjil 2026/2027'),
      findsOneWidget,
    );
    expect(find.text('85'), findsNWidgets(2));
    expect(find.text('—'), findsOneWidget);
    expect(errors, isEmpty);
  });

  testWidgets('guru mapel does not see Literasi/Numerasi aggregates', (
    t,
  ) async {
    await _boot(t); // Guru Mapel (pak.andi)

    // Beranda: blok tren dan baris mingguan Literasi/Numerasi disembunyikan.
    expect(find.text('Rata-rata Literasi'), findsNothing);
    expect(find.text('Rata-rata Numerasi'), findsNothing);

    // Layar nilai: kartu rata-rata Literasi/Numerasi disembunyikan.
    await _openGrades(t);
    expect(find.text('Literasi'), findsNothing);
    expect(find.text('Numerasi'), findsNothing);

    // Statistik pembelajaran hanya menampilkan data mata pelajaran yang diampu.
    await t.tap(find.text('Kelas').last);
    await t.pumpAndSettle();
    expect(find.text('Daftar Siswa'), findsOneWidget);
    expect(find.text('Ringkasan Kelas'), findsOneWidget);
    expect(find.text('Rekap Semua Mapel'), findsNothing);
    expect(find.text('Now Brief'), findsNothing);
    await t.tap(find.text('Statistik Pembelajaran'));
    await t.pumpAndSettle();
    expect(find.text('Statistik Pembelajaran'), findsOneWidget);
    expect(find.text('Tren nilai Literasi kelas'), findsNothing);
    expect(find.text('Tren nilai Numerasi kelas'), findsNothing);
    expect(errors, isEmpty);
  });

  testWidgets(
    'wali kelas: no Literasi/Numerasi charts anywhere (final revision)',
    (t) async {
      await _boot(t, wali: true); // Wali Kelas (bu.rina, wali 5A)

      // Beranda wali: blok tren dan baris mingguan Literasi/Numerasi disembunyikan.
      expect(find.text('Rata-rata Literasi'), findsNothing);
      expect(find.text('Rata-rata Numerasi'), findsNothing);

      // Layar nilai: kartu rata-rata Literasi/Numerasi disembunyikan.
      await _openGrades(t);
      expect(find.text('Literasi'), findsNothing);
      expect(find.text('Numerasi'), findsNothing);

      // Statistik wali tetap menampilkan layar lama tanpa grafik Literasi/Numerasi.
      await t.tap(find.text('Kelas').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Statistik Kelas'));
      await t.pumpAndSettle();
      expect(find.text('Tren nilai Literasi kelas'), findsNothing);
      expect(find.text('Tren nilai Numerasi kelas'), findsNothing);

      // Detail siswa: kartu skor dan grafik mingguan Literasi/Numerasi disembunyikan.
      await t.tap(find.text('Kelas').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Siswa'));
      await t.pumpAndSettle();
      await t.tap(find.text('Ahmad Rizky'));
      await t.pumpAndSettle();
      expect(find.text('Skor Literasi'), findsNothing);
      expect(find.text('Skor Numerasi'), findsNothing);
      expect(find.text('Perkembangan Literasi'), findsNothing);
      expect(find.text('Perkembangan Numerasi'), findsNothing);
      expect(errors, isEmpty);
    },
  );

  test('GradeInput keeps the component id', () {
    final input = GradeInput(
      studentId: 1,
      componentId: 5,
      assessment: '',
      value: 70,
      date: DateTime(2026, 9, 1),
      note: '',
    );
    expect(input.componentId, 5);
  });

  testWidgets(
    'teacher learning stats use assigned-subject report without history',
    (t) async {
      final guru = FakeGuruRepository();
      await _boot(t, guru: guru); // Guru Mapel (pak.andi, mapel 5A & 5B)
      await t.tap(find.text('Kelas').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Statistik Pembelajaran'));
      await t.pumpAndSettle();

      expect(
        find.textContaining('Belum ada mata pelajaran yang ditugaskan'),
        findsOneWidget,
      );
      // Guru mapel tanpa pemilih periode — hanya periode aktif melalui provider.
      expect(find.byType(PeriodSelector), findsNothing);
      expect(find.text('Perkembangan rata-rata nilai kelas'), findsNothing);
      expect(guru.classHistoryCalls, isEmpty);
      expect(guru.classDataPeriods.where((p) => p != null), isEmpty);
      expect(errors, isEmpty);
    },
  );

  testWidgets('wali class report: period filter and class history chart shown', (
    t,
  ) async {
    final guru = FakeGuruRepository()
      ..classReport = ClassReport(
        period: guruPeriods.first,
        subjects: const [],
        students: const [],
        note: null,
      )
      ..classHistory = ClassHistory(
        periods: [
          ClassHistoryPeriod(
            period: guruPeriods.last,
            average: 80,
            subjects: const [],
          ),
        ],
      );
    await _boot(t, guru: guru, wali: true);
    await t.tap(find.text('Kelas').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Rekap Semua Mapel'));
    await t.pumpAndSettle();

    // §7/§11: wali melihat pemilih periode dan grafik riwayat rata-rata kelas.
    expect(find.byType(PeriodSelector), findsOneWidget);
    expect(guru.classHistoryCalls, ['5A']);
    expect(find.text('Perkembangan rata-rata nilai kelas'), findsOneWidget);
    expect(errors, isEmpty);
  });

  testWidgets(
    'guru mapel student detail: development charts appear only after selection',
    (t) async {
      final guru = FakeGuruRepository();
      final periods = [
        _period(1, '2025/2026', 2, DateTime(2026, 1, 5)),
        _period(2, '2026/2027', 1, DateTime(2026, 7, 13)),
      ];
      guru.studentReports = {
        // Riwayat untuk siswa 1: hanya dua periode terakhir (server memotong pre-assignment).
        ('5A', 1): _reportWithHistory(
          () => const [(id: 10, name: 'Bahasa Indonesia', score: 85)],
          periods: periods,
        ),
      };
      await _boot(t, guru: guru);
      await t.tap(find.text('Kelas').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Daftar Siswa'));
      await t.pumpAndSettle();

      // §5/§11: grafik individual hanya muncul setelah siswa dipilih.
      expect(find.text('Perkembangan akademik siswa'), findsNothing);
      await t.tap(find.text('Ahmad Rizky'));
      await t.pumpAndSettle();
      expect(find.text('Perkembangan akademik siswa'), findsOneWidget);
      // Mode default: Semua semester (rata-rata per periode).
      expect(find.text('Semua semester'), findsOneWidget);
      expect(find.text('Per mapel'), findsOneWidget);
      // Riwayat dibatasi server: hanya periode yang dikirim backend yang digambar.
      expect(guru.studentReportCalls.map((c) => c.$2), contains(1));
      expect(errors, isEmpty);
    },
  );

  testWidgets(
    'per-mapel mode shows only subjects present in the scoped history',
    (t) async {
      final guru = FakeGuruRepository();
      final periods = [
        _period(1, '2025/2026', 2, DateTime(2026, 1, 5)),
        _period(2, '2026/2027', 1, DateTime(2026, 7, 13)),
      ];
      guru.studentReports = {
        ('5A', 1): _reportWithHistory(
          // Guru mapel hanya mengampu Bahasa Indonesia — matematika tidak pernah dikirim server.
          () => const [(id: 10, name: 'Bahasa Indonesia', score: 85)],
          periods: periods,
        ),
      };
      await _boot(t, guru: guru);
      await t.tap(find.text('Kelas').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Daftar Siswa'));
      await t.pumpAndSettle();
      await t.tap(find.text('Ahmad Rizky'));
      await t.pumpAndSettle();

      // Segmen ada di bawah lipatan — gulir dulu sebelum menekannya.
      await t.scrollUntilVisible(find.text('Per mapel'), 200);
      await t.pumpAndSettle();
      await t.tap(find.text('Per mapel'));
      await t.pumpAndSettle();
      // Dropdown hanya memuat mapel pada riwayat yang dapat diakses.
      expect(find.text('Bahasa Indonesia'), findsWidgets);
      expect(find.text('Matematika'), findsNothing);
      // Panel grafik per mapel ada di bawah lipatan — gulir sampai terlihat.
      await t.scrollUntilVisible(
        find.text('Perkembangan nilai Bahasa Indonesia'),
        200,
      );
      await t.pumpAndSettle();
      expect(find.text('Perkembangan nilai Bahasa Indonesia'), findsOneWidget);
      expect(errors, isEmpty);
    },
  );

  testWidgets('history with a null final score is skipped, not drawn as zero', (
    t,
  ) async {
    final guru = FakeGuruRepository();
    final periods = [
      _period(1, '2025/2026', 2, DateTime(2026, 1, 5)),
      _period(2, '2026/2027', 1, DateTime(2026, 7, 13)),
    ];
    guru.studentReports = {
      ('5A', 1): StudentReport(
        studentId: 1,
        name: 'Ahmad Rizky',
        nis: null,
        className: '5A',
        period: periods.last,
        literasi: null,
        numerasi: null,
        classification: null,
        summary: const ReportSummary(
          subjects: 0,
          complete: 0,
          incomplete: 0,
          notGraded: 0,
          noComponents: 0,
          average: null,
        ),
        subjects: const [],
        history: [
          // Periode 1 tanpa nilai akhir (null) — tidak boleh jadi titik nol.
          ReportHistoryPeriod(
            period: periods[0],
            classification: null,
            subjects: const [
              (
                id: 10,
                name: 'Bahasa Indonesia',
                status: GradeStatus.belumLengkap,
                finalScore: null,
              ),
            ],
          ),
          ReportHistoryPeriod(
            period: periods[1],
            classification: null,
            subjects: const [
              (
                id: 10,
                name: 'Bahasa Indonesia',
                status: GradeStatus.lengkap,
                finalScore: 85,
              ),
            ],
          ),
        ],
        legacyGrades: 0,
        attendance: AttendanceTally.fromJson(null),
        trends: TrendSet.empty,
        note: null,
      ),
    };
    await _boot(t, guru: guru);
    await t.tap(find.text('Kelas').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Daftar Siswa'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ahmad Rizky'));
    await t.pumpAndSettle();

    // Mode per mapel: hanya periode 2 yang digambar; periode 1 tidak muncul sebagai 0.
    await t.scrollUntilVisible(find.text('Per mapel'), 200);
    await t.pumpAndSettle();
    await t.tap(find.text('Per mapel'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Perkembangan nilai Bahasa Indonesia'),
      200,
    );
    await t.pumpAndSettle();
    // Panel grafik per mapel (kartu "Riwayat nilai akhir" di atasnya juga memuat nama
    // periode, maka pencarian dibatasi ke dalam panel grafik ini saja).
    final panel = find.ancestor(
      of: find.text('Perkembangan nilai Bahasa Indonesia'),
      matching: find.byType(ChartPanel),
    );
    expect(find.text('Perkembangan nilai Bahasa Indonesia'), findsOneWidget);
    // Buka tabel data grafik: hanya periode dengan nilai akhir (null ≠ 0) yang jadi baris.
    await t.tap(find.descendant(of: panel, matching: find.text('Lihat tabel')));
    await t.pumpAndSettle();
    expect(
      find.descendant(
        of: panel,
        matching: find.text('Semester Ganjil 2026/2027'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: panel,
        matching: find.text('Semester Genap 2025/2026'),
      ),
      findsNothing,
    );
    expect(errors, isEmpty);
  });
}
