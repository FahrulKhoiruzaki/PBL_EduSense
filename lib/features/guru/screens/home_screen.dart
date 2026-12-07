import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../navigation/app_router.dart';
import '../../../core/formatters.dart';
import '../navigation/tab_navigation.dart';
import '../../../core/theme.dart';
import '../theme/guru_design_tokens.dart';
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
import 'lesson_schedule_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cls = ref.watch(selectedClassProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(classDataAsyncProvider(cls)),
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
                  children: [for (var i = 0; i < 5; i++) const SkeletonBlock()],
                ),
                builder: (_) => const _HomeContent(),
              ),
            ],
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
    final attendanceTab = isWali ? 1 : 2;

    final quickActions = <(String, VoidCallback)>[
      if (isWali) ...[
        ('Daftar Hadir', () => goTab(ref, attendanceTab)),
        ('Lihat Nilai', () => pushPage(context, const GradesScreen())),
      ] else ...[
        ('Absen', () => goTab(ref, attendanceTab)),
        (
          'Tambah Nilai',
          () => showGradeFormSheet(context, openGradesAfter: true),
        ),
      ],
      ('Daftar Siswa', () => pushPage(context, const StudentsScreen())),
      (
        isWali ? 'Statistik' : 'Statistik Pembelajaran',
        () => pushPage(context, const StatsScreen()),
      ),
      if (isWali)
        ('Jadwal', () => pushPage(context, const LessonScheduleScreen())),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DashboardWelcomeCard(
          name: session.displayName,
          date: formatFullDate(today),
          roleLabel: isWali ? 'Wali Kelas $cls' : 'Guru Mapel',
          hasUnread: hasUnread,
          onProfile: () => pushPage(context, const ProfileScreen()),
          onNotifications: () => pushPage(context, const NotificationsScreen()),
        ),
        const Kick('Kelas aktif'),
        const ClassPill(),
        CustomCard(
          padding: const EdgeInsets.all(GuruDesignTokens.cardPadding),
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
              for (final (label, onTap) in quickActions)
                CustomButton(
                  label: label,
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

class _DashboardWelcomeCard extends StatelessWidget {
  const _DashboardWelcomeCard({
    required this.name,
    required this.date,
    required this.roleLabel,
    required this.hasUnread,
    required this.onProfile,
    required this.onNotifications,
  });

  final String name;
  final String date;
  final String roleLabel;
  final bool hasUnread;
  final VoidCallback onProfile;
  final VoidCallback onNotifications;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: GuruDesignTokens.sectionSpacing),
      padding: const EdgeInsets.all(GuruDesignTokens.cardPadding),
      decoration: BoxDecoration(
        color: c.su,
        borderRadius: BorderRadius.circular(GuruDesignTokens.cardRadius),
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
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(Icons.notifications_none, size: 24, color: c.accent),
                    if (hasUnread)
                      Positioned(
                        top: 0,
                        right: 1,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: c.amber,
                            shape: BoxShape.circle,
                            border: Border.all(color: c.su, width: 1.5),
                          ),
                        ),
                      ),
                  ],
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
}

class _AttendanceRing extends StatelessWidget {
  const _AttendanceRing({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
              valueColor: AlwaysStoppedAnimation(c.primary),
            ),
          ),
          Text(
            '$percent%',
            style: context.styleBold.copyWith(
              color: c.primary,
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
