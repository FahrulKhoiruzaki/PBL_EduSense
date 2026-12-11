import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../../models/academic_models.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/avatar.dart';
import '../../../widgets/axis_chart.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../navigation/app_router.dart';
import 'student_detail_screen.dart';
import 'students_screen.dart';

enum _LearningTab { akademik, ketuntasan, evaluasi }

class ClassStatisticsScreen extends ConsumerStatefulWidget {
  const ClassStatisticsScreen({super.key});

  @override
  ConsumerState<ClassStatisticsScreen> createState() =>
      _ClassStatisticsScreenState();
}

class _ClassStatisticsScreenState extends ConsumerState<ClassStatisticsScreen> {
  var _tab = _LearningTab.akademik;
  int? _subjectId;

  @override
  Widget build(BuildContext context) {
    final classCode = ref.watch(selectedClassProvider);
    final classes = ref.watch(myClassesProvider);
    final reportAsync = ref.watch(classReportProvider(classCode));
    final periodsAsync = ref.watch(periodsProvider);
    final selectedPeriod = ref.watch(selectedPeriodProvider);
    final period = ref.watch(currentClassDataProvider).period;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          children: [
            _LearningHeader(
              classCode: classCode,
              periodLabel: period?.label ?? 'Periode belum ditetapkan',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(height: 16),
            _LearningTabs(
              selected: _tab,
              onSelected: (value) => setState(() => _tab = value),
            ),
            const SizedBox(height: 12),
            reportAsync.when(
              loading: () => const LoadingList(count: 2),
              error: (error, _) => ErrorRetry(
                error: error,
                onRetry: () => ref.invalidate(classReportProvider(classCode)),
              ),
              data: (report) {
                final subject = _selectedSubject(report);
                final subjectId = subject?.id;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LearningFilters(
                      classes: classes,
                      selectedClass: classCode,
                      subjects: report.subjects,
                      selectedSubjectId: subjectId,
                      periodsAsync: periodsAsync,
                      selectedPeriodId: selectedPeriod,
                      onClassChanged: (value) {
                        if (value != null) {
                          ref
                              .read(selectedClassProvider.notifier)
                              .select(value);
                          setState(() => _subjectId = null);
                        }
                      },
                      onSubjectChanged: (value) =>
                          setState(() => _subjectId = value),
                      onPeriodChanged: (value) => ref
                          .read(selectedPeriodProvider.notifier)
                          .select(value),
                    ),
                    const SizedBox(height: 16),
                    if (subject == null)
                      const EmptyState(
                        'Belum ada mata pelajaran yang ditugaskan di kelas ini.',
                      )
                    else
                      ref
                          .watch(subjectRecapProvider((classCode, subject.id)))
                          .when(
                            loading: () => const LoadingList(count: 3),
                            error: (error, _) => ErrorRetry(
                              error: error,
                              onRetry: () => ref.invalidate(
                                subjectRecapProvider((classCode, subject.id)),
                              ),
                            ),
                            data: (recap) => switch (_tab) {
                              _LearningTab.akademik => _AcademicLearning(
                                recap: recap,
                                subject: subject,
                              ),
                              _LearningTab.ketuntasan => _CompletionLearning(
                                recap: recap,
                              ),
                              _LearningTab.evaluasi => _EvaluationLearning(
                                recap: recap,
                                students: ref.watch(studentsProvider),
                              ),
                            },
                          ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  ClassReportSubject? _selectedSubject(ClassReport report) {
    if (report.subjects.isEmpty) return null;
    for (final subject in report.subjects) {
      if (subject.id == _subjectId) return subject;
    }
    return report.subjects.first;
  }
}

class _LearningHeader extends StatelessWidget {
  const _LearningHeader({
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
              Text('Statistik Pembelajaran', style: context.styleH1Small),
              const SizedBox(height: 3),
              Text(
                'Kelas $classCode · $periodLabel',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.styleCaption.copyWith(color: colors.lavender),
              ),
            ],
          ),
        ),
        Icon(Icons.school_rounded, color: colors.accent, size: 28),
      ],
    );
  }
}

class _LearningTabs extends StatelessWidget {
  const _LearningTabs({required this.selected, required this.onSelected});

  final _LearningTab selected;
  final ValueChanged<_LearningTab> onSelected;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final tab in _LearningTab.values)
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              right: tab == _LearningTab.evaluasi ? 0 : 8,
            ),
            child: CustomButton(
              label: switch (tab) {
                _LearningTab.akademik => 'Akademik',
                _LearningTab.ketuntasan => 'Ketuntasan',
                _LearningTab.evaluasi => 'Evaluasi',
              },
              icon: switch (tab) {
                _LearningTab.akademik => Icons.school_rounded,
                _LearningTab.ketuntasan => Icons.check_circle_rounded,
                _LearningTab.evaluasi => Icons.insights_rounded,
              },
              compact: true,
              expanded: true,
              variant: selected == tab
                  ? ButtonVariant.primary
                  : ButtonVariant.outline,
              onPressed: () => onSelected(tab),
            ),
          ),
        ),
    ],
  );
}

class _LearningFilters extends StatelessWidget {
  const _LearningFilters({
    required this.classes,
    required this.selectedClass,
    required this.subjects,
    required this.selectedSubjectId,
    required this.periodsAsync,
    required this.selectedPeriodId,
    required this.onClassChanged,
    required this.onSubjectChanged,
    required this.onPeriodChanged,
  });

  final List<String> classes;
  final String selectedClass;
  final List<ClassReportSubject> subjects;
  final int? selectedSubjectId;
  final AsyncValue<List<AcademicPeriod>> periodsAsync;
  final int? selectedPeriodId;
  final ValueChanged<String?> onClassChanged;
  final ValueChanged<int?> onSubjectChanged;
  final ValueChanged<int?> onPeriodChanged;

  @override
  Widget build(BuildContext context) => CustomCard(
    dark: true,
    margin: EdgeInsets.zero,
    child: Column(
      children: [
        _FilterField(
          label: 'Mata Pelajaran',
          icon: Icons.menu_book_rounded,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: selectedSubjectId,
              isExpanded: true,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              items: [
                for (final subject in subjects)
                  DropdownMenuItem(
                    value: subject.id,
                    child: Text(
                      subject.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: subjects.length > 1 ? onSubjectChanged : null,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _FilterField(
                label: 'Kelas',
                icon: Icons.school_rounded,
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: classes.contains(selectedClass)
                        ? selectedClass
                        : null,
                    isExpanded: true,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    items: [
                      for (final code in classes)
                        DropdownMenuItem(value: code, child: Text(code)),
                    ],
                    onChanged: classes.length > 1 ? onClassChanged : null,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _FilterField(
                label: 'Periode',
                icon: Icons.calendar_month_rounded,
                child: periodsAsync.when(
                  loading: () => const Text('Memuat...'),
                  error: (_, _) => const Text('Tidak tersedia'),
                  data: (periods) => DropdownButtonHideUnderline(
                    child: DropdownButton<int?>(
                      value: selectedPeriodId,
                      isExpanded: true,
                      icon: const Icon(Icons.keyboard_arrow_down_rounded),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('Periode Aktif'),
                        ),
                        for (final period in periods)
                          DropdownMenuItem<int?>(
                            value: period.id,
                            child: Text(
                              period.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: onPeriodChanged,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _FilterField extends StatelessWidget {
  const _FilterField({
    required this.label,
    required this.icon,
    required this.child,
  });

  final String label;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
    decoration: BoxDecoration(
      color: context.colors.su,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: context.colors.si),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: context.colors.accent),
            const SizedBox(width: 5),
            Text(label, style: context.styleCaption),
          ],
        ),
        child,
      ],
    ),
  );
}

class _AcademicLearning extends StatelessWidget {
  const _AcademicLearning({required this.recap, required this.subject});

  final SubjectRecap recap;
  final ClassReportSubject subject;

  @override
  Widget build(BuildContext context) {
    final scores = [
      for (final row in recap.rows)
        if (row.finalScore != null) row.finalScore!,
    ];
    final average = scores.isEmpty
        ? null
        : scores.fold(0.0, (sum, value) => sum + value) / scores.length;
    final ranked = [
      for (final row in recap.rows)
        if (row.finalScore != null) (row: row, score: row.finalScore!),
    ]..sort((a, b) => b.score.compareTo(a.score));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _AcademicSummary(
          average: average,
          highest: scores.isEmpty
              ? null
              : scores.reduce((a, b) => a > b ? a : b),
          lowest: scores.isEmpty
              ? null
              : scores.reduce((a, b) => a < b ? a : b),
          complete: subject.complete,
          total: recap.rows.length,
        ),
        const SizedBox(height: 16),
        _ScoreDistribution(scores: scores),
        const SizedBox(height: 16),
        _SubjectProgressChart(recap: recap),
        const SizedBox(height: 16),
        _LearningInsight(
          average: average,
          progress: recap.progress,
          incomplete: subject.incomplete + subject.notGraded,
        ),
        const SizedBox(height: 16),
        _TopLearners(rows: ranked.take(3).toList()),
      ],
    );
  }
}

class _AcademicSummary extends StatelessWidget {
  const _AcademicSummary({
    required this.average,
    required this.highest,
    required this.lowest,
    required this.complete,
    required this.total,
  });

  final double? average;
  final double? highest;
  final double? lowest;
  final int complete;
  final int total;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [colors.primary, colors.primarySoft]),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.accent.withAlpha(120)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            height: 92,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: average == null ? 0 : average!.clamp(0, 100) / 100,
                  strokeWidth: 10,
                  backgroundColor: colors.si,
                  color: colors.accent,
                ),
                Text(
                  average == null ? '—' : formatScore(average),
                  style: context.styleH2.copyWith(color: colors.onPrimary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rata-rata Nilai Kelas',
                  style: context.styleBold.copyWith(color: colors.onPrimary),
                ),
                const SizedBox(height: 8),
                _SummaryValue(
                  label: 'Tertinggi',
                  value: highest == null ? '—' : formatScore(highest),
                ),
                _SummaryValue(
                  label: 'Terendah',
                  value: lowest == null ? '—' : formatScore(lowest),
                ),
                Text(
                  '$complete dari $total nilai akhir lengkap',
                  style: context.styleCaption.copyWith(color: colors.onPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: context.styleCaption.copyWith(
              color: context.colors.onPrimary,
            ),
          ),
        ),
        Text(
          value,
          style: context.styleBold.copyWith(color: context.colors.onPrimary),
        ),
      ],
    ),
  );
}

class _ScoreDistribution extends StatelessWidget {
  const _ScoreDistribution({required this.scores});

  final List<double> scores;

  @override
  Widget build(BuildContext context) {
    final ranges = [
      ('A (90–100)', (double value) => value >= 90),
      ('B (80–89)', (double value) => value >= 80 && value < 90),
      ('C (70–79)', (double value) => value >= 70 && value < 80),
      ('D (< 70)', (double value) => value < 70),
    ];
    final colors = context.colors;
    final palette = [colors.success, colors.info, colors.amber, colors.danger];
    return CustomCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.donut_large_rounded, color: colors.accent),
              const SizedBox(width: 8),
              Text('Distribusi Nilai', style: context.styleH2),
            ],
          ),
          const SizedBox(height: 12),
          if (scores.isEmpty)
            const EmptyState('Belum ada nilai akhir untuk didistribusikan.')
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ScoreDonut(
                  counts: [
                    for (final range in ranges) scores.where(range.$2).length,
                  ],
                  colors: palette,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    children: [
                      for (var i = 0; i < ranges.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: palette[i],
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  ranges[i].$1,
                                  style: context.styleBody,
                                ),
                              ),
                              Text(
                                '${scores.where(ranges[i].$2).length} · '
                                '${(scores.where(ranges[i].$2).length / scores.length * 100).round()}%',
                                style: context.styleBold,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ScoreDonut extends StatelessWidget {
  const _ScoreDonut({required this.counts, required this.colors});

  final List<int> counts;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 106,
    height: 106,
    child: CustomPaint(
      painter: _ScoreDonutPainter(
        counts: counts,
        colors: colors,
        background: context.colors.si,
      ),
      child: Center(
        child: Text(
          '${counts.fold(0, (sum, count) => sum + count)}',
          style: context.styleH2,
        ),
      ),
    ),
  );
}

class _ScoreDonutPainter extends CustomPainter {
  const _ScoreDonutPainter({
    required this.counts,
    required this.colors,
    required this.background,
  });

  final List<int> counts;
  final List<Color> colors;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final total = counts.fold(0, (sum, count) => sum + count);
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius - 7);
    final backgroundPaint = Paint()
      ..color = background
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14;
    canvas.drawArc(rect, 0, math.pi * 2, false, backgroundPaint);
    if (total == 0) return;

    var start = -math.pi / 2;
    for (var i = 0; i < counts.length; i++) {
      final sweep = math.pi * 2 * counts[i] / total;
      if (sweep > 0) {
        canvas.drawArc(
          rect,
          start,
          sweep,
          false,
          Paint()
            ..color = colors[i]
            ..style = PaintingStyle.stroke
            ..strokeWidth = 14
            ..strokeCap = StrokeCap.butt,
        );
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _ScoreDonutPainter oldDelegate) =>
      oldDelegate.counts != counts ||
      oldDelegate.colors != colors ||
      oldDelegate.background != background;
}

class _SubjectProgressChart extends StatelessWidget {
  const _SubjectProgressChart({required this.recap});

  final SubjectRecap recap;

  @override
  Widget build(BuildContext context) => ChartPanel(
    title: 'Perkembangan Nilai',
    description:
        'Rata-rata nilai akhir ${recap.subjectName} pada periode yang memiliki data.',
    points: [
      for (final item in recap.progress)
        if (item.average != null)
          ChartPoint(
            label: item.period.semesterLabel,
            detail: item.period.label,
            value: item.average!,
            date: item.period.start,
            count: item.complete,
          ),
    ],
    xTitle: 'Periode',
    yTitle: 'Nilai rata-rata',
    countLabel: 'nilai lengkap',
    tone: ChartTone.subject,
    emptyMessage:
        'Belum ada perkembangan nilai antarperiode untuk mata pelajaran ini.',
  );
}

class _LearningInsight extends StatelessWidget {
  const _LearningInsight({
    required this.average,
    required this.progress,
    required this.incomplete,
  });

  final double? average;
  final List<SubjectProgress> progress;
  final int incomplete;

  @override
  Widget build(BuildContext context) {
    final available = [
      for (final item in progress)
        if (item.average != null) item.average!,
    ];
    final change = available.length < 2
        ? null
        : available.last - available[available.length - 2];
    final insights = <String>[
      if (change != null)
        change > 0
            ? 'Rata-rata nilai meningkat ${formatScore(change)} poin dari periode sebelumnya.'
            : change < 0
            ? 'Rata-rata nilai menurun ${formatScore(change.abs())} poin dari periode sebelumnya.'
            : 'Rata-rata nilai tidak berubah dari periode sebelumnya.',
      if (incomplete > 0)
        '$incomplete siswa belum memiliki nilai akhir lengkap.',
      if (average != null && average! < 70)
        'Rata-rata kelas berada di bawah 70 dan perlu perhatian.',
    ];

    return CustomCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lightbulb_rounded, color: context.colors.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Insight Pembelajaran',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.styleH2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (insights.isEmpty)
            const EmptyState(
              'Data belum cukup untuk menghasilkan insight pembelajaran.',
            )
          else
            for (final insight in insights)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      color: context.colors.accent,
                      size: 19,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(insight, style: context.styleBody)),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _TopLearners extends StatelessWidget {
  const _TopLearners({required this.rows});

  final List<({RecapRow row, double score})> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return const EmptyState('Belum ada siswa dengan nilai akhir.');
    }
    return CustomCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.emoji_events_rounded, color: context.colors.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Siswa Performa Terbaik', style: context.styleH2),
              ),
              TextButton(
                onPressed: () => pushPage(context, const StudentsScreen()),
                child: const Text('Lihat Semua'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < rows.length; i++)
            InkWell(
              onTap: () => _openStudent(context, rows[i].row.studentId),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: context.colors.primarySoft,
                      child: Text('${i + 1}', style: context.styleBold),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(rows[i].row.name, style: context.styleBold),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatScore(rows[i].score),
                          style: context.styleH2.copyWith(
                            color: context.colors.accent,
                          ),
                        ),
                        Text('Nilai akhir', style: context.styleCaption),
                      ],
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, color: context.colors.st),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _openStudent(BuildContext context, int studentId) {
    final students = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(studentsProvider);
    final index = students.indexWhere((student) => student.id == studentId);
    if (index >= 0) {
      pushPage(context, StudentDetailScreen(studentIndex: index));
    }
  }
}

class _CompletionLearning extends StatelessWidget {
  const _CompletionLearning({required this.recap});

  final SubjectRecap recap;

  @override
  Widget build(BuildContext context) {
    if (recap.rows.isEmpty) {
      return const EmptyState('Belum ada data siswa pada mata pelajaran ini.');
    }
    final complete = recap.rows
        .where((row) => row.status == GradeStatus.lengkap)
        .length;
    final incomplete = recap.rows.length - complete;
    final percent = recap.rows.isEmpty
        ? null
        : (complete / recap.rows.length * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CompletionSummary(
          complete: complete,
          incomplete: incomplete,
          percent: percent,
        ),
        const SizedBox(height: 16),
        ChartPanel(
          title: 'Perbandingan Kelengkapan Nilai',
          description:
              'Status kelengkapan penilaian yang tersedia dari backend.',
          points: [
            ChartPoint(
              label: 'Lengkap',
              detail: 'Nilai akhir lengkap',
              value: complete.toDouble(),
              count: recap.rows.length,
            ),
            ChartPoint(
              label: 'Belum',
              detail: 'Belum lengkap atau belum dinilai',
              value: incomplete.toDouble(),
              count: recap.rows.length,
            ),
          ],
          kind: ChartKind.bar,
          xTitle: 'Status',
          yTitle: 'Jumlah siswa',
          yMax: recap.rows.isEmpty ? 1 : recap.rows.length.toDouble(),
          yStep: recap.rows.isEmpty ? 1 : 1,
          countLabel: 'siswa',
          tone: ChartTone.subject,
          emptyMessage: 'Belum ada data siswa pada mata pelajaran ini.',
        ),
        const SizedBox(height: 16),
        _IncompleteStudents(rows: recap.rows),
      ],
    );
  }
}

class _CompletionSummary extends StatelessWidget {
  const _CompletionSummary({
    required this.complete,
    required this.incomplete,
    required this.percent,
  });

  final int complete;
  final int incomplete;
  final int? percent;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [colors.primary, colors.primarySoft]),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            height: 92,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: percent == null ? 0 : percent! / 100,
                  strokeWidth: 10,
                  backgroundColor: colors.si,
                  color: colors.success,
                ),
                Text(
                  percent == null ? '—' : '$percent%',
                  style: context.styleH2.copyWith(color: colors.onPrimary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kelengkapan Penilaian',
                  style: context.styleBold.copyWith(color: colors.onPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  '$complete siswa lengkap',
                  style: context.styleH2.copyWith(color: colors.onPrimary),
                ),
                Text(
                  '$incomplete siswa belum lengkap',
                  style: context.styleCaption.copyWith(color: colors.onPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  'KKM tidak tersedia pada data aplikasi, jadi status ini bukan '
                  'penetapan ketuntasan KKM.',
                  style: context.styleCaption.copyWith(color: colors.onPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IncompleteStudents extends StatelessWidget {
  const _IncompleteStudents({required this.rows});

  final List<RecapRow> rows;

  @override
  Widget build(BuildContext context) {
    final incomplete = [
      for (final row in rows)
        if (row.status != GradeStatus.lengkap) row,
    ];
    if (incomplete.isEmpty) {
      return const EmptyState('Semua siswa memiliki nilai akhir lengkap.');
    }
    return CustomCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.support_agent_rounded, color: context.colors.amber),
              const SizedBox(width: 8),
              Text('Perlu Pendampingan', style: context.styleH2),
            ],
          ),
          const SizedBox(height: 10),
          for (final row in incomplete.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Avatar(name: row.name, size: 38, fontSize: 12),
                  const SizedBox(width: 10),
                  Expanded(child: Text(row.name, style: context.styleBold)),
                  Text(row.status.label, style: context.styleCaption),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _EvaluationLearning extends StatelessWidget {
  const _EvaluationLearning({required this.recap, required this.students});

  final SubjectRecap recap;
  final List<Student> students;

  @override
  Widget build(BuildContext context) {
    final progress = [
      for (final item in recap.progress)
        if (item.average != null)
          ChartPoint(
            label: item.period.semesterLabel,
            detail: item.period.label,
            value: item.average!,
            date: item.period.start,
            count: item.complete,
          ),
    ];
    final rising = <Student>[];
    final falling = [
      for (final student in students)
        if (student.declining) student,
    ];
    final support = [
      for (final student in students)
        if (student.classification == Classification.perlu) student,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChartPanel(
          title: 'Perkembangan Antarperiode',
          description: 'Rata-rata nilai akhir mata pelajaran pada periode yang tersedia.',
          points: progress,
          xTitle: 'Periode',
          yTitle: 'Nilai rata-rata',
          countLabel: 'nilai lengkap',
          tone: ChartTone.subject,
          emptyMessage: 'Belum ada perkembangan nilai antarperiode untuk mata pelajaran ini.',
        ),
        const SizedBox(height: 16),
        _EvaluationList(
          title: 'Siswa Meningkat',
          icon: Icons.trending_up_rounded,
          rows: rising,
          emptyMessage:
              'Data perbandingan nilai siswa antarperiode belum tersedia.',
        ),
        const SizedBox(height: 16),
        _EvaluationList(
          title: 'Siswa Menurun',
          icon: Icons.trending_down_rounded,
          rows: falling,
          emptyMessage: 'Tidak ada siswa dengan indikator penurunan nilai.',
        ),
        const SizedBox(height: 16),
        _EvaluationList(
          title: 'Perlu Pendampingan',
          icon: Icons.support_agent_rounded,
          rows: support,
          emptyMessage:
              'Tidak ada siswa yang ditandai membutuhkan pendampingan.',
        ),
      ],
    );
  }
}

class _EvaluationList extends StatelessWidget {
  const _EvaluationList({
    required this.title,
    required this.icon,
    required this.rows,
    required this.emptyMessage,
  });

  final String title;
  final IconData icon;
  final List<Student> rows;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) => CustomCard(
    margin: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: context.colors.accent),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: context.styleH2)),
          ],
        ),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          Text(emptyMessage, style: context.styleCaption)
        else
          for (final row in rows.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Avatar(name: row.name, size: 38, fontSize: 12),
                  const SizedBox(width: 10),
                  Expanded(child: Text(row.name, style: context.styleBold)),
                ],
              ),
            ),
      ],
    ),
  );
}
