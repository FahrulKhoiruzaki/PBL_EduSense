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
    final cls = ref.watch(selectedClassProvider);
    final day = ref.watch(_dayProvider);

    return ScreenScaffold(
      title: 'Jadwal Pelajaran',
      children: [
        CustomCard(
          margin: const EdgeInsets.only(bottom: 16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.colors.primarySoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.calendar_month, color: context.colors.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cls.isEmpty ? 'Belum ada kelas dipilih' : 'Kelas $cls',
                      style: context.styleH2,
                    ),
                    Text(scheduleDayLabel(day), style: context.styleCaption),
                  ],
                ),
              ),
            ],
          ),
        ),
        _DaySelector(
          selected: day,
          onSelected: (v) => ref.read(_dayProvider.notifier).set(v),
        ),
        const SizedBox(height: 16),
        if (cls.isNotEmpty)
          _ScheduleList(classCode: cls, day: day)
        else
          const CustomCard(child: EmptyState('Pilih kelas terlebih dahulu.')),
      ],
    );
  }
}

class _DaySelector extends StatelessWidget {
  const _DaySelector({required this.selected, required this.onSelected});

  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 1; i <= 6; i++)
          ChoiceChip(
            label: Text(scheduleDayLabel(i)),
            selected: selected == i,
            onSelected: (_) => onSelected(i),
          ),
      ],
    );
  }
}

class _ScheduleList extends ConsumerWidget {
  const _ScheduleList({required this.classCode, required this.day});

  final String classCode;
  final int day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_scheduleProvider((classCode, day)));
    return AsyncBody<List<LessonSchedule>>(
      value: async,
      onRetry: () => ref.invalidate(_scheduleProvider((classCode, day))),
      builder: (items) {
        if (items.isEmpty) {
          return const CustomCard(
            child: EmptyState('Tidak ada jadwal untuk hari ini.'),
          );
        }
        return CustomCard(
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) Divider(height: 20, color: context.colors.mi),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      constraints: const BoxConstraints(minWidth: 84),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.primarySoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${items[i].startTime}\n${items[i].endTime}',
                        textAlign: TextAlign.center,
                        style: context.styleCaption.copyWith(
                          color: context.colors.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            items[i].subjectName ??
                                'Mata pelajaran belum ditentukan',
                            style: context.styleBold,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (items[i].teacherName?.isNotEmpty ?? false)
                                items[i].teacherName!,
                              items[i].room.isEmpty
                                  ? 'Ruangan belum ditentukan'
                                  : items[i].room,
                            ].join(' · '),
                            style: context.styleCaption,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

final _dayProvider = NotifierProvider<_DayNotifier, int>(_DayNotifier.new);

class _DayNotifier extends Notifier<int> {
  @override
  int build() {
    final weekday = ref.watch(todayProvider).weekday;
    return weekday == DateTime.sunday ? DateTime.monday : weekday;
  }

  void set(int v) => state = v;
}

final _scheduleProvider = FutureProvider.autoDispose
    .family<List<LessonSchedule>, (String, int)>(
      (ref, args) => ref
          .watch(guruRepositoryProvider)
          .fetchLessonSchedules(args.$1, day: args.$2),
    );
