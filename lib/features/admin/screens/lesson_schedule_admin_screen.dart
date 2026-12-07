import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../../models/academic_models.dart';
import '../../../repositories/academic_admin_repository.dart';
import '../../../repositories/admin_repository.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../../../widgets/form_fields.dart';
import '../data/admin_models.dart';
import '../data/lesson_schedule_models.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_common.dart';

final _lessonScheduleDayProvider = NotifierProvider<_DayNotifier, int>(_DayNotifier.new);

class _DayNotifier extends Notifier<int> {
  @override
  int build() => 1;
  void set(int v) => state = v;
}

class LessonScheduleAdminScreen extends ConsumerWidget {
  const LessonScheduleAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncDataset = ref.watch(adminDataProvider);
    final selectedClass = ref.watch(selectedClassCodeProvider);
    final day = ref.watch(_lessonScheduleDayProvider);

    return AsyncBody<AdminDataset>(
      value: asyncDataset,
      onRetry: () => ref.invalidate(adminDataProvider),
      builder: (data) {
        final classes = data.classCodes.toList()..sort();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PageHeader(title: 'Jadwal Pelajaran'),
            Text(
              'Kelola jadwal pelajaran mingguan per kelas.',
              style: context.styleSoft,
            ),
            const SizedBox(height: 16),
            LabeledDropdown<String>(
              label: 'Kelas',
              value: selectedClass ?? '',
              items: ['', ...classes],
              itemLabel: (c) => c.isEmpty ? 'Pilih kelas' : 'Kelas $c',
              onChanged: (v) => ref.read(selectedClassCodeProvider.notifier).set(v.isEmpty ? null : v),
            ),
            const SizedBox(height: 12),
            _DaySelector(selected: day, onSelected: (v) => ref.read(_lessonScheduleDayProvider.notifier).set(v)),
            const SizedBox(height: 16),
            if (selectedClass != null)
              _ScheduleList(classCode: selectedClass, day: day)
            else
              const CustomCard(child: EmptyState('Pilih kelas untuk melihat jadwal.')),
          ],
        );
      },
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
    final subjectsAsync = ref.watch(academicAdminSubjectsProvider);
    final dataset = ref.watch(adminDatasetProvider);

    return AsyncBody<List<LessonSchedule>>(
      value: async,
      onRetry: () => ref.invalidate(_scheduleProvider((classCode, day))),
      builder: (items) {
        if (items.isEmpty) {
          return CustomCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const EmptyState('Belum ada jadwal untuk hari ini.'),
                CustomButton(
                  label: '+ Tambah Jadwal',
                  onPressed: () => _openForm(context, ref, subjectsAsync: subjectsAsync, dataset: dataset),
                ),
              ],
            ),
          );
        }
        return CustomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${item.startTime} – ${item.endTime}', style: context.styleBold),
                  subtitle: Text(
                    '${item.subjectName ?? '-'} · ${item.teacherName ?? '-'} · ${item.room.isEmpty ? 'Ruangan -' : item.room}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit, size: 20),
                        onPressed: () => _openForm(
                          context,
                          ref,
                          existing: item,
                          subjectsAsync: subjectsAsync,
                          dataset: dataset,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete, size: 20, color: Colors.red),
                        onPressed: () => _delete(context, ref, item),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              CustomButton(
                label: '+ Tambah Jadwal',
                expanded: true,
                onPressed: () => _openForm(context, ref, subjectsAsync: subjectsAsync, dataset: dataset),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openForm(
    BuildContext context,
    WidgetRef ref, {
    LessonSchedule? existing,
    required AsyncValue<List<Subject>> subjectsAsync,
    required AdminDataset dataset,
  }) {
    final subjects = subjectsAsync.value ?? [];
    final teachers = dataset.guru;
    showAppSheet<void>(
      context,
      builder: (_) => _ScheduleForm(
        classCode: classCode,
        subjects: subjects,
        teachers: teachers,
        existing: existing,
        onSubmit: (schedule) async {
          final repo = ref.read(adminRepositoryProvider);
          if (existing != null) {
            await repo.updateLessonSchedule(existing.id, schedule);
          } else {
            await repo.createLessonSchedule(schedule);
          }
          ref.invalidate(_scheduleProvider((classCode, day)));
        },
      ),
    );
  }

  void _delete(BuildContext context, WidgetRef ref, LessonSchedule item) {
    showConfirmDialog(
      context,
      message: 'Hapus jadwal ini?',
      confirmLabel: 'Hapus',
      confirmVariant: ButtonVariant.danger,
      onConfirm: () async {
        await ref.read(adminRepositoryProvider).deleteLessonSchedule(item.id);
        ref.invalidate(_scheduleProvider((classCode, day)));
      },
    );
  }
}

final _scheduleProvider = FutureProvider.autoDispose.family<List<LessonSchedule>, (String, int)>(
  (ref, args) => ref.watch(adminRepositoryProvider).fetchLessonSchedules(args.$1, day: args.$2),
);

final academicAdminSubjectsProvider = FutureProvider<List<Subject>>(
  (ref) => ref.watch(academicAdminRepositoryProvider).fetchSubjects(),
);

class _ScheduleForm extends ConsumerStatefulWidget {
  const _ScheduleForm({
    required this.classCode,
    required this.subjects,
    required this.teachers,
    this.existing,
    required this.onSubmit,
  });

  final String classCode;
  final List<Subject> subjects;
  final List<Guru> teachers;
  final LessonSchedule? existing;
  final Future<void> Function(LessonSchedule) onSubmit;

  @override
  ConsumerState<_ScheduleForm> createState() => _ScheduleFormState();
}

class _ScheduleFormState extends ConsumerState<_ScheduleForm> {
  late int _day = widget.existing?.day ?? 1;
  late final _start = TextEditingController(text: widget.existing?.startTime ?? '07:00');
  late final _end = TextEditingController(text: widget.existing?.endTime ?? '08:00');
  late int? _subjectId = widget.existing?.subjectId;
  late String? _teacherId = widget.teachers
      .firstWhereOrNull((t) => t.id == widget.existing?.teacherId?.toString())
      ?.id;
  late final _room = TextEditingController(text: widget.existing?.room ?? '');

  final int _noSubject = 0;
  final String _noTeacher = '';

  var _saving = false;

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _room.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final subject = widget.subjects.firstWhereOrNull((s) => s.id == _subjectId);
    final teacher = widget.teachers.firstWhereOrNull((t) => t.id == _teacherId);
    final schedule = LessonSchedule(
      id: widget.existing?.id ?? 0,
      classCode: widget.classCode,
      day: _day,
      startTime: _start.text.trim(),
      endTime: _end.text.trim(),
      subjectId: _subjectId,
      subjectName: subject?.name,
      teacherId: teacher != null ? int.tryParse(teacher.id) : null,
      teacherName: teacher?.name,
      room: _room.text.trim(),
    );
    setState(() => _saving = true);
    try {
      await widget.onSubmit(schedule);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) {
      Navigator.of(context).pop();
      AppToast.show(widget.existing == null ? 'Jadwal ditambahkan.' : 'Jadwal diperbarui.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.existing == null ? 'Tambah Jadwal' : 'Edit Jadwal', style: context.styleH2),
        LabeledDropdown<int>(
          label: 'Hari',
          value: _day,
          items: [for (var i = 1; i <= 6; i++) i],
          itemLabel: (d) => scheduleDayLabel(d),
          onChanged: (v) => setState(() => _day = v),
        ),
        LabeledField(label: 'Jam Mulai (HH:MM)', controller: _start),
        LabeledField(label: 'Jam Selesai (HH:MM)', controller: _end),
        LabeledDropdown<int>(
          label: 'Mata Pelajaran',
          value: _subjectId ?? _noSubject,
          items: [_noSubject, for (final s in widget.subjects) s.id],
          itemLabel: (id) => id == _noSubject
              ? 'Pilih mapel'
              : widget.subjects.firstWhere((s) => s.id == id).name,
          onChanged: (v) => setState(() => _subjectId = v == _noSubject ? null : v),
        ),
        LabeledDropdown<String>(
          label: 'Guru',
          value: _teacherId ?? _noTeacher,
          items: [_noTeacher, for (final t in widget.teachers) t.id],
          itemLabel: (id) => id == _noTeacher
              ? 'Pilih guru'
              : widget.teachers.firstWhere((t) => t.id == id).name,
          onChanged: (v) => setState(() => _teacherId = v == _noTeacher ? null : v),
        ),
        LabeledField(label: 'Ruangan', controller: _room),
        const SizedBox(height: 16),
        CustomButton(
          label: _saving ? 'Menyimpan…' : 'Simpan',
          expanded: true,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

extension _FirstWhereOrNull<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final item in this) {
      if (test(item)) return item;
    }
    return null;
  }
}
