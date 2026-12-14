import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme.dart';
import '../../../../features/admin/data/lesson_schedule_models.dart';
import '../../../../providers/app_providers.dart';
import '../../../../repositories/guru_repository.dart';
import '../../../../widgets/async_body.dart';
import '../../../../widgets/common_widgets.dart';
import '../../../../widgets/custom_card.dart';

class LessonScheduleScreen extends ConsumerWidget {
  const LessonScheduleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classCode = ref.watch(selectedClassProvider);
    final selectedDate = ref.watch(_selectedScheduleDateProvider);
    final today = ref.watch(todayProvider);
    final saturdaySchedules = classCode.isEmpty
        ? null
        : ref.watch(_scheduleProvider((classCode, DateTime.saturday)));
    final hasSaturdaySchedule =
        selectedDate.weekday == DateTime.saturday ||
        (saturdaySchedules?.when(
              data: (items) => items.isNotEmpty,
              error: (_, _) => false,
              loading: () => false,
            ) ??
            false);

    return ScreenScaffold(
      title: 'Jadwal Mengajar',
      children: [
        _DateSelector(
          date: selectedDate,
          onPrevious: () => ref
              .read(_selectedScheduleDateProvider.notifier)
              .setDate(selectedDate.subtract(const Duration(days: 1))),
          onNext: () => ref
              .read(_selectedScheduleDateProvider.notifier)
              .setDate(selectedDate.add(const Duration(days: 1))),
          onDatePicked: (date) =>
              ref.read(_selectedScheduleDateProvider.notifier).setDate(date),
        ),
        _DaySelector(
          selectedDate: selectedDate,
          showSaturday: hasSaturdaySchedule,
          saturdayCheckFailed: saturdaySchedules?.hasError ?? false,
          onSelected: (weekday) => ref
              .read(_selectedScheduleDateProvider.notifier)
              .setWeekday(weekday),
          onRetrySaturday: classCode.isEmpty
              ? null
              : () => ref.invalidate(
                  _scheduleProvider((classCode, DateTime.saturday)),
                ),
        ),
        if (classCode.isEmpty)
          const _NoClassState()
        else
          _ScheduleList(
            classCode: classCode,
            date: selectedDate,
            now: today,
            onToday: () =>
                ref.read(_selectedScheduleDateProvider.notifier).setDate(today),
          ),
        const SizedBox(height: 4),
        const _ScheduleInformation(),
      ],
    );
  }
}

class _DateSelector extends StatelessWidget {
  const _DateSelector({
    required this.date,
    required this.onPrevious,
    required this.onNext,
    required this.onDatePicked,
  });

  final DateTime date;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<DateTime> onDatePicked;

  Future<void> _pickDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) onDatePicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return CustomCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      dark: true,
      child: Row(
        children: [
          IconButton(
            tooltip: 'Hari sebelumnya',
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _pickDate(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_month_rounded,
                      color: colors.accent,
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formatScheduleDate(date),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.styleBold,
                          ),
                          Text(
                            scheduleDayLabel(date.weekday),
                            style: context.styleCaption,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Pilih tanggal',
            onPressed: () => _pickDate(context),
            icon: Icon(Icons.calendar_today_rounded, color: colors.accent),
          ),
          IconButton(
            tooltip: 'Hari berikutnya',
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

class _DaySelector extends StatelessWidget {
  const _DaySelector({
    required this.selectedDate,
    required this.showSaturday,
    required this.saturdayCheckFailed,
    required this.onSelected,
    required this.onRetrySaturday,
  });

  final DateTime selectedDate;
  final bool showSaturday;
  final bool saturdayCheckFailed;
  final ValueChanged<int> onSelected;
  final VoidCallback? onRetrySaturday;

  @override
  Widget build(BuildContext context) {
    final weekdays = <int>[
      DateTime.monday,
      DateTime.tuesday,
      DateTime.wednesday,
      DateTime.thursday,
      DateTime.friday,
      if (showSaturday) DateTime.saturday,
      if (selectedDate.weekday == DateTime.sunday) DateTime.sunday,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final weekday in weekdays) ...[
                _DayChip(
                  label: _shortDayLabel(weekday),
                  selected: selectedDate.weekday == weekday,
                  onTap: () => onSelected(weekday),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        if (saturdayCheckFailed && onRetrySaturday != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onRetrySaturday,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Jadwal Sabtu belum dapat diperiksa'),
            ),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: selected ? colors.primary : colors.su,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: selected ? colors.primary : colors.si),
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 44,
          width: 58,
          child: Center(
            child: Text(
              label,
              style: context.styleMedium.copyWith(
                color: selected ? colors.onPrimary : colors.ink,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoClassState extends StatelessWidget {
  const _NoClassState();

  @override
  Widget build(BuildContext context) => CustomCard(
    child: Column(
      children: [
        Icon(
          Icons.calendar_month_outlined,
          size: 36,
          color: context.colors.accent,
        ),
        const SizedBox(height: 12),
        Text('Pilih kelas terlebih dahulu.', style: context.styleBold),
      ],
    ),
  );
}

class _ScheduleList extends ConsumerWidget {
  const _ScheduleList({
    required this.classCode,
    required this.date,
    required this.now,
    required this.onToday,
  });

  final String classCode;
  final DateTime date;
  final DateTime now;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = date.weekday;
    final provider = _scheduleProvider((classCode, day));
    final async = ref.watch(provider);
    return AsyncBody<List<LessonSchedule>>(
      value: async,
      onRetry: () => ref.invalidate(provider),
      builder: (items) {
        final schedules = [...items]
          ..sort(
            (a, b) =>
                _minutesFromMidnight(a.startTime)
                    .compareTo(_minutesFromMidnight(b.startTime)),
          );
        if (schedules.isEmpty) {
          return _NoScheduleState(date: date, now: now, onToday: onToday);
        }
        return Column(
          children: [
            for (var index = 0; index < schedules.length; index++)
              _ScheduleCard(
                schedule: schedules[index],
                classCode: classCode,
                date: date,
                now: now,
                isLast: index == schedules.length - 1,
              ),
          ],
        );
      },
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.schedule,
    required this.classCode,
    required this.date,
    required this.now,
    required this.isLast,
  });

  final LessonSchedule schedule;
  final String classCode;
  final DateTime date;
  final DateTime now;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final status = _scheduleStatus(schedule, date, now);
    final details = <String>[
      'Kelas $classCode',
      if (schedule.room.trim().isNotEmpty) schedule.room.trim(),
    ];

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                if (!isLast)
                  Positioned(
                    top: 28,
                    bottom: 0,
                    child: Container(width: 2, color: colors.si),
                  ),
                Positioned(
                  top: 22,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: status?.kind == _ScheduleStatusKind.ongoing
                          ? colors.success
                          : colors.accent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: colors.primary.withAlpha(70),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: CustomCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${schedule.startTime} – ${schedule.endTime}',
                          style: context.styleMedium.copyWith(
                            color: colors.secondaryInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (status != null) _StatusPill(status: status),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: colors.primarySoft,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          Icons.menu_book_rounded,
                          size: 20,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              schedule.subjectName?.trim().isNotEmpty == true
                                  ? schedule.subjectName!.trim()
                                  : 'Mata pelajaran belum ditentukan',
                              style: context.styleBold,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              details.join('  •  '),
                              style: context.styleCaption,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final _ScheduleStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = switch (status.kind) {
      _ScheduleStatusKind.ongoing => colors.success,
      _ScheduleStatusKind.upcoming => colors.secondaryInk,
      _ScheduleStatusKind.completed => colors.st,
    };
    final background = switch (status.kind) {
      _ScheduleStatusKind.ongoing => colors.success.withAlpha(34),
      _ScheduleStatusKind.upcoming => colors.primarySoft,
      _ScheduleStatusKind.completed => colors.mi,
    };
    return Container(
      constraints: const BoxConstraints(maxWidth: 132),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.styleCaption.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _NoScheduleState extends StatelessWidget {
  const _NoScheduleState({
    required this.date,
    required this.now,
    required this.onToday,
  });

  final DateTime date;
  final DateTime now;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) => CustomCard(
    child: Column(
      children: [
        Icon(Icons.event_busy_rounded, size: 38, color: context.colors.accent),
        const SizedBox(height: 12),
        Text('Tidak ada jadwal mengajar', style: context.styleBold),
        const SizedBox(height: 4),
        Text(
          'Belum ada jadwal untuk ${scheduleDayLabel(date.weekday)} ini.',
          textAlign: TextAlign.center,
          style: context.styleCaption,
        ),
        if (!_isSameDate(date, now)) ...[
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: onToday,
            icon: const Icon(Icons.today_rounded),
            label: const Text('Kembali ke hari ini'),
          ),
        ],
      ],
    ),
  );
}

class _ScheduleInformation extends StatelessWidget {
  const _ScheduleInformation();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return CustomCard(
      margin: const EdgeInsets.only(top: 4, bottom: 16),
      dark: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: colors.primarySoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.lightbulb_outline_rounded, color: colors.accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Informasi Jadwal', style: context.styleBold),
                const SizedBox(height: 4),
                Text(
                  'Pastikan hadir tepat waktu sesuai jadwal mengajar yang telah ditentukan.',
                  style: context.styleCaption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _ScheduleStatusKind { ongoing, upcoming, completed }

class _ScheduleStatus {
  const _ScheduleStatus(this.kind, this.label);

  final _ScheduleStatusKind kind;
  final String label;
}

_ScheduleStatus? _scheduleStatus(
  LessonSchedule schedule,
  DateTime selectedDate,
  DateTime now,
) {
  final start = _timeOnDate(selectedDate, schedule.startTime);
  final end = _timeOnDate(selectedDate, schedule.endTime);
  if (start == null || end == null) return null;

  if (_dateOnly(selectedDate).isBefore(_dateOnly(now)) || !now.isBefore(end)) {
    return const _ScheduleStatus(_ScheduleStatusKind.completed, 'Selesai');
  }
  if (_dateOnly(selectedDate).isAfter(_dateOnly(now)) || now.isBefore(start)) {
    return const _ScheduleStatus(_ScheduleStatusKind.upcoming, 'Berikutnya');
  }
  return const _ScheduleStatus(
    _ScheduleStatusKind.ongoing,
    'Sedang berlangsung',
  );
}

DateTime? _timeOnDate(DateTime date, String value) {
  final parts = value.split(':');
  if (parts.length != 2) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null || hour < 0 || hour > 23) return null;
  if (minute < 0 || minute > 59) return null;
  return DateTime(date.year, date.month, date.day, hour, minute);
}

int _minutesFromMidnight(String value) {
  final parts = value.split(':');
  if (parts.length != 2) return 24 * 60;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) return 24 * 60;
  return hour * 60 + minute;
}

bool _isSameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String _formatScheduleDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  return '${_shortDayLabel(date.weekday)}, ${date.day} '
      '${months[date.month - 1]} ${date.year}';
}

String _shortDayLabel(int weekday) {
  const labels = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
  return labels[weekday - 1];
}

final _selectedScheduleDateProvider =
    NotifierProvider<_SelectedScheduleDateNotifier, DateTime>(
      _SelectedScheduleDateNotifier.new,
    );

class _SelectedScheduleDateNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => _dateOnly(ref.watch(todayProvider));

  void setDate(DateTime date) => state = _dateOnly(date);

  void setWeekday(int weekday) {
    state = _dateOnly(state.add(Duration(days: weekday - state.weekday)));
  }
}

final _scheduleProvider = FutureProvider.autoDispose
    .family<List<LessonSchedule>, (String, int)>(
      (ref, args) => ref
          .watch(guruRepositoryProvider)
          .fetchLessonSchedules(args.$1, day: args.$2),
    );
