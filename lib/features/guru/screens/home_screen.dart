import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../navigation/app_router.dart';
import '../../../core/formatters.dart';
import '../navigation/tab_navigation.dart';
import '../../../core/theme.dart';
import '../theme/guru_design_tokens.dart';
import '../../../models/academic_models.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/avatar.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import 'grades_screen.dart';
import 'history_screen.dart';
import 'need_attention_screen.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import 'students_screen.dart';
import 'class_screen.dart';
import 'class_summary_screen.dart';
import 'class_statistics_screen.dart';
import 'lesson_schedule_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cls = ref.watch(selectedClassProvider);
    final isGuruMapel =
        context.colors.primary == AppColors.guruMapelDark.primary;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: isGuruMapel
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [context.colors.fo, context.colors.bg],
                  )
                : null,
            color: isGuruMapel ? null : context.colors.fo,
          ),
          child: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(classDataAsyncProvider(cls));
              if (isGuruMapel) {
                ref.invalidate(classReportProvider(cls));
                ref.invalidate(activitiesAsyncProvider);
                ref.invalidate(notificationsAsyncProvider);
                ref.invalidate(classSummariesProvider);
              }
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                GuruDesignTokens.pagePadding,
                GuruDesignTokens.pagePadding,
                GuruDesignTokens.pagePadding,
                24,
              ),
              children: [
                AsyncBody<ClassData>(
                  value: ref.watch(currentClassAsyncProvider),
                  onRetry: () => ref.invalidate(classDataAsyncProvider(cls)),
                  loading: Column(
                    children: [
                      for (var i = 0; i < 5; i++) const SkeletonBlock(),
                    ],
                  ),
                  builder: (_) => const _HomeContent(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeContent extends ConsumerWidget {
  const _HomeContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(isWaliProvider)) {
      return const _GuruMapelDashboard();
    }

    final session = ref.watch(sessionProvider);
    final cls = ref.watch(selectedClassProvider);
    final data = ref.watch(currentClassDataProvider);
    final today = ref.watch(todayProvider);
    final summary = ref.watch(attendanceSummaryProvider);
    final distribution = ref.watch(distributionProvider);
    final declining = ref.watch(decliningCountProvider);
    final activities = ref.watch(activitiesProvider);
    final hasUnread = ref.watch(hasUnreadNotificationsProvider);
    final isWali = session.isWali;
    final isGuruMapel =
        context.colors.primary == AppColors.guruMapelDark.primary;
    final attendanceTab = isWali ? 1 : 2;

    final quickActions = <(String, IconData, VoidCallback)>[
      if (isWali) ...[
        (
          'Daftar Hadir',
          Icons.fact_check_outlined,
          () => goTab(ref, attendanceTab),
        ),
        (
          'Lihat Nilai',
          Icons.auto_graph_rounded,
          () => pushPage(context, const GradesScreen()),
        ),
      ] else ...[
        (
          'Absen',
          Icons.qr_code_scanner_rounded,
          () => goTab(ref, attendanceTab),
        ),
        (
          'Tambah Nilai',
          Icons.add_chart_rounded,
          () => showGradeFormSheet(context, openGradesAfter: true),
        ),
      ],
      (
        'Daftar Siswa',
        Icons.groups_rounded,
        () => pushPage(context, const StudentsScreen()),
      ),
      (
        isWali ? 'Statistik' : 'Statistik Pembelajaran',
        Icons.insights_rounded,
        () => pushPage(
          context,
          isWali ? const StatsScreen() : const ClassStatisticsScreen(),
        ),
      ),
      if (isWali)
        (
          'Jadwal',
          Icons.calendar_month_rounded,
          () => pushPage(context, const LessonScheduleScreen()),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DashboardWelcomeCard(
          name: session.displayName,
          date: formatFullDate(today),
          roleLabel: isWali ? 'Wali Kelas $cls' : 'Guru Mapel',
          isGuruMapel: isGuruMapel,
          hasUnread: hasUnread,
          onProfile: () => pushPage(context, const ProfileScreen()),
          onNotifications: () => pushPage(context, const NotificationsScreen()),
        ),
        const Kick('Kelas aktif'),
        const ClassPill(),
        CustomCard(
          padding: EdgeInsets.all(
            isGuruMapel ? GuruDesignTokens.cardPadding : 18,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Flexible(child: Kick('Ringkasan hari ini', bottom: 0)),
                  const SizedBox(width: 8),
                  _ClassChip(
                    label: 'Kelas $cls',
                    onTap: () => showClassPicker(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${summary.present} dari ${summary.total}',
                          style: context.styleBig,
                        ),
                        const SizedBox(height: 2),
                        Text('siswa hadir hari ini', style: context.styleMuted),
                      ],
                    ),
                  ),
                  _AttendanceRing(percent: summary.percent),
                ],
              ),
              FiveStats(summary, topMargin: 16),
            ],
          ),
        ),
        CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Kick('Perkembangan kelas'),
              DistributionBar(distribution),
              const SizedBox(height: 12),
              CustomButton(
                label: 'Lihat Statistik',
                variant: ButtonVariant.secondary,
                expanded: true,
                onPressed: () => pushPage(context, const StatsScreen()),
              ),
            ],
          ),
        ),
        const Kick('Aksi cepat'),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TwoColumnGrid(
            children: [
              for (final (label, icon, onTap) in quickActions)
                CustomButton(
                  label: label,
                  icon: isGuruMapel ? icon : null,
                  variant: ButtonVariant.outline,
                  surfaceFill: true,
                  expanded: true,
                  onPressed: onTap,
                ),
            ],
          ),
        ),
        CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Kick('Perlu perhatian'),
              RowList(
                children: [
                  NavRow(
                    title: '${summary.absent} siswa belum hadir',
                    subtitle: 'Izin, sakit, atau alpa',
                    onTap: () => pushPage(
                      context,
                      const NeedAttentionScreen(initialTab: 0),
                    ),
                  ),
                  NavRow(
                    title: '$declining siswa mengalami penurunan nilai',
                    onTap: () => pushPage(
                      context,
                      const NeedAttentionScreen(initialTab: 1),
                    ),
                  ),
                  NavRow(
                    title:
                        '${distribution.countOf(Classification.perlu)} siswa perlu pendampingan',
                    onTap: () => pushPage(
                      context,
                      const NeedAttentionScreen(initialTab: 2),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Kick('Aktivitas terbaru'),
              if (activities.isEmpty)
                const EmptyState('Belum ada aktivitas terbaru.')
              else
                RowList(
                  children: [
                    for (var i = 0; i < activities.length && i < 4; i++)
                      NavRow(
                        title: activities[i].title,
                        subtitle: activities[i].when,
                        onTap: () =>
                            pushPage(context, ActivityDetailScreen(index: i)),
                      ),
                  ],
                ),
            ],
          ),
        ),
        CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Kick('Perkembangan minggu ini'),
              for (final (label, series) in [
                ('Kehadiran', data.attendanceTrend),
              ])
                if (series.isNotEmpty)
                  Row(
                    children: [
                      SizedBox(
                        width: 76,
                        child: Text(label, style: context.styleBody),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Sparkline(series, height: 32)),
                      const SizedBox(width: 12),
                      Text('${series.last}', style: context.styleBold),
                    ],
                  ),
              const SizedBox(height: 8),
              CustomButton(
                label: 'Lihat Riwayat',
                variant: ButtonVariant.secondary,
                expanded: true,
                onPressed: () => pushPage(context, const HistoryScreen()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GuruMapelDashboard extends ConsumerWidget {
  const _GuruMapelDashboard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final classCode = ref.watch(selectedClassProvider);
    final today = ref.watch(todayProvider);
    final summary = ref.watch(attendanceSummaryProvider);
    final distribution = ref.watch(distributionProvider);
    final declining = ref.watch(decliningCountProvider);
    final notifications = ref.watch(notificationsProvider);
    final report = ref.watch(classReportProvider(classCode));
    final activities = ref.watch(activitiesAsyncProvider);
    final unreadCount = notifications.where((item) => !item.read).length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 700;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _TeacherHomeHeader(
                  name: session.displayName,
                  date: formatFullDate(today),
                  unreadCount: unreadCount,
                  onProfile: () => pushPage(context, const ProfileScreen()),
                  onNotifications: () =>
                      pushPage(context, const NotificationsScreen()),
                ),
                _WelcomePanel(name: session.displayName),
                const ClassPill(),
                _SectionHeading(
                  icon: Icons.bar_chart_rounded,
                  title: 'Ringkasan Hari Ini',
                  actionLabel: 'Lihat Detail',
                  onAction: () => goTab(ref, 2),
                ),
                _AttendanceSummaryCard(summary: summary),
                _SectionHeading(
                  icon: Icons.star_rounded,
                  title: 'Perkembangan Kelas',
                ),
                report.when(
                  loading: () => _LearningSummaryLoading(
                    onStatistics: () =>
                        pushPage(context, const ClassStatisticsScreen()),
                  ),
                  error: (error, _) => Column(
                    children: [
                      ErrorRetry(
                        error: error,
                        onRetry: () =>
                            ref.invalidate(classReportProvider(classCode)),
                      ),
                      _StatisticsButton(
                        onTap: () =>
                            pushPage(context, const ClassStatisticsScreen()),
                      ),
                    ],
                  ),
                  data: (classReport) => _LearningSummary(
                    report: classReport,
                    classCode: classCode,
                    onStatistics: () =>
                        pushPage(context, const ClassStatisticsScreen()),
                  ),
                ),
                _SectionHeading(icon: Icons.bolt_rounded, title: 'Aksi Cepat'),
                _QuickActionsGrid(
                  wide: wide,
                  actions: [
                    _QuickAction(
                      label: 'Nilai',
                      icon: Icons.edit_note_rounded,
                      onTap: () => pushPage(context, const GradesScreen()),
                    ),
                    _QuickAction(
                      label: 'Statistik Pembelajaran',
                      icon: Icons.insights_rounded,
                      onTap: () =>
                          pushPage(context, const ClassStatisticsScreen()),
                    ),
                    _QuickAction(
                      label: 'Ringkasan Kelas',
                      icon: Icons.dashboard_rounded,
                      onTap: () =>
                          pushPage(context, const ClassSummaryScreen()),
                    ),
                    _QuickAction(
                      label: 'Daftar Siswa',
                      icon: Icons.groups_rounded,
                      onTap: () => pushPage(context, const StudentsScreen()),
                    ),
                  ],
                ),
                _SectionHeading(
                  icon: Icons.warning_amber_rounded,
                  title: 'Perlu Perhatian',
                ),
                _AttentionSummary(
                  absent: summary.absent,
                  declining: declining,
                  needsSupport: distribution.countOf(Classification.perlu),
                  onAbsent: () => pushPage(
                    context,
                    const NeedAttentionScreen(initialTab: 0),
                  ),
                  onDeclining: () => pushPage(
                    context,
                    const NeedAttentionScreen(initialTab: 1),
                  ),
                  onSupport: () => pushPage(
                    context,
                    const NeedAttentionScreen(initialTab: 2),
                  ),
                ),
                _SectionHeading(
                  icon: Icons.schedule_rounded,
                  title: 'Aktivitas Terbaru',
                  actionLabel: 'Lihat Semua',
                  onAction: () => pushPage(context, const HistoryScreen()),
                ),
                _RecentActivities(
                  activities: activities,
                  onRetry: () => ref.invalidate(activitiesAsyncProvider),
                  onOpen: (index) =>
                      pushPage(context, ActivityDetailScreen(index: index)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TeacherHomeHeader extends StatelessWidget {
  const _TeacherHomeHeader({
    required this.name,
    required this.date,
    required this.unreadCount,
    required this.onProfile,
    required this.onNotifications,
  });

  final String name;
  final String date;
  final int unreadCount;
  final VoidCallback onProfile;
  final VoidCallback onNotifications;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Avatar(name: name, size: 48, onTap: onProfile),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.styleBold.copyWith(fontSize: 16),
                ),
                Text('Guru Mapel', style: context.styleCaption),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Icon(Icons.calendar_today_rounded, size: 12, color: c.st),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        date,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.styleCaption,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Notifikasi',
            onPressed: onNotifications,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(Icons.notifications_none_rounded, color: c.ink, size: 25),
                if (unreadCount > 0)
                  Positioned(
                    top: -8,
                    right: -9,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 18),
                      height: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.danger,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: c.fo, width: 1.5),
                      ),
                      child: Text(
                        unreadCount > 99 ? '99+' : '$unreadCount',
                        style: context.styleCaption.copyWith(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.primary, Color.alphaBlend(c.primarySoft, c.su)],
        ),
        border: Border.all(color: c.accent.withAlpha(100)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Selamat datang,',
                  style: context.styleBody.copyWith(color: Colors.white70),
                ),
                const SizedBox(height: 2),
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.styleH2.copyWith(
                    color: Colors.white,
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Semoga kegiatan mengajar hari ini berjalan lancar.',
                  style: context.styleCaption.copyWith(color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            Icons.menu_book_rounded,
            size: 58,
            color: Colors.white.withAlpha(200),
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.icon,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 0, 10),
      child: Row(
        children: [
          Icon(icon, size: 20, color: c.accent),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: context.styleBold)),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 36),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(actionLabel!),
                  const SizedBox(width: 3),
                  const Icon(Icons.arrow_forward_rounded, size: 16),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _AttendanceSummaryCard extends StatelessWidget {
  const _AttendanceSummaryCard({required this.summary});

  final AttendanceSummary summary;

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      margin: const EdgeInsets.only(bottom: 18),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 300
            ? Column(
                children: [
                  _AttendanceGauge(summary: summary),
                  const SizedBox(height: 16),
                  for (final status in AttendanceStatus.values)
                    _AttendanceStatusRow(
                      status: status,
                      count: summary.countOf(status),
                    ),
                ],
              )
            : Row(
                children: [
                  Expanded(flex: 5, child: _AttendanceGauge(summary: summary)),
                  Container(width: 1, height: 130, color: context.colors.si),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 6,
                    child: Column(
                      children: [
                        for (final status in AttendanceStatus.values)
                          _AttendanceStatusRow(
                            status: status,
                            count: summary.countOf(status),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _AttendanceGauge extends StatelessWidget {
  const _AttendanceGauge({required this.summary});

  final AttendanceSummary summary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: SizedBox(
        width: 132,
        height: 132,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 122,
              height: 122,
              child: CircularProgressIndicator(
                value: (summary.percent / 100).clamp(0, 1),
                strokeWidth: 10,
                strokeCap: StrokeCap.round,
                backgroundColor: c.mi,
                valueColor: AlwaysStoppedAnimation(c.success),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${summary.percent}%',
                  style: context.styleNum.copyWith(
                    color: c.ink,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Kehadiran kelas',
                  textAlign: TextAlign.center,
                  style: context.styleCaption,
                ),
                Text(
                  '${summary.present}/${summary.total} siswa',
                  style: context.styleCaption.copyWith(fontSize: 10),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AttendanceStatusRow extends StatelessWidget {
  const _AttendanceStatusRow({required this.status, required this.count});

  final AttendanceStatus status;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = switch (status) {
      AttendanceStatus.hadir => c.success,
      AttendanceStatus.terlambat => c.amber,
      AttendanceStatus.izin => c.info,
      AttendanceStatus.sakit => c.danger,
      AttendanceStatus.alpa => c.accent,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(status.label, style: context.styleBody)),
          Text(
            '$count',
            style: context.styleBold.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 4),
          Text('siswa', style: context.styleCaption),
        ],
      ),
    );
  }
}

class _LearningSummary extends StatelessWidget {
  const _LearningSummary({
    required this.report,
    required this.classCode,
    required this.onStatistics,
  });

  final ClassReport report;
  final String classCode;
  final VoidCallback onStatistics;

  @override
  Widget build(BuildContext context) {
    final subjects = report.subjects;
    final averages = subjects
        .map((subject) => subject.average)
        .whereType<double>()
        .toList();
    final average = averages.isEmpty
        ? null
        : averages.reduce((left, right) => left + right) / averages.length;
    final completed = subjects.fold<int>(
      0,
      (total, subject) => total + subject.complete,
    );
    final totalGrades = subjects.fold<int>(
      0,
      (total, subject) =>
          total + subject.complete + subject.incomplete + subject.notGraded,
    );
    final completion = totalGrades == 0
        ? null
        : (completed / totalGrades * 100).round();
    final unavailableMessage =
        report.note ??
        (report.period == null
            ? 'Periode akademik aktif belum ditetapkan.'
            : 'Data perkembangan nilai kelas $classCode belum tersedia.');

    return Column(
      children: [
        if (report.period == null || subjects.isEmpty)
          CustomCard(child: EmptyState(unavailableMessage))
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final metrics = [
                _LearningMetricCard(
                  icon: Icons.trending_up_rounded,
                  label: 'Rata-rata Nilai',
                  value: average == null ? '—' : formatScore(average),
                  detail: average == null
                      ? 'Belum ada nilai lengkap'
                      : '${averages.length} mata pelajaran',
                  color: context.colors.accent,
                ),
                _LearningMetricCard(
                  icon: Icons.task_alt_rounded,
                  label: 'Kelengkapan Nilai',
                  value: completion == null ? '—' : '$completion%',
                  detail: totalGrades == 0
                      ? 'Belum ada data penilaian'
                      : '$completed dari $totalGrades penilaian lengkap',
                  color: context.colors.success,
                ),
              ];
              return constraints.maxWidth < 340
                  ? Column(
                      children: [
                        for (final metric in metrics) ...[
                          metric,
                          if (metric != metrics.last)
                            const SizedBox(height: 10),
                        ],
                      ],
                    )
                  : TwoColumnGrid(spacing: 10, children: metrics);
            },
          ),
        const SizedBox(height: 10),
        _StatisticsButton(onTap: onStatistics),
      ],
    );
  }
}

class _LearningSummaryLoading extends StatelessWidget {
  const _LearningSummaryLoading({required this.onStatistics});

  final VoidCallback onStatistics;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const LoadingList(count: 1, height: 92),
      _StatisticsButton(onTap: onStatistics),
    ],
  );
}

class _LearningMetricCard extends StatelessWidget {
  const _LearningMetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      margin: EdgeInsets.zero,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withAlpha(30),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: context.styleCaption),
                Text(value, style: context.styleNum),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.styleCaption.copyWith(fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatisticsButton extends StatelessWidget {
  const _StatisticsButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: CustomButton(
      label: 'Lihat Detail Statistik',
      icon: Icons.bar_chart_rounded,
      expanded: true,
      onPressed: onTap,
    ),
  );
}

class _QuickAction {
  const _QuickAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

class _QuickActionsGrid extends StatelessWidget {
  const _QuickActionsGrid({required this.actions, required this.wide});

  final List<_QuickAction> actions;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final columns = wide ? 4 : 2;
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - (columns - 1) * 10) / columns;
        final aspectRatio = itemWidth < 140 ? 1.25 : (wide ? 1.45 : 1.6);
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: GridView.count(
            crossAxisCount: columns,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: aspectRatio,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final action in actions)
                CustomCard(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  onTap: action.onTap,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(action.icon, color: context.colors.accent, size: 25),
                      const SizedBox(height: 7),
                      Text(
                        action.label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.styleCaption.copyWith(
                          color: context.colors.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _AttentionSummary extends StatelessWidget {
  const _AttentionSummary({
    required this.absent,
    required this.declining,
    required this.needsSupport,
    required this.onAbsent,
    required this.onDeclining,
    required this.onSupport,
  });

  final int absent;
  final int declining;
  final int needsSupport;
  final VoidCallback onAbsent;
  final VoidCallback onDeclining;
  final VoidCallback onSupport;

  @override
  Widget build(BuildContext context) {
    final items = <_AttentionItem>[
      if (absent > 0)
        _AttentionItem(
          icon: Icons.event_busy_rounded,
          title: '$absent siswa belum hadir',
          detail: 'Periksa status kehadiran hari ini',
          color: context.colors.amber,
          onTap: onAbsent,
        ),
      if (declining > 0)
        _AttentionItem(
          icon: Icons.trending_down_rounded,
          title: '$declining siswa mengalami penurunan nilai',
          detail: 'Lihat perubahan nilai siswa',
          color: context.colors.danger,
          onTap: onDeclining,
        ),
      if (needsSupport > 0)
        _AttentionItem(
          icon: Icons.support_agent_rounded,
          title: '$needsSupport siswa perlu pendampingan',
          detail: 'Lihat daftar pendampingan',
          color: context.colors.accent,
          onTap: onSupport,
        ),
    ];

    if (items.isEmpty) {
      return const CustomCard(
        child: EmptyState(
          'Tidak ada siswa yang memerlukan perhatian saat ini.',
        ),
      );
    }

    return CustomCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(
        children: [
          for (final item in items)
            _AttentionRow(item: item, showDivider: item != items.last),
        ],
      ),
    );
  }
}

class _AttentionItem {
  const _AttentionItem({
    required this.icon,
    required this.title,
    required this.detail,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Color color;
  final VoidCallback onTap;
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({required this.item, required this.showDivider});

  final _AttentionItem item;
  final bool showDivider;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: item.color.withAlpha(28),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(item.icon, color: item.color, size: 20),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: context.styleBold),
                    Text(item.detail, style: context.styleCaption),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: context.colors.st),
            ],
          ),
        ),
      ),
      if (showDivider) Divider(height: 1, color: context.colors.mi),
    ],
  );
}

class _RecentActivities extends StatelessWidget {
  const _RecentActivities({
    required this.activities,
    required this.onRetry,
    required this.onOpen,
  });

  final AsyncValue<List<ActivityItem>> activities;
  final VoidCallback onRetry;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) => CustomCard(
    margin: const EdgeInsets.only(bottom: 18),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    child: activities.when(
      loading: () => const LoadingList(count: 1, height: 64),
      error: (error, _) => ErrorRetry(error: error, onRetry: onRetry),
      data: (items) {
        if (items.isEmpty) {
          return const EmptyState('Belum ada aktivitas terbaru.');
        }
        return Column(
          children: [
            for (var i = 0; i < items.length && i < 3; i++)
              _ActivityRow(
                activity: items[i],
                showDivider: i < items.length - 1 && i < 2,
                onTap: () => onOpen(i),
              ),
          ],
        );
      },
    ),
  );
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.activity,
    required this.showDivider,
    required this.onTap,
  });

  final ActivityItem activity;
  final bool showDivider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final icon = switch (activity.target.route) {
      AppRoute.attendanceClass => Icons.fact_check_rounded,
      AppRoute.gradeDetail || AppRoute.grades => Icons.edit_note_rounded,
      AppRoute.needAttention => Icons.warning_amber_rounded,
      AppRoute.stats => Icons.insights_rounded,
    };
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.primarySoft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: c.accent, size: 21),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activity.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.styleBold,
                      ),
                      Text(activity.when, style: context.styleCaption),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.st),
              ],
            ),
          ),
        ),
        if (showDivider) Divider(height: 1, color: c.mi),
      ],
    );
  }
}

class _DashboardWelcomeCard extends StatelessWidget {
  const _DashboardWelcomeCard({
    required this.name,
    required this.date,
    required this.roleLabel,
    required this.isGuruMapel,
    required this.hasUnread,
    required this.onProfile,
    required this.onNotifications,
  });

  final String name;
  final String date;
  final String roleLabel;
  final bool isGuruMapel;
  final bool hasUnread;
  final VoidCallback onProfile;
  final VoidCallback onNotifications;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (!isGuruMapel) {
      return Container(
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: c.su,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.si),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: c.si),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Avatar(name: name, size: 40, onTap: onProfile),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Notifikasi',
                  onPressed: onNotifications,
                  icon: Icon(
                    Icons.notifications_none,
                    size: 24,
                    color: c.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '$date · $roleLabel',
              style: context.styleCaption.copyWith(color: c.sl),
            ),
            const SizedBox(height: 4),
            Text(
              'Selamat pagi, $name',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.styleH2.copyWith(color: c.ink, fontSize: 20),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: GuruDesignTokens.sectionSpacing),
      child: Column(
        children: [
          Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: c.accent.withAlpha(130), width: 2),
                  boxShadow: [
                    BoxShadow(color: c.primary.withAlpha(55), blurRadius: 16),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Avatar(name: name, size: 42, onTap: onProfile),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.styleBold,
                    ),
                    Text(roleLabel, style: context.styleCaption),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Notifikasi',
                onPressed: onNotifications,
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      size: 25,
                      color: c.ink,
                    ),
                    if (hasUnread)
                      Positioned(
                        top: -2,
                        right: -3,
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: c.danger,
                            shape: BoxShape.circle,
                            border: Border.all(color: c.fo, width: 1.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    c.primary.withAlpha(110),
                    const Color(0xFF35105C),
                  ),
                  const Color(0xFF21102F),
                ],
              ),
              border: Border.all(color: c.accent.withAlpha(105)),
              boxShadow: [
                BoxShadow(
                  color: c.primary.withAlpha(45),
                  blurRadius: 20,
                  offset: const Offset(0, 7),
                ),
              ],
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -2,
                  bottom: -7,
                  child: Icon(
                    Icons.menu_book_rounded,
                    size: 80,
                    color: c.accent.withAlpha(95),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Selamat pagi, $name',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.styleH2.copyWith(
                        color: Colors.white,
                        fontSize: 19,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: 225,
                      child: Text(
                        'Semangat mendampingi proses belajar hari ini.',
                        style: context.styleCaption.copyWith(
                          color: Colors.white.withAlpha(215),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(20),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        date,
                        style: context.styleCaption.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AttendanceRing extends StatelessWidget {
  const _AttendanceRing({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ringColor = c.primary == AppColors.guruMapelDark.primary
        ? c.success
        : c.primary;
    return SizedBox.square(
      dimension: 72,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.square(
            dimension: 64,
            child: CircularProgressIndicator(
              value: (percent / 100).clamp(0, 1),
              strokeWidth: 6,
              strokeCap: StrokeCap.round,
              backgroundColor: c.mi,
              valueColor: AlwaysStoppedAnimation(ringColor),
            ),
          ),
          Text(
            '$percent%',
            style: context.styleBold.copyWith(
              color: ringColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClassChip extends StatelessWidget {
  const _ClassChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.mi,
      borderRadius: BorderRadius.circular(99),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: context.styleBadge),
              const Icon(Icons.keyboard_arrow_down, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
