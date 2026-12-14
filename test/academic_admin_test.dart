import 'dart:convert';
import 'dart:typed_data';

import 'package:edu_sense/core/network/api_client.dart';
import 'package:edu_sense/core/network/api_exception.dart';
import 'package:edu_sense/core/network/token_storage.dart';
import 'package:edu_sense/features/admin/screens/admin_main_layout.dart';
import 'package:edu_sense/models/academic_models.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/repositories/academic_admin_repository.dart';
import 'package:edu_sense/repositories/admin_repository.dart';
import 'package:edu_sense/widgets/axis_chart.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';
import 'support/test_env.dart';

typedef _Env = ({FakeAdminRepository admin, FakeAcademicAdminRepository academic});

Future<_Env> _boot(WidgetTester t, {FakeAcademicAdminRepository? academic}) async {
  await prepareFonts();
  t.view.physicalSize = const Size(1400, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final admin = FakeAdminRepository();
  final repo = academic ?? FakeAcademicAdminRepository();
  await t.pumpWidget(ProviderScope(
    overrides: [
      adminRepositoryProvider.overrideWithValue(admin),
      academicAdminRepositoryProvider.overrideWithValue(repo),
    ],
    child: harnessApp(const AdminMainLayout()),
  ));
  await t.pumpAndSettle();
  return (admin: admin, academic: repo);
}

Future<void> _openMenu(WidgetTester t, String label) async {
  await t.tap(find.descendant(of: find.byType(AdminSidebar), matching: find.text(label)));
  await t.pumpAndSettle();
}

Future<void> _drainToast(WidgetTester t) => t.pump(const Duration(seconds: 3));

Finder _field(String label) => find.ancestor(
      of: find.descendant(of: find.byType(Dialog), matching: find.text(label)),
      matching: find.byType(Column),
    ).first;

Future<void> _enter(WidgetTester t, String label, String text) async {
  await t.enterText(find.descendant(of: _field(label), matching: find.byType(TextField)), text);
}

Future<void> _pickChoice(WidgetTester t, String current, String option) async {
  await t.tap(find.text(current).last);
  await t.pumpAndSettle();
  await t.tap(find.text(option).last);
  await t.pumpAndSettle();
}

Future<void> _pickDate(WidgetTester t, int index, int day) async {
  await t.tap(find.text('Pilih tanggal').at(index));
  await t.pumpAndSettle();
  await t.tap(find.text('$day').last);
  await t.tap(find.text('OK'));
  await t.pumpAndSettle();
}

class _Recorder implements HttpClientAdapter {
  _Recorder(this.response);

  final Object? response;
  final requests = <(RequestOptions, String)>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
    }
    requests.add((options, utf8.decode(bytes)));
    return ResponseBody.fromString(
      jsonEncode(response),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<(ApiClient, _Recorder)> _client(Object? response) async {
  final rec = _Recorder(response);
  final tokens = MemoryTokenStorage();
  await tokens.write('tok');
  return (
    ApiClient(tokens: tokens, dio: Dio()..httpClientAdapter = rec, baseUrl: 'http://api.test/api/v1'),
    rec,
  );
}

void main() {
  final errors = captureErrors();

  testWidgets('theme switch stays reachable beside settings on desktop and phone', (t) async {
    await _boot(t);
    final menu = find.byTooltip('Tema: Sistem');
    expect(menu, findsOneWidget);
    await t.tap(menu);
    await t.pumpAndSettle();
    expect(find.text('Gelap'), findsOneWidget);
    await t.tapAt(const Offset(4, 4));
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(320, 720);
    await t.pumpAndSettle();
    expect(menu, findsOneWidget);
    await t.tap(find.byTooltip('Buka menu'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Tutup menu'), findsOneWidget);
    await t.tap(find.byTooltip('Tutup menu'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Pengaturan'), findsOneWidget);
    expect(errors, isEmpty);
  });

  group('repository contract', () {
    test('period, rule and component bodies match the API', () async {
      final (api, rec) = await _client({'id': 1});
      final repo = ApiAcademicAdminRepository(api);

      await repo.createPeriod(PeriodInput(
        academicYear: '2026/2027',
        semester: 2,
        start: DateTime(2027, 1, 4),
        end: DateTime(2027, 6, 19),
      ));
      await repo.saveRule(
        3,
        const ClassificationRule(method: ClassificationMethod.lowest, mahirMin: 80, cukupMin: 62.5),
      );
      await repo.createComponent(const ComponentInput(
        periodId: 3,
        subjectId: 9,
        name: 'Praktik',
        category: null,
        weight: null,
      ));

      final bodies = [for (final r in rec.requests) jsonDecode(r.$2) as Map<String, dynamic>];
      expect(rec.requests[0].$1.uri.path, '/api/v1/admin/academic/periods');
      expect(bodies[0], {
        'tahun_ajaran': '2026/2027',
        'semester': 2,
        'tanggal_mulai': '2027-01-04',
        'tanggal_selesai': '2027-06-19',
      });
      expect(rec.requests[1].$1.method, 'PUT');
      expect(rec.requests[1].$1.uri.path, '/api/v1/admin/academic/periods/3/rule');
      expect(bodies[1], {'metode': 'terendah', 'batas_mahir': 80.0, 'batas_cukup': 62.5});
      expect(bodies[2]['kategori'], isNull);
      expect(bodies[2]['bobot'], isNull);
      expect(bodies[2]['mapel_id'], 9);
    });

    test('a period without a rule returns null', () async {
      final (api, _) = await _client(null);
      expect(await ApiAcademicAdminRepository(api).fetchRule(1), isNull);
    });

    test('classification query sends periode_id and kelas only when set', () async {
      final (api, rec) = await _client({
        'periode': null,
        'aturan': null,
        'ringkasan': {'total_siswa': 0, 'terklasifikasi': 0, 'belum_lengkap': 0, 'tanpa_nilai': 0, 'kategori': []},
        'per_kelas': [],
        'perbandingan': null,
        'catatan': 'Periode akademik aktif belum ditetapkan admin.',
      });
      final repo = ApiAcademicAdminRepository(api);
      await repo.fetchClassification();
      await repo.fetchClassification(periodId: 2, classCode: '5A');
      expect(rec.requests[0].$1.uri.queryParameters, isEmpty);
      expect(rec.requests[1].$1.uri.queryParameters, {'periode_id': '2', 'kelas': '5A'});
    });

    test('mapel assignment sends mapel_id; removal targets one subject', () async {
      final (api, rec) = await _client(null);
      final repo = ApiAdminRepository(api);
      await repo.addMapel('5A', '7', subjectId: 3);
      await repo.removeMapel('5A', '7', subjectId: 3);
      expect(jsonDecode(rec.requests[0].$2), {'guru_id': '7', 'mapel_id': 3});
      expect(rec.requests[1].$1.uri.path, '/api/v1/admin/classes/5A/mapel/7');
      expect(rec.requests[1].$1.uri.queryParameters, {'mapel_id': '3'});
    });
  });

  testWidgets('periods: list, add with validation, activate', (t) async {
    final env = await _boot(t);
    await _openMenu(t, 'Periode Akademik');
    expect(find.text('Semester Ganjil 2026/2027'), findsOneWidget);
    expect(find.text('Aktif'), findsOneWidget);
    expect(find.text('0 nilai · 2 komponen'), findsOneWidget);

    await t.tap(find.text('+ Tambah Periode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tambah').last);
    await t.pump();
    expect(find.text('Kolom ini wajib diisi.'), findsNWidgets(3));

    await _enter(t, 'Tahun ajaran', '2026/2027');
    await _pickChoice(t, 'Ganjil (1)', 'Genap (2)');
    await _pickDate(t, 0, 20);
    await _pickDate(t, 0, 10);
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();
    expect(find.text('Tanggal selesai harus setelah tanggal mulai.'), findsOneWidget);
    expect(env.academic.createdPeriods, isEmpty);

    // Perbaiki tanggal selesai; server menolak (mis. tumpang tindih) dan pesannya muncul di kolom.
    await t.tap(find.byIcon(Icons.calendar_today).at(1));
    await t.pumpAndSettle();
    await t.tap(find.text('28').last);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    env.academic.nextError = const ApiException(
      type: ApiErrorType.conflict,
      message: 'Rentang tanggal bertumpang tindih.',
      fieldErrors: {'tanggal_mulai': 'Rentang tanggal bertumpang tindih dengan Semester Ganjil.'},
    );
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();
    expect(find.text('Rentang tanggal bertumpang tindih dengan Semester Ganjil.'), findsOneWidget);
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();
    final created = env.academic.createdPeriods.single;
    expect((created.academicYear, created.semester, created.end.day - created.start.day),
        ('2026/2027', 2, 8));
    await _drainToast(t);
    expect(find.text('Semester Genap 2026/2027'), findsOneWidget);

    await t.tap(find.text('Aktifkan').last);
    await t.pumpAndSettle();
    expect(find.text('Jadikan Semester Genap 2025/2026 periode aktif?'), findsOneWidget);
    await t.tap(find.text('Aktifkan').last);
    await t.pumpAndSettle();
    expect(env.academic.activated, [1]);
    await _drainToast(t);
    expect(errors, isEmpty);
  });

  testWidgets('classification rule: validated locally, then saved', (t) async {
    final env = await _boot(t);
    await _openMenu(t, 'Periode Akademik');
    await t.tap(find.text('Aturan').first);
    await t.pumpAndSettle();
    expect(find.textContaining('Belum ada ambang resmi'), findsOneWidget);

    await _enter(t, 'Batas Mahir (skor ≥)', '70');
    await _enter(t, 'Batas Cukup (skor ≥)', '75');
    await t.tap(find.text('Simpan Aturan'));
    await t.pumpAndSettle();
    expect(find.text('Batas Cukup harus lebih rendah dari batas Mahir.'), findsOneWidget);
    expect(env.academic.savedRules, isEmpty);

    await _enter(t, 'Batas Cukup (skor ≥)', '55,5');
    await _pickChoice(
      t,
      ClassificationMethod.average.label,
      ClassificationMethod.lowest.label,
    );
    await t.tap(find.text('Simpan Aturan'));
    await t.pumpAndSettle();
    final (periodId, rule) = env.academic.savedRules.single;
    expect((periodId, rule.method, rule.mahirMin, rule.cukupMin),
        (2, ClassificationMethod.lowest, 70.0, 55.5));
    await _drainToast(t);
    expect(errors, isEmpty);
  });

  testWidgets('subjects: filter muatan lokal, add a local subject with levels', (t) async {
    final env = await _boot(t);
    await _openMenu(t, 'Mata Pelajaran');
    expect(find.text('Bahasa Inggris'), findsOneWidget);

    await t.tap(find.text('Muatan Lokal').first);
    await t.pumpAndSettle();
    expect(find.text('Bahasa Jawa'), findsOneWidget);
    expect(find.text('Bahasa Indonesia'), findsNothing);

    await t.tap(find.text('+ Tambah Mapel'));
    await t.pumpAndSettle();
    await _enter(t, 'Kode', 'bsun');
    await _enter(t, 'Nama mata pelajaran', 'Bahasa Sunda');
    await _pickChoice(t, 'Umum', 'Muatan Lokal');
    await t.tap(find.text('Kelas 1'));
    await t.tap(find.text('Kelas 2'));
    await t.pump();
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();

    final input = env.academic.createdSubjects.single;
    expect((input.code, input.name, input.type), ('BSUN', 'Bahasa Sunda', SubjectType.muatanLokal));
    expect(input.levels, [3, 4, 5, 6]);
    // Mapel yang sudah dipakai tidak bisa dihapus (tidak ada tombol Hapus untuknya).
    await t.tap(find.text('Semua').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Nonaktifkan').first);
    await t.pumpAndSettle();
    expect(env.academic.subjectToggles, [(10, false)]);
    await _drainToast(t);
    expect(errors, isEmpty);
  });

  testWidgets('components: weight summary, add component, server field error', (t) async {
    final env = await _boot(t);
    await _openMenu(t, 'Komponen Penilaian');
    expect(find.text('Semester Ganjil 2026/2027 (aktif)'), findsOneWidget);
    expect(find.text('Total bobot komponen aktif: 70 dari 100. Umumnya total bobot berjumlah 100 agar proporsional.'), findsOneWidget);

    await t.tap(find.text('+ Tambah Komponen'));
    await t.pumpAndSettle();
    await _enter(t, 'Nama komponen', 'Asesmen Sumatif');
    await _pickChoice(t, 'Tidak (komponen biasa)', 'Ya, sebagai Literasi');
    await _enter(t, 'Bobot (opsional)', '40');
    env.academic.nextError = const ApiException(
      type: ApiErrorType.validation,
      message: 'Periksa kembali.',
      fieldErrors: {'bobot': 'Total bobot komponen aktif mapel ini akan menjadi 110; maksimal 100.'},
    );
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();
    expect(find.textContaining('akan menjadi 110'), findsOneWidget);

    await _enter(t, 'Bobot (opsional)', '30');
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();
    final input = env.academic.createdComponents.single;
    expect((input.periodId, input.subjectId, input.category, input.weight),
        (2, 10, SubjectCategory.literasi, 30.0));
    await _drainToast(t);

    // Periode lain belum punya komponen.
    await _pickChoice(t, 'Semester Ganjil 2026/2027 (aktif)', 'Semester Genap 2025/2026');
    expect(find.text('Belum ada komponen penilaian untuk Semester Genap 2025/2026.'), findsOneWidget);
    expect(errors, isEmpty);
  });

  testWidgets('components: bobot invalid ditolak di frontend sebelum dikirim ke server', (t) async {
    final env = await _boot(t);
    await _openMenu(t, 'Komponen Penilaian');
    await t.tap(find.text('+ Tambah Komponen'));
    await t.pumpAndSettle();
    await _enter(t, 'Nama komponen', 'Portofolio');

    // Bobot negatif / nol ditolak.
    await _enter(t, 'Bobot (opsional)', '0');
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();
    expect(find.text('Bobot harus lebih dari 0.'), findsOneWidget);
    expect(env.academic.createdComponents, isEmpty);

    // Bobot di atas 100 ditolak tanpa memanggil server.
    await _enter(t, 'Bobot (opsional)', '150');
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();
    expect(find.text('Masukkan angka 0–100.'), findsOneWidget);
    expect(env.academic.createdComponents, isEmpty);

    // Perbaiki ke nilai valid lalu simpan.
    await _enter(t, 'Bobot (opsional)', '25');
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();
    final input = env.academic.createdComponents.single;
    expect(input.weight, 25.0);
    await _drainToast(t);
    expect(errors, isEmpty);
  });

  testWidgets('classification: counts, percentages and per-class comparison', (t) async {
    Distribution dist(List<int> n, {String? kelas}) {
      final classified = n.reduce((a, b) => a + b);
      return Distribution(
        total: classified,
        classified: classified,
        incomplete: 0,
        withoutGrades: 0,
        className: kelas,
        categories: [
          for (var i = 0; i < 3; i++)
            CategoryCount(
              classification: Classification.values[i],
              count: n[i],
              percent: n[i] / classified * 100,
            ),
        ],
      );
    }

    final academic = FakeAcademicAdminRepository();
    final period = academic.periods.first;
    academic.summary = ClassificationSummary(
      period: period,
      rule: const ClassificationRule(method: ClassificationMethod.average, mahirMin: 80, cukupMin: 65),
      overall: dist([3, 4, 1]),
      perClass: [dist([1, 2, 1], kelas: '5A'), dist([2, 2, 0], kelas: '5B')],
      comparison: null,
      note: null,
    );
    await _boot(t, academic: academic);
    await _openMenu(t, 'Klasifikasi Siswa');

    expect(find.text('Seluruh sekolah · Semester Ganjil 2026/2027'), findsOneWidget);
    expect(find.text('3 siswa · 37.5%'), findsOneWidget);
    expect(find.text('4 siswa · 50%'), findsOneWidget);
    expect(find.text('Perbandingan antarkelas'), findsOneWidget);
    expect(find.text('Kelas 5A'), findsOneWidget);
    expect(find.text('M 2 (50%) · C 2 (50%) · P 0 (0%)'), findsOneWidget);
    expect(academic.classificationQueries.last, (2, null));

    await _pickChoice(t, 'Semua kelas', 'Kelas 5B');
    expect(academic.classificationQueries.last, (2, '5B'));
    expect(errors, isEmpty);
  });

  testWidgets('class structure: assign a guru to a subject valid for the class level', (t) async {
    final env = await _boot(t);
    await _openMenu(t, 'Struktur Kelas');
    await t.tap(find.text('Kelas 5A'));
    await t.pumpAndSettle();
    expect(find.text('Mapel belum ditetapkan · belum dapat memasukkan nilai'), findsOneWidget);

    await t.tap(find.text('+ Tambah').last);
    await t.pumpAndSettle();
    await _pickChoice(t, 'Pilih guru…', 'Pak Andi');
    await t.tap(find.text('Pilih mata pelajaran…'));
    await t.pumpAndSettle();
    // Mapel nonaktif tidak ditawarkan; IPAS (kelas 3-6) berlaku untuk kelas 5.
    expect(find.text('Bahasa Inggris'), findsNothing);
    await t.tap(find.text('Bahasa Jawa (Muatan Lokal)').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Tambah').last);
    await t.pumpAndSettle();
    expect(env.admin.addedMapel, [('5A', 'g2', 12)]);
    await _drainToast(t);
    expect(errors, isEmpty);
  });

  // ---- Revisi final: Laporan Nilai & Grafik (admin) ----

  /// Periode untuk riwayat pada grafik admin (mimetik respons backend).
  AcademicPeriod histPeriod(int id, String year, int semester, DateTime start) => AcademicPeriod(
        id: id,
        academicYear: year,
        semester: semester,
        semesterLabel: semester == 1 ? 'Ganjil' : 'Genap',
        label: 'Semester ${semester == 1 ? 'Ganjil' : 'Genap'} $year',
        start: start,
        end: start.add(const Duration(days: 160)),
        active: false,
      );

  testWidgets('reports: class charts for the chosen class, no Literasi/Numerasi', (t) async {
    final p1 = histPeriod(1, '2025/2026', 2, DateTime(2026, 1, 5));
    final p2 = histPeriod(2, '2026/2027', 1, DateTime(2026, 7, 13));
    final academic = FakeAcademicAdminRepository();
    academic.classReport = ClassReport(
      period: academic.periods.first,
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
              finalScore: 85,
            ),
          ],
        ),
      ],
      note: null,
    );
    academic.classHistory = ClassHistory(periods: [
      ClassHistoryPeriod(period: p1, average: 80, subjects: const []),
      ClassHistoryPeriod(period: p2, average: 85, subjects: const []),
    ]);
    await _boot(t, academic: academic);
    await _openMenu(t, 'Laporan Nilai & Grafik');

    // Sebelum kelas dipilih: hanya petunjuk, belum ada grafik.
    expect(find.text('Pilih kelas untuk melihat grafik kelas dan daftar siswa.'), findsOneWidget);
    expect(academic.classHistoryCalls, isEmpty);

    await _pickChoice(t, 'Pilih kelas', 'Kelas 5A');
    await t.pumpAndSettle();

    // Grafik kelas admin: rekap + riwayat rata-rata kelas (semua periode, tanpa batasan guru).
    expect(find.text('Nilai akhir per siswa · Semester Ganjil 2026/2027'), findsOneWidget);
    expect(find.text('Perbandingan rata-rata nilai antarmapel'), findsOneWidget);
    expect(find.text('Perkembangan rata-rata nilai kelas'), findsOneWidget);
    expect(academic.classHistoryCalls, ['5A']);

    // §3/§10: grafik khusus Literasi/Numerasi tidak ada di panel admin.
    expect(find.text('Skor Literasi'), findsNothing);
    expect(find.text('Skor Numerasi'), findsNothing);
    expect(find.text('Perkembangan Literasi'), findsNothing);
    expect(find.text('Perkembangan Numerasi'), findsNothing);
    await _drainToast(t);
    expect(errors, isEmpty);
  });

  testWidgets('reports: student dropdown shows full report and development charts', (t) async {
    final p1 = histPeriod(1, '2025/2026', 2, DateTime(2026, 1, 5));
    final p2 = histPeriod(2, '2026/2027', 1, DateTime(2026, 7, 13));
    final academic = FakeAcademicAdminRepository();
    academic.classReport = ClassReport(
      period: academic.periods.first,
      subjects: const [],
      students: const [
        ClassReportStudent(id: 1, name: 'Ahmad Rizky', cells: []),
        ClassReportStudent(id: 2, name: 'Bunga Lestari', cells: []),
      ],
      note: null,
    );
    academic.studentReport = StudentReport(
      studentId: 1,
      name: 'Ahmad Rizky',
      nis: null,
      className: '5A',
      period: p2,
      literasi: null,
      numerasi: null,
      classification: null,
      summary: const ReportSummary(
          subjects: 0, complete: 0, incomplete: 0, notGraded: 0, noComponents: 0, average: null),
      subjects: const [],
      // Admin melihat semua mapel pada semua periode — tidak dibatasi penugasan guru.
      history: [
        ReportHistoryPeriod(
          period: p1,
          classification: null,
          subjects: const [
            (id: 10, name: 'Bahasa Indonesia', status: GradeStatus.lengkap, finalScore: 80),
            (id: 11, name: 'Matematika', status: GradeStatus.lengkap, finalScore: 70),
          ],
        ),
        ReportHistoryPeriod(
          period: p2,
          classification: null,
          subjects: const [
            (id: 10, name: 'Bahasa Indonesia', status: GradeStatus.lengkap, finalScore: 85),
            (id: 11, name: 'Matematika', status: GradeStatus.lengkap, finalScore: 75),
          ],
        ),
      ],
      legacyGrades: 0,
      attendance: AttendanceTally.fromJson(null),
      trends: TrendSet.empty,
      note: null,
    );
    await _boot(t, academic: academic);
    await _openMenu(t, 'Laporan Nilai & Grafik');
    await _pickChoice(t, 'Pilih kelas', 'Kelas 5A');
    await t.pumpAndSettle();

    // Siswa pertama dipilih otomatis; rapor lengkap + grafik perkembangan tampil.
    expect(find.text('Grafik perkembangan siswa'), findsOneWidget);
    expect(find.text('Perkembangan akademik siswa'), findsOneWidget);
    expect(find.text('Nilai seluruh mata pelajaran'), findsOneWidget);
    // Mode default: Semua semester (rata-rata per periode).
    expect(find.text('Semua semester'), findsOneWidget);
    expect(find.text('Per mapel'), findsOneWidget);
    expect(find.text('Perkembangan nilai siswa'), findsOneWidget);
    expect(academic.studentReportCalls.map((c) => c.$2), contains(1));
    // §3: rapor admin tanpa skor Literasi/Numerasi.
    expect(find.text('Skor Literasi'), findsNothing);
    expect(find.text('Skor Numerasi'), findsNothing);

    // Ganti siswa: rapor dimuat ulang untuk siswa terpilih.
    await _pickChoice(t, 'Ahmad Rizky', 'Bunga Lestari');
    expect(academic.studentReportCalls.map((c) => c.$2), contains(2));

    // Mode per mapel: dropdown memuat semua mapel pada riwayat (admin tidak dibatasi).
    // Segmen ada di bawah lipatan layar admin; sidebar juga punya Scrollable sendiri,
    // maka gulir konten utama secara eksplisit (bukan `scrollUntilVisible` default).
    final mainScroll = find.ancestor(
      of: find.text('Grafik perkembangan siswa'),
      matching: find.byType(SingleChildScrollView),
    );
    for (var i = 0; i < 10; i++) {
      if (find.text('Mata pelajaran').evaluate().isNotEmpty) break;
      if (find.text('Per mapel').evaluate().isNotEmpty &&
          ((find.text('Per mapel').evaluate().first.findRenderObject() as RenderBox)
                  .localToGlobal(Offset.zero)
                  .dy) < 1000) {
        await t.tap(find.text('Per mapel'), warnIfMissed: false);
        await t.pumpAndSettle();
        break;
      }
      await t.drag(mainScroll, const Offset(0, -300));
      await t.pumpAndSettle();
    }
    expect(find.text('Mata pelajaran'), findsOneWidget);
    expect(find.text('Matematika'), findsWidgets);
    // Panel per mapel bawaan menampilkan mapel pertama menurut abjad; pilih
    // Matematika lewat dropdown agar panel riwayat penuhnya terlihat.
    await t.tap(find.ancestor(
      of: find.text('Mata pelajaran'),
      matching: find.byType(DropdownButtonFormField<String>),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Matematika').last); // item menu overlay
    await t.pumpAndSettle();
    await t.pumpAndSettle();
    // Konten admin dibangun serentak (eager) — panel sudah ada di pohon walau di
    // bawah lipatan, maka gulir hingga tombol tabelnya benar-benar terlihat.
    final panel = find.ancestor(
      of: find.text('Perkembangan nilai Matematika'),
      matching: find.byType(ChartPanel),
    );
    await t.ensureVisible(find.descendant(of: panel, matching: find.text('Lihat tabel')));
    await t.pumpAndSettle();
    expect(find.text('Perkembangan nilai Matematika'), findsOneWidget);
    // Grafik per mapel admin memuat kedua periode (riwayat penuh).
    await t.tap(find.descendant(of: panel, matching: find.text('Lihat tabel')));
    await t.pumpAndSettle();
    expect(
      find.descendant(of: panel, matching: find.text('Semester Genap 2025/2026')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Semester Ganjil 2026/2027')),
      findsOneWidget,
    );
    await _drainToast(t);
    expect(errors, isEmpty);
  });
}
