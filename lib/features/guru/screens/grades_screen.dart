import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../navigation/app_router.dart';
import '../widgets/period_selector.dart';
import '../widgets/student_target_view.dart' show StudentTarget;
import 'batch_grades_screen.dart';
import '../../../core/formatters.dart';
import '../../../core/theme.dart';
import '../../../models/academic_models.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../repositories/guru_repository.dart';
import '../../../widgets/academic_charts.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../../../widgets/form_fields.dart';

class GradesScreen extends ConsumerWidget {
  const GradesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(filterProvider(Scopes.grades));
    final grades = ref.watch(gradesProvider);
    final isWali = ref.watch(isWaliProvider);
    final cls = ref.watch(selectedClassProvider);
    final async = ref.watch(currentClassAsyncProvider);
    final data = ref.watch(currentClassDataProvider);
    final subjects = [
      for (final label in {for (final g in grades) g.subjectLabel}) label,
    ]..sort();
    final visible = [
      for (final g in grades)
        if (filter == 'all' || g.subjectLabel == filter) g,
    ];

    if (async.isLoading && !async.hasValue) {
      return const ScreenScaffold(title: 'Nilai', children: [PeriodSelector(), LoadingList()]);
    }
    if (async.hasError && !async.hasValue) {
      return ScreenScaffold(title: 'Nilai', children: [
        const PeriodSelector(),
        ErrorRetry(
          error: async.error!,
          onRetry: () => ref.invalidate(classDataAsyncProvider(cls)),
        ),
      ]);
    }

    return ScreenScaffold(
      title: 'Nilai',
      banner: ref.watch(waliBannerProvider),
      children: [
        const PeriodSelector(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              if (!isWali) ...[
                Expanded(
                  child: CustomButton(
                    label: '+ Tambah Nilai',
                    expanded: true,
                    onPressed: () => showGradeFormSheet(context),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CustomButton(
                    label: 'Massal',
                    variant: ButtonVariant.outline,
                    expanded: true,
                    onPressed: () => pushPage(context, const BatchGradesScreen()),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: CustomButton(
                  label: 'Rekap per Mapel',
                  variant: ButtonVariant.outline,
                  expanded: true,
                  onPressed: () => pushPage(context, const SubjectRecapScreen()),
                ),
              ),
            ],
          ),
        ),
        if (subjects.length > 1)
          FilterChips(
            options: [
              ('all', 'Semua'),
              for (final s in subjects) (s, s),
            ],
            selected: subjects.contains(filter) ? filter : 'all',
            onSelected: (v) => ref.read(filterProvider(Scopes.grades).notifier).set(v),
          ),
        if (visible.isEmpty)
          EmptyState(
            data.period == null
                ? 'Belum ada data nilai.'
                : 'Belum ada nilai pada ${data.period!.label}.',
          )
        else
          CustomCard(
            child: RowList(
              children: [
                for (final g in visible)
                  PersonRow(
                    name: g.studentName,
                    subtitle: '${g.subjectLabel} · ${g.assessment} · ${formatDate(g.date)}',
                    trailing: Text('${g.value}', style: context.styleNum),
                    onTap: () => pushPage(context, GradeDetailScreen(gradeId: g.id)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class GradeDetailScreen extends ConsumerStatefulWidget {
  const GradeDetailScreen({super.key, required this.gradeId});

  final int gradeId;

  @override
  ConsumerState<GradeDetailScreen> createState() => _GradeDetailScreenState();
}

class _GradeDetailScreenState extends ConsumerState<GradeDetailScreen> {
  GradeEntry? _lastKnown;

  @override
  Widget build(BuildContext context) {
    final current = ref
        .watch(gradesProvider)
        .where((g) => g.id == widget.gradeId)
        .firstOrNull;
    final grade = current ?? _lastKnown;
    _lastKnown = grade;
    final isWali = ref.watch(isWaliProvider);

    return ScreenScaffold(
      title: 'Detail Nilai',
      banner: ref.watch(waliBannerProvider),
      children: [
        if (grade == null)
          const EmptyState('Nilai tidak ditemukan.')
        else ...[
          CustomCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Kick(grade.subjectLabel),
                Text('${grade.value}', style: context.styleBig),
                Text(
                  '${grade.value >= grade.previous ? '▲' : '▼'} ${(grade.value - grade.previous).abs()} dari nilai sebelumnya (${grade.previous})',
                  style: context.styleCaption,
                ),
                RowList(
                  dividerBeforeFirst: false,
                  children: [
                    DetailRow(label: 'Siswa', value: grade.studentName, labelWidth: 96),
                    DetailRow(
                      label: 'Komponen',
                      value: grade.componentName ?? 'Data lama (tanpa komponen)',
                      labelWidth: 96,
                    ),
                    if (isWali && grade.category != null)
                      DetailRow(label: 'Kategori', value: grade.category!.label, labelWidth: 96),
                    DetailRow(label: 'Penilaian', value: grade.assessment, labelWidth: 96),
                    DetailRow(label: 'Tanggal', value: formatDate(grade.date), labelWidth: 96),
                    DetailRow(
                      label: 'Catatan guru',
                      value: grade.note.isEmpty ? '—' : grade.note,
                      labelWidth: 96,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (!isWali)
            Row(
              children: [
                Expanded(
                  child: CustomButton(
                    label: 'Edit',
                    variant: ButtonVariant.outline,
                    expanded: true,
                    onPressed: () => showGradeFormSheet(context, gradeId: grade.id),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CustomButton(
                    label: 'Hapus',
                    variant: ButtonVariant.danger,
                    expanded: true,
                    onPressed: () => showConfirmDialog(
                      context,
                      message: 'Apakah Anda yakin ingin menghapus nilai ini?',
                      confirmLabel: 'Hapus',
                      onConfirm: () async {
                        final error = await ref
                            .read(classDataAsyncProvider(ref.read(selectedClassProvider)).notifier)
                            .deleteGrade(grade.id);
                        if (error != null) {
                          AppToast.show(error);
                          return;
                        }
                        AppToast.show('Nilai berhasil dihapus.');
                        if (context.mounted) Navigator.of(context).pop();
                      },
                    ),
                  ),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

void showGradeFormSheet(
  BuildContext context, {
  int? gradeId,
  StudentTarget? target,
  bool openGradesAfter = false,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final String cls = target?.$1 ?? container.read(selectedClassProvider);
  final periodId = container.read(selectedPeriodProvider);
  final snapshot = container.read(classDataAsyncProvider(cls));
  final resolvedPeriodId = periodId ?? (!snapshot.isLoading && !snapshot.hasError ? snapshot.value?.period?.id : null);
  if (container.read(isWaliProvider)) {
    AppToast.show('Wali Kelas hanya dapat melihat.');
    return;
  }

  showAppSheet<bool>(
    context,
    builder: (_) => _GradeForm(
      classCode: cls,
      selectedPeriodId: periodId,
      initialPeriodId: resolvedPeriodId,
      studentId: target?.$2,
      gradeId: gradeId,
    ),
  ).then((saved) {
    if (saved == true && openGradesAfter && context.mounted) {
      pushPage(context, const GradesScreen());
    }
  });
}

// Jangan meminta "periode aktif" untuk kedua kalinya: komponen harus berasal
// dari ID periode yang diselesaikan oleh respons detail kelas.
final _formSubjects = FutureProvider.autoDispose.family<List<ClassSubject>, (String, int)>((ref, key) {
  return ref.watch(guruRepositoryProvider).fetchClassSubjects(key.$1, periodId: key.$2);
});

class _GradeForm extends ConsumerStatefulWidget {
  const _GradeForm({required this.classCode, required this.selectedPeriodId,
      required this.initialPeriodId, this.studentId, this.gradeId});

  final String classCode;
  final int? selectedPeriodId;
  final int? initialPeriodId;
  final int? studentId;
  final int? gradeId;

  @override
  ConsumerState<_GradeForm> createState() => _GradeFormState();
}

class _GradeFormState extends ConsumerState<_GradeForm> {
  late int? _periodId = widget.initialPeriodId;
  int? _studentId;
  late int _subjectId;
  late int _componentId;
  late DateTime _date;
  final _value = TextEditingController();
  final _assessment = TextEditingController();
  final _note = TextEditingController();
  final _dateText = TextEditingController();
  String? _valueError;
  var _saving = false;

  void _startDraft(int studentId, AcademicPeriod period, List<ClassSubject> subjects, GradeEntry? existing) {
    _studentId = studentId;
    final subject = subjects.where((s) => s.id == existing?.subjectId).firstOrNull ?? subjects.first;
    _subjectId = subject.id;
    final components = subject.activeComponents;
    _componentId = (components.where((c) => c.id == existing?.componentId).firstOrNull ?? components.first).id;
    final DateTime day = existing?.date ?? ref.read(todayProvider);
    _date = period.contains(day) ? day : (day.isBefore(period.start) ? period.start : period.end);
    _dateText.text = formatDate(_date);
    _value.text = existing?.value.toString() ?? '';
    _assessment.text = existing == null || existing.assessment == existing.componentName ? '' : existing.assessment;
    _note.text = existing?.note ?? '';
  }

  static const _changed = 'Kelas, periode, atau akses telah berubah. Buka kembali form nilai.';

  String? _targetError(ClassData data, int? studentId) {
    if (data.period?.id != _periodId) return _changed;
    if (widget.gradeId != null && !data.grades.any((g) =>
        g.id == widget.gradeId && (studentId == null || g.studentId == studentId))) {
      return 'Nilai tidak ditemukan di kelas dan periode ini.';
    }
    if (studentId != null && !data.students.any((s) => s.id == studentId)) {
      return 'Siswa tidak ditemukan di kelas ini.';
    }
    return null;
  }

  bool _componentAvailable(List<ClassSubject> subjects) => subjects.any((s) =>
      s.id == _subjectId && s.canInput && s.activeComponents.any((c) => c.id == _componentId));

  Widget _closeOnly(String message) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(widget.gradeId == null ? 'Tambah Nilai' : 'Edit Nilai', style: context.styleH2),
      EmptyState(message),
      CustomButton(label: 'Tutup', variant: ButtonVariant.outline, expanded: true,
          onPressed: () => Navigator.of(context).pop()),
    ],
  );

  @override
  void dispose() {
    _value.dispose();
    _assessment.dispose();
    _note.dispose();
    _dateText.dispose();
    super.dispose();
  }

  Future<void> _pickDate(AcademicPeriod period) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: period.start,
      lastDate: period.end,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _date = picked;
      _dateText.text = formatDate(picked);
    });
  }

  Future<void> _save() async {
    if (!mounted || _saving) return;
    final raw = _value.text.trim();
    final value = int.tryParse(raw);
    setState(() {
      _valueError = raw.isEmpty
          ? 'Nilai wajib diisi.'
          : (value == null || value < 0 || value > 100)
              ? 'Masukkan nilai antara 0–100.'
              : null;
    });
    if (_valueError != null) return;

    final cls = widget.classCode;
    final periodId = _periodId;
    final studentId = _studentId;
    if (ref.read(selectedClassProvider) != cls || ref.read(selectedPeriodProvider) != widget.selectedPeriodId ||
        ref.read(isWaliProvider) || periodId == null || studentId == null) {
      AppToast.show(_changed);
      return;
    }
    // Re-read synchronously: a refresh or selection change can precede the next frame.
    final state = ref.read(classDataAsyncProvider(cls));
    final subjects = ref.read(_formSubjects((cls, periodId)));
    final data = state.value;
    if (state.isLoading || state.hasError || data == null || subjects.isLoading || subjects.hasError ||
        !_componentAvailable(subjects.value ?? const []) || _targetError(data, studentId) != null ||
        data.period?.contains(_date) != true) {
      AppToast.show('Data penilaian berubah. Periksa kembali sebelum menyimpan.');
      return;
    }
    final notifier = ref.read(classDataAsyncProvider(cls).notifier);
    final gradeId = widget.gradeId;
    final isEdit = gradeId != null;
    final input = GradeInput(
      studentId: studentId,
      componentId: _componentId,
      assessment: _assessment.text.trim(),
      value: value!,
      date: _date,
      note: _note.text.trim(),
    );

    setState(() => _saving = true);
    final error =
        gradeId != null ? await notifier.updateGrade(gradeId, input) : await notifier.addGrade(input);
    if (!mounted) return;
    if (error != null) {
      setState(() => _saving = false);
      AppToast.show(error);
      return;
    }

    Navigator.of(context).pop(!isEdit);
    AppToast.show(isEdit ? 'Nilai berhasil diperbarui.' : 'Nilai berhasil ditambahkan.');
  }

  @override
  Widget build(BuildContext context) {
    final cls = widget.classCode;
    if (ref.watch(selectedClassProvider) != cls || ref.watch(selectedPeriodProvider) != widget.selectedPeriodId ||
        ref.watch(isWaliProvider)) {
      return _closeOnly(_changed);
    }
    final classProvider = classDataAsyncProvider(cls);
    final state = ref.watch(classProvider);
    if (state.hasError) return ErrorRetry(error: state.error!, onRetry: () => ref.invalidate(classProvider));
    final data = state.value;
    if (state.isLoading || data == null) return const LoadingList(count: 3);
    final period = data.period;
    if (period == null) return _closeOnly('Periode akademik belum tersedia. Buka kembali form nilai.');
    _periodId ??= period.id;
    final existing = data.grades.where((g) => g.id == widget.gradeId).firstOrNull;
    final studentId = _studentId ?? widget.studentId ?? existing?.studentId;
    final targetError = _targetError(data, studentId);
    if (targetError != null) return _closeOnly(targetError);
    final students = data.students;
    if (students.isEmpty) return _closeOnly('Belum ada siswa di kelas ini.');
    final subjectProvider = _formSubjects((cls, period.id));
    final subjectState = ref.watch(subjectProvider);
    if (subjectState.hasError) return ErrorRetry(error: subjectState.error!, onRetry: () => ref.invalidate(subjectProvider));
    if (subjectState.isLoading || !subjectState.hasValue) return const LoadingList(count: 3);
    final all = subjectState.requireValue;
    final subjects = all.where((s) => s.canInput && s.activeComponents.isNotEmpty).toList();
    if (subjects.isEmpty) {
      return _closeOnly(all.any((s) => s.canInput)
          ? 'Komponen penilaian untuk mapel Anda pada periode ini belum ditetapkan admin.'
          : 'Anda belum ditugaskan mengajar mata pelajaran di kelas ini. Hubungi admin sekolah.');
    }
    if (_studentId == null) _startDraft(studentId ?? students.first.id, period, subjects, existing);
    if (!_componentAvailable(subjects)) return _closeOnly('Komponen penilaian berubah. Buka kembali form nilai.');
    final components = subjects.firstWhere((s) => s.id == _subjectId).activeComponents;
    final component = components.firstWhere((c) => c.id == _componentId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(existing == null ? 'Tambah Nilai' : 'Edit Nilai', style: context.styleH2),
        Text('Kelas $cls · ${period.label}', style: context.styleCaption),
        if (existing?.isLegacy ?? false)
          const InfoBanner(
            'Nilai ini data lama tanpa mata pelajaran. Pilih mapel dan komponennya untuk menyimpan.',
          ),
        if (widget.studentId != null || widget.gradeId != null)
          DetailRow(label: 'Siswa', value: students.firstWhere((s) => s.id == _studentId).name)
        else
          LabeledDropdown<int>(
            label: 'Pilih siswa',
            value: _studentId!,
            items: [for (final s in students) s.id],
            itemLabel: (id) => students.firstWhere((s) => s.id == id).name,
            onChanged: (v) => setState(() => _studentId = v),
          ),
        LabeledDropdown<int>(
          label: 'Mata pelajaran',
          value: _subjectId,
          items: [for (final s in subjects) s.id],
          itemLabel: (id) {
            final s = subjects.firstWhere((s) => s.id == id);
            return s.type == SubjectType.muatanLokal ? '${s.name} (Muatan Lokal)' : s.name;
          },
          onChanged: (v) => setState(() {
            _subjectId = v;
            _componentId = subjects.firstWhere((s) => s.id == v).activeComponents.first.id;
          }),
        ),
        LabeledDropdown<int>(
          key: ValueKey('komponen-$_subjectId'),
          label: 'Komponen penilaian',
          value: _componentId,
          items: [for (final c in components) c.id],
          itemLabel: (id) => _componentLabel(components.firstWhere((c) => c.id == id)),
          onChanged: (v) => setState(() => _componentId = v),
        ),
        if (component.category == null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Komponen ini tidak dihitung untuk nilai akhir berbobot mapel.',
              style: context.styleCaption,
            ),
          ),
        LabeledField(
          label: 'Nilai (0–100)',
          controller: _value,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          error: _valueError,
        ),
        LabeledField(
          label: 'Keterangan penilaian (opsional)',
          controller: _assessment,
          hint: 'Mis. Tugas Bab 2. Kosong = nama komponen.',
        ),
        LabeledField(
          label: 'Tanggal',
          controller: _dateText,
          readOnly: true,
          onTap: () => _pickDate(period),
          suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
        ),
        Text(
          'Tanggal harus di dalam ${period.label} '
          '(${formatDate(period.start)} – ${formatDate(period.end)}).',
          style: context.styleCaption,
        ),
        LabeledField(label: 'Catatan', controller: _note, maxLines: 2),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: CustomButton(
                label: 'Batal',
                variant: ButtonVariant.outline,
                expanded: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: CustomButton(
                label: _saving ? 'Menyimpan…' : 'Simpan Nilai',
                expanded: true,
                onPressed: _saving ? null : _save,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _componentLabel(GradeComponent c) {
  // Kategori (Literasi/Numerasi) hanya relevan untuk admin dan wali kelas;
  // guru mapel cukup melihat nama komponen dan bobotnya.
  final parts = [
    if (c.weight != null) 'bobot ${formatScore(c.weight)}',
  ];
  return parts.isEmpty ? c.name : '${c.name} (${parts.join(', ')})';
}

/// Rekap nilai satu mapel di kelas ini: rata-rata per komponen dan nilai akhir.
class SubjectRecapScreen extends ConsumerStatefulWidget {
  const SubjectRecapScreen({super.key});

  @override
  ConsumerState<SubjectRecapScreen> createState() => _SubjectRecapScreenState();
}

class _SubjectRecapScreenState extends ConsumerState<SubjectRecapScreen> {
  int? _subjectId;

  @override
  Widget build(BuildContext context) {
    final cls = ref.watch(selectedClassProvider);
    final subjects = ref.watch(classSubjectsProvider(cls));

    return ScreenScaffold(
      title: 'Rekap per Mapel',
      children: [
        const PeriodSelector(),
        subjects.when(
          loading: () => const LoadingList(count: 2),
          error: (e, _) =>
              ErrorRetry(error: e, onRetry: () => ref.invalidate(classSubjectsProvider(cls))),
          data: (list) {
            if (list.isEmpty) {
              return const EmptyState('Belum ada mata pelajaran yang dapat Anda lihat di kelas ini.');
            }
            final selected = list.any((s) => s.id == _subjectId) ? _subjectId! : list.first.id;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LabeledDropdown<int>(
                  key: ValueKey('rekap-${list.length}-$selected'),
                  label: 'Mata pelajaran',
                  value: selected,
                  items: [for (final s in list) s.id],
                  itemLabel: (id) => list.firstWhere((s) => s.id == id).name,
                  onChanged: (v) => setState(() => _subjectId = v),
                ),
                const SizedBox(height: 12),
                _RecapTable(classCode: cls, subjectId: selected),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RecapTable extends ConsumerWidget {
  const _RecapTable({required this.classCode, required this.subjectId});

  final String classCode;
  final int subjectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (classCode, subjectId);
    return ref.watch(subjectRecapProvider(key)).when(
          loading: () => const LoadingList(count: 2),
          error: (e, _) =>
              ErrorRetry(error: e, onRetry: () => ref.invalidate(subjectRecapProvider(key))),
          data: (recap) {
            if (recap.components.isEmpty) {
              return EmptyState(
                'Komponen penilaian ${recap.subjectName} untuk ${recap.period.label} '
                'belum ditetapkan admin.',
              );
            }
            if (recap.rows.isEmpty) return const EmptyState('Belum ada siswa di kelas ini.');
            int count(GradeStatus s) => recap.rows.where((r) => r.status == s).length;
            final finals = [
              for (final r in recap.rows)
                if (r.finalScore != null) r.finalScore!,
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CustomCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Kick('${recap.subjectName} · ${recap.period.label}'),
                      Text(
                        recap.weighted
                            ? 'Nilai akhir = rata-rata berbobot seluruh komponen, hanya bila semua '
                                'komponen aktif sudah dinilai.'
                            : 'Nilai akhir = rata-rata komponen (belum semua komponen berbobot), hanya '
                                'bila semua komponen aktif sudah dinilai.',
                        style: context.styleCaption,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${count(GradeStatus.lengkap)} lengkap · ${count(GradeStatus.belumLengkap)} belum '
                        'lengkap · ${count(GradeStatus.belumDinilai)} belum dinilai '
                        '(${recap.rows.length} siswa)',
                        style: context.styleBold,
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columnSpacing: 18,
                          columns: [
                            const DataColumn(label: Text('Siswa')),
                            for (final c in recap.components)
                              DataColumn(
                                numeric: true,
                                label: Text(
                                  [
                                    c.name,
                                    if (c.weight != null) 'bobot ${formatScore(c.weight)}',
                                    if (!c.active) 'nonaktif',
                                  ].join('\n'),
                                ),
                              ),
                            const DataColumn(numeric: true, label: Text('Nilai akhir')),
                            const DataColumn(label: Text('Status')),
                          ],
                          rows: [
                            for (final r in recap.rows)
                              DataRow(cells: [
                                DataCell(Text(r.name)),
                                for (final v in r.componentScores) DataCell(Text(formatScore(v))),
                                DataCell(Text(formatScore(r.finalScore), style: context.styleBold)),
                                DataCell(GradeStatusBadge(r.status, filled: r.filled, required: r.required)),
                              ]),
                          ],
                        ),
                      ),
                      Text(
                        '— = belum ada nilai. Nilai akhir kosong bila penilaian belum lengkap.',
                        style: context.styleCaption,
                      ),
                    ],
                  ),
                ),
                gradeDistributionPanel(
                  finals: finals,
                  students: recap.rows.length,
                  context: '${recap.subjectName} pada ${recap.period.label}',
                ),
                subjectProgressPanel(recap.subjectName, recap.progress),
              ],
            );
          },
        );
  }
}
