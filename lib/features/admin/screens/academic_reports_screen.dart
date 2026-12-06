import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../../models/academic_models.dart';
import '../../../widgets/academic_charts.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_card.dart';
import '../../../widgets/report_sections.dart';
import '../providers/academic_providers.dart';
import '../providers/admin_data_provider.dart';
import '../widgets/admin_common.dart';
import '../widgets/cms_common.dart';
import 'grade_components_screen.dart';

/// Laporan nilai & grafik akademik admin (revisi final). Admin memilih kelas (dan opsional
/// siswa) sesuai kelas yang terdaftar di dataset admin — backend tetap membatasi lewat
/// otorisasi admin. Grafik kelas = rekap periode terpilih + riwayat rata-rata kelas; grafik
/// siswa = rapor lengkap semua mapel + perkembangan akademik (semua semester / per mapel).
class AcademicReportsScreen extends ConsumerWidget {
  const AcademicReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final periodId = ref.watch(effectivePeriodIdProvider);
    final classCode = ref.watch(reportClassFilterProvider);
    final studentId = ref.watch(reportStudentFilterProvider);
    final dataset = ref.watch(adminDataProvider).value;
    final classCodes = dataset?.classes.keys.toList() ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PageHeader(title: 'Laporan Nilai & Grafik'),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(
            'Grafik rata-rata nilai kelas dan perkembangan akademik siswa. Siswa tanpa nilai '
            'lengkap tidak dihitung (null ≠ 0) dan periode tanpa nilai tidak digambar sebagai '
            'nol. Grafik khusus Literasi/Numerasi tidak ditampilkan di panel admin.',
            style: context.styleSoft,
          ),
        ),
        if (dataset == null)
          const CmsEmpty('Data kelas belum tersedia.')
        else
          AsyncBody<List<AdminPeriod>>(
            value: ref.watch(adminPeriodsProvider),
            onRetry: () => ref.invalidate(adminPeriodsProvider),
            builder: (periods) {
              if (periods.isEmpty || periodId == null) {
                return const CmsEmpty(
                  'Belum ada periode akademik. Buat periode di menu Periode Akademik terlebih dahulu.',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    children: [
                      AcademicPeriodPicker(periods: periods, selected: periodId),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: SizedBox(
                          width: 200,
                          child: AdminDropdown<String>(
                            semanticLabel: 'Kelas',
                            value: classCode ?? '',
                            items: [
                              '',
                              ...classCodes,
                              if (classCode != null && !classCodes.contains(classCode)) classCode,
                            ],
                            itemLabel: (c) => c.isEmpty ? 'Pilih kelas' : 'Kelas $c',
                            onChanged: (c) {
                              ref.read(reportClassFilterProvider.notifier).set(c.isEmpty ? null : c);
                              ref.read(reportStudentFilterProvider.notifier).set(null);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (classCode == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('Pilih kelas untuk melihat grafik kelas dan daftar siswa.',
                          style: TextStyle(fontSize: 14)),
                    )
                  else ...[
                    _ClassSection(classCode: classCode, periodId: periodId),
                    _StudentSection(classCode: classCode, studentId: studentId),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }
}

/// Grafik kelas admin: rekap periode terpilih + riwayat rata-rata kelas per periode.
class _ClassSection extends ConsumerWidget {
  const _ClassSection({required this.classCode, required this.periodId});

  final String classCode;
  final int periodId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncBody<ClassReport>(
      value: ref.watch(adminClassReportProvider(classCode)),
      onRetry: () => ref.invalidate(adminClassReportProvider(classCode)),
      builder: (report) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (report.period == null)
            CmsEmpty(report.note ?? 'Periode akademik aktif belum ditetapkan admin.')
          else ...[
            _ClassReportTable(report: report),
            subjectComparisonPanel(report),
          ],
          const SizedBox(height: 8),
          AsyncBody<ClassHistory>(
            value: ref.watch(adminClassHistoryProvider(classCode)),
            onRetry: () => ref.invalidate(adminClassHistoryProvider(classCode)),
            builder: classHistoryPanel,
          ),
        ],
      ),
    );
  }
}

/// Tabel ringkas nilai akhir per mapel (kolom) x siswa (baris) pada periode terpilih.
class _ClassReportTable extends StatelessWidget {
  const _ClassReportTable({required this.report});

  final ClassReport report;

  @override
  Widget build(BuildContext context) {
    final r = report;
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Kick('Nilai akhir per siswa · ${r.period!.label}'),
          const SizedBox(height: 12),
          if (r.subjects.isEmpty)
            Text('Belum ada mata pelajaran yang berlaku.', style: context.styleCaption)
          else if (r.students.isEmpty)
            Text('Belum ada siswa di kelas ini.', style: context.styleCaption)
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 16,
                columns: [
                  const DataColumn(label: Text('Siswa')),
                  for (final s in r.subjects)
                    DataColumn(label: Text(s.code), tooltip: s.name),
                ],
                rows: [
                  for (final st in r.students)
                    DataRow(cells: [
                      DataCell(Text(st.name)),
                      for (final cell in st.cells)
                        DataCell(
                          Text(
                            cell.finalScore == null
                                ? cell.status.short
                                : formatScore(cell.finalScore),
                            style: cell.finalScore == null
                                ? context.styleMuted
                                : context.styleBold,
                          ),
                        ),
                    ]),
                ],
              ),
            ),
          Text(gradeStatusLegend, style: context.styleCaption),
        ],
      ),
    );
  }
}

/// Dropdown siswa + grafik perkembangan akademik siswa terpilih (semua mapel, semua periode).
/// Daftar siswa memakai rekap kelas (id numerik `siswa_id` dari backend), bukan dataset akun.
class _StudentSection extends ConsumerWidget {
  const _StudentSection({required this.classCode, required this.studentId});

  final String classCode;
  final int? studentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncBody<ClassReport>(
      value: ref.watch(adminClassReportProvider(classCode)),
      onRetry: () => ref.invalidate(adminClassReportProvider(classCode)),
      builder: (report) {
        final students = report.students;
        // Siswa terpilih harus ada di kelas ini; bila tidak, kembali ke siswa pertama.
        final effective = students.any((s) => s.id == studentId) ? studentId : null;
        final selected = effective ?? (students.isEmpty ? null : students.first.id);
        return CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Kick('Grafik perkembangan siswa'),
              Text(
                'Pilih siswa untuk melihat rapor lengkap (semua mapel) dan grafik perkembangan '
                'akademiknya. Riwayat tidak dibatasi penugasan guru — admin melihat semua periode '
                'yang tersimpan.',
                style: context.styleCaption,
              ),
              const SizedBox(height: 8),
              if (students.isEmpty)
                Text('Belum ada siswa di kelas $classCode.', style: context.styleCaption)
              else ...[
                SizedBox(
                  width: 360,
                  child: AdminDropdown<int>(
                    semanticLabel: 'Siswa',
                    value: selected!,
                    items: [for (final s in students) s.id],
                    itemLabel: (id) => students.firstWhere((s) => s.id == id).name,
                    onChanged: (id) => ref.read(reportStudentFilterProvider.notifier).set(id),
                  ),
                ),
                const SizedBox(height: 12),
                AsyncBody<StudentReport>(
                  value: ref.watch(adminStudentReportProvider((classCode, selected))),
                  onRetry: () =>
                      ref.invalidate(adminStudentReportProvider((classCode, selected))),
                  builder: (report) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StudentReportView(
                        report: report,
                        subjectsTitle: 'Nilai seluruh mata pelajaran',
                        noSubjectsMessage:
                            'Belum ada mata pelajaran yang berlaku pada periode ini.',
                        // Grafik khusus Literasi/Numerasi tidak ditampilkan di panel admin
                        // (revisi final §3).
                        showCategoryScores: false,
                      ),
                      StudentDevelopmentSection(report: report),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
