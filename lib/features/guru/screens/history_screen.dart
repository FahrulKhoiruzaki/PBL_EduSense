import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatters.dart';
import '../../../core/theme.dart';
import '../../../features/orang_tua/data/parent_models.dart'
    show HistoryItem, HistoryKind;
import '../../../models/academic_models.dart';
import '../../../models/app_models.dart';
import '../navigation/app_router.dart';
import '../widgets/student_target_view.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/common_widgets.dart';
import 'notifications_screen.dart';

/// Periode filter riwayat kelas. Batas waktu dihitung di frontend dari
/// timestamp aktivitas yang sudah dikirim backend; tidak ada API baru.
enum HistoryPeriod {
  today('Hari Ini'),
  week('Minggu Ini'),
  month('Bulan Ini'),
  semester('Semester Ini');

  const HistoryPeriod(this.label);
  final String label;
}

class HistoryPeriodNotifier extends Notifier<HistoryPeriod> {
  @override
  HistoryPeriod build() => HistoryPeriod.semester;

  void set(HistoryPeriod value) => state = value;
}

final historyPeriodProvider =
    NotifierProvider.autoDispose<HistoryPeriodNotifier, HistoryPeriod>(
      HistoryPeriodNotifier.new,
    );

/// Riwayat aktual dari backend.
///
/// Dengan siswa: riwayat nilai, kehadiran (selain Hadir), dan klasifikasi siswa itu (guru mapel
/// hanya melihat nilai mapel yang diampunya). Tanpa siswa: aktivitas absensi dan nilai kelas 14
/// hari terakhir.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key, this.target});

  final StudentTarget? target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = target;
    if (key == null) return _body(context, ref, null);
    return StudentTargetView(
      title: 'Riwayat Perkembangan',
      target: key,
      builder: (ref, student) => _body(context, ref, student),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, Student? student) {
    final filter = ref.watch(filterProvider(Scopes.history));
    final chips = FilterChips(
      options: [
        ('all', 'Semua'),
        (HistoryKind.nilai.label, HistoryKind.nilai.label),
        (HistoryKind.kehadiran.label, HistoryKind.kehadiran.label),
        if (student != null)
          (HistoryKind.klasifikasi.label, HistoryKind.klasifikasi.label),
      ],
      selected: filter,
      onSelected: (v) =>
          ref.read(filterProvider(Scopes.history).notifier).set(v),
    );

    if (student == null) {
      final period = ref.watch(historyPeriodProvider);
      final now = ref.watch(todayProvider);
      final periods =
          ref.watch(periodsProvider).value ?? const <AcademicPeriod>[];
      final semester = periods.where((p) => p.active).firstOrNull;
      final students = ref.watch(studentsProvider);

      return ScreenScaffold(
        title: 'Riwayat Kelas',
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Aktivitas absensi dan nilai kelas Anda dalam 14 hari terakhir.',
              style: context.styleMuted,
            ),
          ),
          const SizedBox(height: 8),
          _PeriodFilter(
            value: period,
            onChanged: (v) => ref.read(historyPeriodProvider.notifier).set(v),
          ),
          const SizedBox(height: 16),
          _ActivityTypeFilter(
            selected: filter,
            onSelected: (v) =>
                ref.read(filterProvider(Scopes.history).notifier).set(v),
          ),
          const SizedBox(height: 4),
          AsyncBody<List<ActivityItem>>(
            value: ref.watch(activitiesAsyncProvider),
            loading: const LoadingList(count: 4, height: 104),
            onRetry: () => ref.invalidate(activitiesAsyncProvider),
            builder: (items) {
              final visible = <_IndexedActivity>[
                for (var i = 0; i < items.length; i++)
                  if ((filter == 'all' ||
                          _activityKind(items[i]).label == filter) &&
                      _withinPeriod(items[i].at, period, now, semester))
                    (index: i, item: items[i]),
              ];
              if (visible.isEmpty) {
                final filtered =
                    filter != 'all' || period != HistoryPeriod.semester;
                return EmptyState(
                  filtered
                      ? 'Tidak ada aktivitas yang cocok dengan periode dan jenis aktivitas ini.'
                      : 'Belum ada aktivitas dalam 14 hari terakhir.',
                );
              }
              final groups = _groupActivities(visible, now);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final group in groups) ...[
                    _DateGroupHeader(
                      key: ValueKey('history-group-${group.key}'),
                      label: group.label,
                      count: group.entries.length,
                    ),
                    for (final entry in group.entries)
                      Padding(
                        key: ValueKey('history-activity-${entry.index}'),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ActivityCard(
                          activity: entry.item,
                          copy: _activityCopy(entry.item, students),
                          onTap: () => pushPage(
                            context,
                            ActivityDetailScreen(index: entry.index),
                          ),
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ],
      );
    }

    final key = target!;
    return ScreenScaffold(
      title: 'Riwayat Perkembangan',
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(student.name, style: context.styleMuted),
        ),
        chips,
        AsyncBody<List<HistoryItem>>(
          value: ref.watch(studentHistoryProvider(key)),
          onRetry: () => ref.invalidate(studentHistoryProvider(key)),
          builder: (items) {
            final visible = [
              for (final e in items)
                if (filter == 'all' || e.kind.label == filter) e,
            ];
            if (visible.isEmpty) {
              return const EmptyState('Belum ada riwayat perkembangan.');
            }
            return Column(
              children: [
                for (final e in visible)
                  TimelineEntry(
                    date: formatDate(e.date),
                    title: '${e.kind.label} · ${e.title}',
                    description: e.description.isEmpty ? '—' : e.description,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

HistoryKind _activityKind(ActivityItem a) =>
    a.target.route == AppRoute.attendanceClass
    ? HistoryKind.kehadiran
    : HistoryKind.nilai;

typedef _IndexedActivity = ({int index, ActivityItem item});

class _ActivityGroup {
  _ActivityGroup({required this.key, required this.label});

  final String key;
  final String label;
  final List<_IndexedActivity> entries = [];
}

/// Mengelompokkan aktivitas berdasarkan tanggal lokal `created_at` backend.
/// Aktivitas tanpa timestamp tidak diberi tanggal karangan.
List<_ActivityGroup> _groupActivities(
  List<_IndexedActivity> items,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));
  final groups = <String, _ActivityGroup>{};
  for (final entry in items) {
    final at = entry.item.at?.toLocal();
    final String key;
    final String label;
    if (at == null) {
      key = 'undated';
      label = 'Tanpa Tanggal';
    } else {
      final day = DateTime(at.year, at.month, at.day);
      key = isoDate(day);
      if (day == today) {
        label = 'Hari Ini';
      } else if (day == yesterday) {
        label = 'Kemarin';
      } else {
        label = formatFullDate(day);
      }
    }
    groups
        .putIfAbsent(key, () => _ActivityGroup(key: key, label: label))
        .entries
        .add(entry);
  }
  return groups.values.toList(growable: false);
}

enum _ActivityTone { kehadiran, nilai, izin, sakit, terlambat, alpa }

@immutable
class _ActivityCopy {
  const _ActivityCopy({
    required this.heading,
    required this.description,
    required this.badge,
    required this.icon,
    required this.tone,
  });

  final String heading;
  final String description;
  final String badge;
  final IconData icon;
  final _ActivityTone tone;
}

_ActivityCopy _activityCopy(ActivityItem activity, List<Student> students) {
  final attendance = RegExp(
    r'^Absensi\s+(.+?)\s+tercatat(?::\s*(Hadir|Terlambat|Izin|Sakit|Alpa))?$',
  ).firstMatch(activity.title);
  if (attendance != null) {
    final name = attendance.group(1)!;
    final status = attendance.group(2);
    final tone = switch (status) {
      'Terlambat' => _ActivityTone.terlambat,
      'Izin' => _ActivityTone.izin,
      'Sakit' => _ActivityTone.sakit,
      'Alpa' => _ActivityTone.alpa,
      _ => _ActivityTone.kehadiran,
    };
    return _ActivityCopy(
      heading: name,
      description: status == null
          ? 'Absensi tercatat'
          : 'Absensi tercatat: $status',
      badge: status ?? 'Kehadiran',
      icon: switch (tone) {
        _ActivityTone.terlambat => Icons.schedule_rounded,
        _ActivityTone.izin => Icons.mail_outline_rounded,
        _ActivityTone.sakit => Icons.medical_services_outlined,
        _ActivityTone.alpa => Icons.person_off_rounded,
        _ => Icons.fact_check_rounded,
      },
      tone: tone,
    );
  }

  final grade = RegExp(r'^Nilai\s+(.+?)\s+(ditambahkan|diperbarui)$')
      .firstMatch(activity.title);
  if (grade != null) {
    final content = grade.group(1)!;
    final action = grade.group(2)!;
    final student = _matchStudent(content, students);
    if (student != null) {
      final subject = content
          .substring(0, content.length - student.length)
          .trim();
      return _ActivityCopy(
        heading: student,
        description: subject.isEmpty
            ? 'Nilai $action'
            : 'Nilai $subject $action',
        badge: 'Nilai',
        icon: Icons.edit_note_rounded,
        tone: _ActivityTone.nilai,
      );
    }
  }

  final kind = _activityKind(activity);
  return _ActivityCopy(
    heading: activity.title,
    description: '',
    badge: kind.label,
    icon: kind == HistoryKind.kehadiran
        ? Icons.fact_check_rounded
        : Icons.edit_note_rounded,
    tone: kind == HistoryKind.kehadiran
        ? _ActivityTone.kehadiran
        : _ActivityTone.nilai,
  );
}

String? _matchStudent(String content, List<Student> students) {
  String? best;
  for (final student in students) {
    final name = student.name.trim();
    if (name.isEmpty) continue;
    if (content == name || content.endsWith(' $name')) {
      if (best == null || name.length > best.length) best = name;
    }
  }
  return best;
}

Color _activityToneColor(_ActivityTone tone, AppColors colors, bool dark) =>
    switch (tone) {
      _ActivityTone.kehadiran => colors.success,
      _ActivityTone.nilai =>
        dark ? const Color(0xFFAEB8F7) : const Color(0xFF575DB8),
      _ActivityTone.izin => colors.amber,
      _ActivityTone.sakit => colors.danger,
      _ActivityTone.terlambat =>
        dark ? const Color(0xFFF0A066) : const Color(0xFFB45F1F),
      _ActivityTone.alpa => colors.danger,
    };

class _DateGroupHeader extends StatelessWidget {
  const _DateGroupHeader({super.key, required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: context.styleKick.copyWith(
                color: c.sl,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: c.su,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: c.mi),
            ),
            child: Text(
              '$count aktivitas',
              style: context.styleCaption.copyWith(
                color: c.st,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.activity,
    required this.copy,
    required this.onTap,
  });

  final ActivityItem activity;
  final _ActivityCopy copy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tone = _activityToneColor(copy.tone, c, dark);
    final radius = BorderRadius.circular(16);

    return Material(
      color: c.su,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: c.mi),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: tone.withAlpha(dark ? 36 : 26),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: tone.withAlpha(dark ? 85 : 55)),
                ),
                child: Icon(copy.icon, size: 21, color: tone),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _ActivityBadge(
                          label: copy.badge,
                          color: tone,
                          dark: dark,
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.schedule_rounded, size: 13, color: c.st),
                            const SizedBox(width: 4),
                            Text(
                              activity.when,
                              style: context.styleCaption.copyWith(color: c.st),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Text(
                      copy.heading,
                      style: context.styleBold.copyWith(
                        fontSize: 15,
                        height: 1.35,
                      ),
                    ),
                    if (copy.description.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        copy.description,
                        style: context.styleBody.copyWith(
                          color: c.sl,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Icon(Icons.chevron_right_rounded, color: c.st, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivityBadge extends StatelessWidget {
  const _ActivityBadge({
    required this.label,
    required this.color,
    required this.dark,
  });

  final String label;
  final Color color;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(dark ? 34 : 26),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withAlpha(dark ? 100 : 70)),
      ),
      child: Text(
        label,
        style: context.styleBadge.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Apakah aktivitas masuk periode terpilih.
///
/// Aktivitas tanpa timestamp (data lama di test/seed) tidak disembunyikan agar
/// tidak ada data yang hilang hanya karena metadata tanggal tidak tersedia.
bool _withinPeriod(
  DateTime? at,
  HistoryPeriod period,
  DateTime now,
  AcademicPeriod? semester,
) {
  if (at == null) return true;
  if (period == HistoryPeriod.semester && semester == null) return true;

  final local = at.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final today = DateTime(now.year, now.month, now.day);
  switch (period) {
    case HistoryPeriod.today:
      return day == today;
    case HistoryPeriod.week:
      final start = today.subtract(Duration(days: today.weekday - 1));
      return !day.isBefore(start) && !day.isAfter(today);
    case HistoryPeriod.month:
      return day.year == today.year && day.month == today.month;
    case HistoryPeriod.semester:
      return semester!.contains(local);
  }
}

class _PeriodFilter extends StatelessWidget {
  const _PeriodFilter({required this.value, required this.onChanged});

  final HistoryPeriod value;
  final ValueChanged<HistoryPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Periode Aktivitas',
          style: context.styleCaption.copyWith(
            color: c.sl,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: c.su,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.si),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<HistoryPeriod>(
              key: const ValueKey('history-period'),
              value: value,
              isExpanded: true,
              isDense: true,
              dropdownColor: c.su,
              borderRadius: BorderRadius.circular(12),
              icon: Icon(Icons.expand_more, color: c.sl),
              style: context.styleBody.copyWith(color: c.ink),
              items: [
                for (final p in HistoryPeriod.values)
                  DropdownMenuItem(
                    value: p,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                          color: c.sl,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          p.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
              ],
              selectedItemBuilder: (context) => [
                for (final p in HistoryPeriod.values)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.calendar_today_outlined,
                        size: 16,
                        color: c.sl,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        p.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
              ],
              onChanged: (p) {
                if (p != null) onChanged(p);
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _ActivityTypeFilter extends StatelessWidget {
  const _ActivityTypeFilter({required this.selected, required this.onSelected});

  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final options = <(String, String)>[
      ('all', 'Semua'),
      for (final kind in [HistoryKind.nilai, HistoryKind.kehadiran])
        (kind.label, kind.label),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Jenis Aktivitas',
          style: context.styleCaption.copyWith(
            color: c.sl,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: c.su,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.si),
          ),
          child: Row(
            children: [
              for (var i = 0; i < options.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: _ActivitySegment(
                    key: ValueKey('history-kind-${options[i].$1}'),
                    label: options[i].$2,
                    selected: options[i].$1 == selected,
                    onTap: () => onSelected(options[i].$1),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ActivitySegment extends StatelessWidget {
  const _ActivitySegment({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 40,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: context.styleBadge.copyWith(
                      fontSize: 13,
                      color: selected ? c.onPrimary : c.ink,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
