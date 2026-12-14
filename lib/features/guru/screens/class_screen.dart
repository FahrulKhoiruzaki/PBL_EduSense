import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../navigation/app_router.dart';
import '../widgets/period_selector.dart';
import '../../../core/theme.dart';
import '../../../models/academic_models.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/axis_chart.dart';
import '../../../widgets/classification_chart.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_card.dart';
import 'attendance_screen.dart';
import 'class_summary_screen.dart';
import 'class_statistics_screen.dart';
import 'class_report_screen.dart';
import 'grades_screen.dart';
import 'history_screen.dart';
import 'need_attention_screen.dart';
import 'students_screen.dart';

class ClassScreen extends ConsumerWidget {
  const ClassScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(attendanceSummaryProvider);
    final isWali = ref.watch(isWaliProvider);
    final menu = isWali
        ? <(String, String, IconData, Widget)>[
            (
              'Nilai',
              'Nilai mapel yang Anda ampu',
              Icons.auto_graph_rounded,
              const GradesScreen(),
            ),
            (
              'Rekap Semua Mapel',
              'Nilai mapel yang dapat Anda akses',
              Icons.table_chart_rounded,
              const ClassReportScreen(),
            ),
            (
              'Statistik Kelas',
              '${summary.percent}% kehadiran',
              Icons.insights_rounded,
              const StatsScreen(),
            ),
            (
              'Now Brief',
              'Kondisi kelas saat ini',
              Icons.dashboard_rounded,
              const NowBriefScreen(),
            ),
            (
              'Siswa',
              '${summary.total} siswa',
              Icons.groups_rounded,
              const StudentsScreen(),
            ),
          ]
        : <(String, String, IconData, Widget)>[
            (
              'Nilai',
              'Kelola nilai mata pelajaran yang Anda ampu',
              Icons.auto_graph_rounded,
              const GradesScreen(),
            ),
            (
              'Statistik Pembelajaran',
              'Akademik, ketuntasan, dan evaluasi pembelajaran',
              Icons.insights_rounded,
              const ClassStatisticsScreen(),
            ),
            (
              'Ringkasan Kelas',
              'Kondisi kelas terkini',
              Icons.dashboard_rounded,
              const ClassSummaryScreen(),
            ),
            (
              'Daftar Siswa',
              '${summary.total} siswa',
              Icons.groups_rounded,
              const StudentsScreen(),
            ),
          ];

    return ScreenScaffold(
      children: [
        Text('Kelas', style: context.styleH1),
        const SizedBox(height: 12),
        const ClassPill(),
        TwoColumnGrid(
          children: [
            for (final (title, subtitle, icon, page) in menu)
              CustomCard(
                margin: EdgeInsets.zero,
                onTap: () => pushPage(context, page),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (context.colors.primary ==
                        AppColors.guruMapelDark.primary) ...[
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: context.colors.primarySoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          icon,
                          color: context.colors.accent,
                          size: 21,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(title, style: context.styleBold),
                      const SizedBox(height: 4),
                      Text(subtitle, style: context.styleCaption),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          color: context.colors.st,
                          size: 18,
                        ),
                      ),
                    ] else ...[
                      Text(title, style: context.styleH2),
                      const SizedBox(height: 6),
                      Text(subtitle, style: context.styleCaption),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isWali = ref.watch(isWaliProvider);
    final cls = ref.watch(selectedClassProvider);
    if (!isWali) {
      return ScreenScaffold(
        title: 'Statistik Pembelajaran',
        children: [
          ref
              .watch(classReportProvider(cls))
              .when(
                loading: () => const LoadingList(count: 3),
                error: (e, _) => ErrorRetry(
                  error: e,
                  onRetry: () => ref.invalidate(classReportProvider(cls)),
                ),
                data: (report) =>
                    _TeacherLearningStats(report: report, classCode: cls),
              ),
        ],
      );
    }

    final summary = ref.watch(attendanceSummaryProvider);
    final data = ref.watch(currentClassDataProvider);
    final classification = ref.watch(classClassificationProvider(cls));

    return ScreenScaffold(
      title: 'Statistik Kelas',
      children: [
        const PeriodSelector(),
        TwoColumnGrid(
          children: [
            StatCard(label: 'Total siswa', value: '${summary.total}'),
            StatCard(label: 'Kehadiran', value: '${summary.percent}%'),
          ],
        ),
        const SizedBox(height: 12),
        CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Kick('Klasifikasi'),
              classification.when(
                loading: () => const LoadingList(count: 1, height: 96),
                error: (e, _) => ErrorRetry(
                  error: e,
                  onRetry: () =>
                      ref.invalidate(classClassificationProvider(cls)),
                ),
                data: (s) => ClassificationSummaryView(s),
              ),
            ],
          ),
        ),
        ...classTrendCharts(data),
        Text(
          'Klasifikasi adalah alat bantu, bukan penilaian akhir.',
          style: context.styleCaption,
        ),
      ],
    );
  }
}

class _TeacherLearningStats extends StatelessWidget {
  const _TeacherLearningStats({required this.report, required this.classCode});

  final ClassReport report;
  final String classCode;

  @override
  Widget build(BuildContext context) {
    if (report.period == null) {
      return EmptyState(
        report.note ?? 'Periode akademik aktif belum ditetapkan admin.',
      );
    }
    if (report.subjects.isEmpty) {
      return EmptyState(
        'Belum ada mata pelajaran yang ditugaskan di kelas $classCode.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Periode ${report.period!.label}', style: context.styleMuted),
        const SizedBox(height: 12),
        TwoColumnGrid(
          children: [
            StatCard(label: 'Siswa', value: '${report.students.length}'),
            StatCard(
              label: 'Mata pelajaran',
              value: '${report.subjects.length}',
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final subject in report.subjects)
          CustomCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subject.name, style: context.styleBold),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('Rata-rata nilai akhir', style: context.styleCaption),
                    const Spacer(),
                    Text(
                      subject.average == null
                          ? 'Belum ada nilai'
                          : formatScore(subject.average),
                      style: context.styleBold.copyWith(
                        color: context.colors.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${subject.complete} lengkap · ${subject.incomplete} belum lengkap · '
                  '${subject.notGraded} belum dinilai',
                  style: context.styleCaption,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class NowBriefScreen extends ConsumerWidget {
  const NowBriefScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(attendanceSummaryProvider);
    final distribution = ref.watch(distributionProvider);
    final declining = ref.watch(decliningCountProvider);
    final activities = ref.watch(activitiesProvider);

    final cards = <(String, String, String, Widget)>[
      (
        'Kondisi kehadiran',
        'Kehadiran hari ini ${summary.percent}%',
        '${summary.absent} siswa belum hadir',
        const AttendanceClassScreen(),
      ),
      (
        'Kehadiran kelas',
        '${summary.percent}% kehadiran',
        '${summary.absent} siswa belum hadir',
        const AttendanceClassScreen(),
      ),
      (
        'Perlu perhatian',
        '$declining siswa mengalami penurunan nilai',
        '${distribution.countOf(Classification.perlu)} siswa perlu pendampingan',
        const NeedAttentionScreen(initialTab: 2),
      ),
      (
        'Perubahan terbaru',
        activities.isNotEmpty
            ? activities[0].title
            : 'Belum ada aktivitas terbaru.',
        activities.length > 1 ? activities[1].title : '',
        const HistoryScreen(),
      ),
    ];

    return ScreenScaffold(
      title: ref.watch(isWaliProvider) ? 'Now Brief' : 'Ringkasan Kelas',
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            'Kondisi kelas saat ini (data terbaru dari server)',
            style: context.styleMuted,
          ),
        ),
        for (final (kick, headline, detail, page) in cards)
          CustomCard(
            onTap: () => pushPage(context, page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Kick(kick),
                Text(headline, style: context.styleBold),
                Text(detail, style: context.styleMuted),
              ],
            ),
          ),
      ],
    );
  }
}

/// Grafik tren kelas (persen hadir per minggu) pada periode yang dipilih. Minggu tanpa data
/// tidak digambar. Grafik khusus Literasi/Numerasi tidak ditampilkan lagi (revisi final):
/// analisis nilai memakai grafik akademik per mapel di Rekap Semua Mapel.
List<Widget> classTrendCharts(ClassData data, {bool includeCategories = true}) {
  final period = data.period?.label ?? 'semua data (periode belum ditetapkan)';
  return [
    ChartPanel(
      title: 'Kehadiran mingguan kelas',
      description:
          'Persentase catatan Hadir dan Terlambat dari seluruh catatan absensi per '
          'minggu pada $period. Sumbu Y = persentase (%).',
      points: weeklyChartPoints(data.trendPoints.attendance),
      xTitle: 'Minggu (tanggal awal)',
      yTitle: 'Kehadiran (%)',
      unit: '%',
      countLabel: 'catatan absensi',
      tone: ChartTone.attendance,
      emptyMessage: 'Belum ada catatan absensi pada periode ini.',
    ),
  ];
}
