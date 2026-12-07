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
        Text('Kelas $cls', style: context.styleSoft),
        const SizedBox(height: 12),
        _DaySelector(selected: day, onSelected: (v) => ref.read(_dayProvider.notifier).set(v)),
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
          return const CustomCard(child: EmptyState('Tidak ada jadwal untuk hari ini.'));
        }
        return CustomCard(
          child: RowList(
            children: [
              for (final item in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${item.startTime} – ${item.endTime}', style: context.styleBold),
                  subtitle: Text(
                    '${item.subjectName ?? '-'} · ${item.teacherName ?? '-'} · ${item.room.isEmpty ? 'Ruangan -' : item.room}',
                  ),
                ),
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
  int build() => 1;
  void set(int v) => state = v;
}

final _scheduleProvider = FutureProvider.autoDispose.family<List<LessonSchedule>, (String, int)>(
  (ref, args) => ref.watch(guruRepositoryProvider).fetchLessonSchedules(args.$1, day: args.$2),
);
