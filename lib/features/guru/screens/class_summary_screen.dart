import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatters.dart';
import '../../../core/theme.dart';
import '../../../models/academic_models.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/axis_chart.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../navigation/app_router.dart';
import 'class_statistics_screen.dart';

enum _TrendRange { sevenDays, thirtyDays }

class ClassSummaryScreen extends ConsumerStatefulWidget {
  const ClassSummaryScreen({super.key});

  @override
  ConsumerState<ClassSummaryScreen> createState() => _ClassSummaryScreenState();
}

class _ClassSummaryScreenState extends ConsumerState<ClassSummaryScreen> {
  var _trendRange = _TrendRange.sevenDays;

  @override
  Widget build(BuildContext context) {
    final classCode = ref.watch(selectedClassProvider);
    final classes = ref.watch(myClassesProvider);
    final attendance = ref.watch(attendanceSummaryProvider);
    final classData = ref.watch(currentClassDataProvider);
    final reportAsync = ref.watch(classReportProvider(classCode));
    final period = classData.period;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          children: [
            _SummaryHeader(
              classCode: classCode,
              periodLabel: period?.label ?? 'Periode belum ditetapkan',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(height: 16),
            _ClassFilter(
              classes: classes,
              selectedClass: classCode,
              date: ref.watch(todayProvider),
              onChanged: (value) {
                if (value != null) {
                  ref.read(selectedClassProvider.notifier).select(value);
                }
              },
            ),
            const SizedBox(height: 16),
            _AttendanceSummaryCard(summary: attendance),
            const SizedBox(height: 16),
            reportAsync.when(
              loading: () => const LoadingList(count: 2),
              error: (error, _) => ErrorRetry(
                error: error,
                onRetry: () => ref.invalidate(classReportProvider(classCode)),
              ),
              data: (report) => _AcademicSummaryCard(
                report: report,
                onDetails: () =>
                    pushPage(context, const ClassStatisticsScreen()),
              ),
            ),
            const SizedBox(height: 16),
            _GradeTrendCard(
              grades: classData.grades,
              today: ref.watch(todayProvider),
              range: _trendRange,
              onRangeChanged: (value) => setState(() => _trendRange = value),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryHeader extends StatelessWidget {
  const _SummaryHeader({
    required this.classCode,
    required this.periodLabel,
    required this.onBack,
  });

  final String classCode;
  final String periodLabel;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          tooltip: 'Kembali',
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back_rounded),
          style: IconButton.styleFrom(
            backgroundColor: colors.primarySoft,
            foregroundColor: colors.ink,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ringkasan Kelas', style: context.styleH1Small),
              const SizedBox(height: 3),
              Text(
                'Kelas $classCode · $periodLabel',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.styleCaption.copyWith(color: colors.secondaryInk),
              ),
            ],
          ),
        ),
        Icon(Icons.dashboard_rounded, color: colors.accent, size: 28),
      ],
    );
  }
}

class _ClassFilter extends StatelessWidget {
  const _ClassFilter({
    required this.classes,
    required this.selectedClass,
    required this.date,
    required this.onChanged,
  });

  final List<String> classes;
  final String selectedClass;
  final DateTime date;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: BoxDecoration(
      color: context.colors.su,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: context.colors.si),
    ),
    child: Row(
      children: [
        Icon(Icons.school_rounded, color: context.colors.accent),
        const SizedBox(width: 10),
        Expanded(
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: classes.contains(selectedClass) ? selectedClass : null,
              isExpanded: true,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              items: [
                for (final code in classes)
                  DropdownMenuItem(value: code, child: Text('Kelas $code')),
              ],
              onChanged: classes.length > 1 ? onChanged : null,
            ),
          ),
        ),
        Text(formatDate(date), style: context.styleCaption),
      ],
    ),
  );
}

class _AttendanceSummaryCard extends StatelessWidget {
  const _AttendanceSummaryCard({required this.summary});

  final AttendanceSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [colors.primary, colors.primarySoft]),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.accent.withAlpha(100)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 58,
                height: 58,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: summary.percent / 100,
                      strokeWidth: 7,
                      backgroundColor: colors.si,
                      color: colors.success,
                    ),
                    Text(
                      '${summary.percent}%',
                      style: context.styleBold.copyWith(
                        color: colors.onPrimary,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kehadiran Hari Ini',
                      style: context.styleBold.copyWith(
                        color: colors.onPrimary,
                      ),
                    ),
                    Text(
                      '${summary.present} dari ${summary.total} siswa · '
                      '${summary.unrecorded} belum diabsen',
                      style: context.styleCaption.copyWith(
                        color: colors.onPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _AttendanceMetric(
                label: 'Siswa',
                value: summary.total,
                color: colors.secondaryInk,
                icon: Icons.groups_rounded,
              ),
              _AttendanceMetric(
                label: 'Hadir',
                value: summary.countOf(AttendanceStatus.hadir),
                color: colors.success,
                icon: Icons.check_rounded,
              ),
              _AttendanceMetric(
                label: 'Terlambat',
                value: summary.countOf(AttendanceStatus.terlambat),
                color: colors.amber,
                icon: Icons.schedule_rounded,
              ),
              _AttendanceMetric(
                label: 'Izin',
                value: summary.countOf(AttendanceStatus.izin),
                color: colors.info,
                icon: Icons.mail_outline_rounded,
              ),
              _AttendanceMetric(
                label: 'Sakit',
                value: summary.countOf(AttendanceStatus.sakit),
                color: colors.danger.withAlpha(220),
                icon: Icons.add_rounded,
              ),
              _AttendanceMetric(
                label: 'Alpa',
                value: summary.countOf(AttendanceStatus.alpa),
                color: colors.danger,
                icon: Icons.close_rounded,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AttendanceMetric extends StatelessWidget {
  const _AttendanceMetric({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final int value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: (MediaQuery.sizeOf(context).width - 62) / 3,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      decoration: BoxDecoration(
        color: context.colors.su,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$value', style: context.styleBold.copyWith(color: color)),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.styleCaption.copyWith(fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _AcademicSummaryCard extends StatelessWidget {
  const _AcademicSummaryCard({required this.report, required this.onDetails});

  final ClassReport report;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final scores = [
      for (final student in report.students)
        for (final cell in student.cells)
          if (cell.finalScore != null) cell.finalScore!,
    ];
    final average = scores.isEmpty
        ? null
        : scores.fold(0.0, (sum, value) => sum + value) / scores.length;
    final totalPossible = report.students.length * report.subjects.length;
    final complete = report.subjects.fold(
      0,
      (sum, subject) => sum + subject.complete,
    );
    final completion = totalPossible == 0
        ? null
        : (complete / totalPossible * 100).round();

    return CustomCard(
      dark: true,
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.emoji_events_rounded, color: context.colors.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Prestasi Akademik', style: context.styleH2),
              ),
              TextButton(
                onPressed: onDetails,
                child: const Text('Lihat Detail'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _AcademicMetric(
                  label: 'Rata-rata Nilai',
                  value: average == null ? '—' : formatScore(average),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _AcademicMetric(
                  label: 'Penilaian Lengkap',
                  value: completion == null ? '—' : '$completion%',
                ),
              ),
            ],
          ),
          if (report.period == null || report.subjects.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                report.note ?? 'Data akademik belum tersedia pada periode atau mata pelajaran ini.',
                style: context.styleCaption,
              ),
            ),
        ],
      ),
    );
  }
}

class _AcademicMetric extends StatelessWidget {
  const _AcademicMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: context.colors.su,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: context.colors.si),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.styleCaption),
        const SizedBox(height: 4),
        Text(
          value,
          style: context.styleH2.copyWith(color: context.colors.accent),
        ),
      ],
    ),
  );
}

class _GradeTrendCard extends StatelessWidget {
  const _GradeTrendCard({
    required this.grades,
    required this.today,
    required this.range,
    required this.onRangeChanged,
  });

  final List<GradeEntry> grades;
  final DateTime today;
  final _TrendRange range;
  final ValueChanged<_TrendRange> onRangeChanged;

  @override
  Widget build(BuildContext context) {
    final days = range == _TrendRange.sevenDays ? 7 : 30;
    final start = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(Duration(days: days - 1));
    final grouped = <DateTime, List<int>>{};
    for (final grade in grades) {
      if (grade.date.isBefore(start) ||
          grade.date.isAfter(
            DateTime(today.year, today.month, today.day, 23, 59, 59),
          )) {
        continue;
      }
      final day = DateTime(grade.date.year, grade.date.month, grade.date.day);
      grouped.putIfAbsent(day, () => []).add(grade.value);
    }
    final points = [
      for (final entry
          in grouped.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
        ChartPoint(
          label: formatDate(entry.key),
          detail: formatDate(entry.key),
          value:
              entry.value.fold(0, (sum, value) => sum + value) /
              entry.value.length,
          count: entry.value.length,
          date: entry.key,
        ),
    ];

    return CustomCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: CustomButton(
                  label: '7 Hari',
                  compact: true,
                  expanded: true,
                  variant: range == _TrendRange.sevenDays
                      ? ButtonVariant.primary
                      : ButtonVariant.outline,
                  onPressed: () => onRangeChanged(_TrendRange.sevenDays),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CustomButton(
                  label: '30 Hari',
                  compact: true,
                  expanded: true,
                  variant: range == _TrendRange.thirtyDays
                      ? ButtonVariant.primary
                      : ButtonVariant.outline,
                  onPressed: () => onRangeChanged(_TrendRange.thirtyDays),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ChartPanel(
            title: 'Tren Nilai Kelas',
            description:
                'Rata-rata nilai yang tercatat pada $days hari terakhir.',
            points: points,
            xTitle: 'Tanggal',
            yTitle: 'Nilai rata-rata',
            countLabel: 'nilai',
            tone: ChartTone.subject,
            emptyMessage:
                'Belum ada nilai yang tercatat pada rentang $days hari terakhir.',
            card: false,
          ),
        ],
      ),
    );
  }
}
