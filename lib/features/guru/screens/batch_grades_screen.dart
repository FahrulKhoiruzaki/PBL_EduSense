import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/formatters.dart';
import '../../../core/theme.dart';
import '../../../models/academic_models.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../repositories/guru_repository.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../../../widgets/form_fields.dart';
import '../widgets/period_selector.dart';

class BatchGradesScreen extends ConsumerStatefulWidget {
  const BatchGradesScreen({super.key});

  @override
  ConsumerState<BatchGradesScreen> createState() => _BatchGradesScreenState();
}

class _BatchGradesScreenState extends ConsumerState<BatchGradesScreen> {
  late final List<Student> _students;
  DateTime _date = DateTime.now();
  int? _subjectId;
  int? _componentId;
  final _assessment = TextEditingController();
  final _note = TextEditingController();
  final Map<int, TextEditingController> _controllers = {};
  final Map<int, String?> _errors = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _students = ref.read(studentsProvider);
    _date = ref.read(todayProvider);
    for (final s in _students) {
      _controllers[s.id] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _assessment.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_componentId == null) {
      AppToast.show('Pilih komponen penilaian terlebih dahulu.');
      return;
    }
    final items = <BatchGradeItem>[];
    for (final s in _students) {
      final text = _controllers[s.id]?.text.trim() ?? '';
      if (text.isEmpty) continue;
      final value = int.tryParse(text);
      if (value == null || value < 0 || value > 100) {
        setState(() => _errors[s.id] = 'Nilai 0-100');
        continue;
      }
      setState(() => _errors.remove(s.id));
      items.add(BatchGradeItem(studentId: s.id, value: value));
    }
    if (items.isEmpty) {
      AppToast.show('Isi minimal satu nilai siswa.');
      return;
    }
    setState(() => _saving = true);
    final notifier = ref.read(classDataAsyncProvider(ref.read(selectedClassProvider)).notifier);
    final error = await notifier.addGradesBatch(BatchGradeInput(
      componentId: _componentId!,
      assessment: _assessment.text.trim(),
      date: _date,
      note: _note.text.trim(),
      items: items,
    ));
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      AppToast.show(error);
      return;
    }
    AppToast.show('${items.length} nilai berhasil disimpan.');
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _uploadExcel() async {
    if (_componentId == null) {
      AppToast.show('Pilih komponen penilaian terlebih dahulu.');
      return;
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      AppToast.show('File tidak dapat dibaca.');
      return;
    }

    setState(() => _saving = true);
    final notifier = ref.read(classDataAsyncProvider(ref.read(selectedClassProvider)).notifier);
    final error = await notifier.importGradesExcel(
      componentId: _componentId!,
      date: _date,
      assessment: _assessment.text.trim(),
      note: _note.text.trim(),
      fileBytes: bytes,
      filename: file.name,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      AppToast.show(error);
      return;
    }
    AppToast.show('Nilai dari Excel berhasil diimpor.');
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _downloadTemplate() async {
    setState(() => _saving = true);
    try {
      final classCode = ref.read(selectedClassProvider);
      final bytes = await ref.read(guruRepositoryProvider).downloadGradeTemplate(classCode);
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}${Platform.pathSeparator}template_nilai_$classCode.xlsx');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Template nilai kelas $classCode',
      );
    } on ApiException catch (e) {
      if (mounted) AppToast.show(e.message);
    } catch (e) {
      if (mounted) AppToast.show('Gagal mengunduh template.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _onValueChanged(int studentId, String text) {
    if (text.isNotEmpty) {
      final value = int.tryParse(text.trim());
      if (value != null && value >= 0 && value <= 100) {
        setState(() => _errors.remove(studentId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cls = ref.watch(selectedClassProvider);
    final subjectsAsync = ref.watch(classSubjectsProvider(cls));

    return ScreenScaffold(
      title: 'Input Nilai Massal',
      children: [
        const PeriodSelector(),
        subjectsAsync.when(
          loading: () => const LoadingList(count: 3, height: 56),
          error: (e, _) => ErrorRetry(error: e, onRetry: () => ref.invalidate(classSubjectsProvider(cls))),
          data: (list) {
            final inputtable = [
              for (final s in list)
                if (s.canInput && s.activeComponents.isNotEmpty) s,
            ];
            if (inputtable.isEmpty) {
              return CustomCard(
                child: EmptyState(
                  'Anda belum ditugaskan mengajar mata pelajaran di kelas ini, atau komponen penilaian belum ditetapkan.',
                ),
              );
            }
            final selectedSubject = _subjectId == null
                ? null
                : inputtable.firstWhereOrNull((s) => s.id == _subjectId);
            final selectedComponent = selectedSubject == null || _componentId == null
                ? null
                : selectedSubject.activeComponents.firstWhereOrNull((c) => c.id == _componentId);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _filters(inputtable),
                const SizedBox(height: 16),
                if (selectedComponent != null) ...[
                  _headerCard(selectedSubject!, selectedComponent),
                  _studentTable(),
                  CustomButton(
                    label: _saving ? 'Menyimpan…' : 'Simpan Semua Nilai',
                    expanded: true,
                    onPressed: _saving ? null : _save,
                  ),
                  CustomButton(
                    label: _saving ? 'Mengunggah…' : 'Upload Excel (.xlsx)',
                    variant: ButtonVariant.outline,
                    expanded: true,
                    onPressed: _saving ? null : _uploadExcel,
                  ),
                  CustomButton(
                    label: _saving ? 'Mengunduh…' : 'Download Template Excel',
                    variant: ButtonVariant.outline,
                    expanded: true,
                    onPressed: _saving ? null : _downloadTemplate,
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _filters(List<ClassSubject> subjects) {
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LabeledDropdown<int>(
            label: 'Mata pelajaran',
            value: _subjectId ?? subjects.first.id,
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
          if (_subjectId != null)
            Builder(builder: (context) {
              final components = subjects.firstWhere((s) => s.id == _subjectId).activeComponents;
              return LabeledDropdown<int>(
                key: ValueKey('komponen-$_subjectId'),
                label: 'Komponen penilaian',
                value: _componentId ?? components.first.id,
                items: [for (final c in components) c.id],
                itemLabel: (id) {
                  final c = components.firstWhere((c) => c.id == id);
                  return c.weight != null ? '${c.name} (bobot ${formatScore(c.weight!)})' : c.name;
                },
                onChanged: (v) => setState(() => _componentId = v),
              );
            }),
          LabeledField(
            label: 'Keterangan penilaian (opsional)',
            controller: _assessment,
            hint: 'Mis. Ulangan Harian',
          ),
          LabeledField(
            label: 'Catatan',
            controller: _note,
            maxLines: 2,
          ),
          LabeledField(
            label: 'Tanggal',
            controller: TextEditingController(text: formatDate(_date)),
            readOnly: true,
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (picked != null) setState(() => _date = picked);
            },
          ),
        ],
      ),
    );
  }

  Widget _headerCard(ClassSubject subject, GradeComponent component) {
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(subject.name, style: context.styleBold),
          Text(component.name, style: context.styleMuted),
        ],
      ),
    );
  }

  Widget _studentTable() {
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Daftar Siswa', style: context.styleBold),
          const SizedBox(height: 8),
          for (final s in _students)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(s.name, style: context.styleBody),
                  ),
                  Expanded(
                    flex: 2,
                    child: LabeledField(
                      label: 'Nilai',
                      controller: _controllers[s.id]!,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      error: _errors[s.id],
                      onChanged: (v) => _onValueChanged(s.id, v),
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

extension _FirstWhereOrNull<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final item in this) {
      if (test(item)) return item;
    }
    return null;
  }
}
