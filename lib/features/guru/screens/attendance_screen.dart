import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../navigation/app_router.dart';
import '../../../core/formatters.dart';
import '../navigation/tab_navigation.dart';
import '../../../core/theme.dart';
import 'attendance_recap_screen.dart';
import 'face_recognition_screen.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/async_body.dart';
import '../../../widgets/avatar.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../../../widgets/form_fields.dart';
import '../../../widgets/status_badge.dart';

const _viewOnlyMessage = 'Wali Kelas hanya dapat melihat.';

class AttendancePickerScreen extends ConsumerStatefulWidget {
  const AttendancePickerScreen({super.key});

  @override
  ConsumerState<AttendancePickerScreen> createState() =>
      _AttendancePickerScreenState();
}

class _AttendancePickerScreenState
    extends ConsumerState<AttendancePickerScreen> {
  final _searchController = TextEditingController();
  var _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final classes = ref.watch(myClassesProvider);
    final isWali = ref.watch(isWaliProvider);
    final summaryAsync = ref.watch(classSummariesProvider);
    final summaries = ref.watch(classSummaryMapProvider);

    if (summaryAsync.isLoading && !summaryAsync.hasValue) {
      return const ScreenScaffold(children: [LoadingList()]);
    }
    if (summaryAsync.hasError && !summaryAsync.hasValue) {
      return ScreenScaffold(
        children: [
          ErrorRetry(
            error: summaryAsync.error!,
            onRetry: () => ref.invalidate(classSummariesProvider),
          ),
        ],
      );
    }
    if (isWali) {
      return _WaliAttendancePicker(classes: classes, summaries: summaries);
    }

    final selectedClass = ref.watch(selectedClassProvider);
    final selectedIsAvailable = classes.contains(selectedClass);
    final query = _query.trim().toLowerCase();
    final filteredClasses = classes
        .where((code) => code.toLowerCase().contains(query))
        .toList();
    final today = ref.watch(todayProvider);

    return ScreenScaffold(
      children: [
        _AttendancePickerHeader(
          onBack: () {
            final navigator = Navigator.of(context);
            if (navigator.canPop()) {
              navigator.pop();
            } else {
              goTab(ref, 0);
            }
          },
        ),
        const SizedBox(height: 12),
        _AttendanceTodayCard(date: today),
        const SizedBox(height: 12),
        _ClassSearchField(
          controller: _searchController,
          onChanged: (value) => setState(() => _query = value),
          onClear: () {
            _searchController.clear();
            setState(() => _query = '');
          },
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Icon(Icons.groups_rounded, color: context.colors.accent, size: 22),
            const SizedBox(width: 9),
            Text('Daftar Kelas', style: context.styleH2),
          ],
        ),
        const SizedBox(height: 10),
        if (classes.isEmpty)
          const _ClassPickerEmptyState(
            title: 'Belum ada kelas tersedia',
            message:
                'Kelas yang ditugaskan kepada akun Anda akan tampil di sini.',
          )
        else if (filteredClasses.isEmpty)
          _ClassPickerEmptyState(
            title: 'Kelas tidak ditemukan',
            message: 'Tidak ada kelas yang cocok dengan “${_query.trim()}”.',
            icon: Icons.search_off_rounded,
          )
        else
          for (final code in filteredClasses)
            _AttendanceClassCard(
              code: code,
              info: summaries[code],
              selected: code == selectedClass,
              onTap: () =>
                  ref.read(selectedClassProvider.notifier).select(code),
            ),
        const SizedBox(height: 4),
        const _AttendancePickerInformation(),
        CustomButton(
          label: 'Lanjutkan',
          icon: Icons.arrow_forward_rounded,
          expanded: true,
          onPressed: selectedIsAvailable
              ? () => pushPage(context, const AttendanceClassScreen())
              : null,
        ),
        const SizedBox(height: 8),
        CustomButton(
          label: 'Lihat Rekap Absensi',
          icon: Icons.bar_chart_rounded,
          variant: ButtonVariant.outline,
          expanded: true,
          onPressed: selectedIsAvailable
              ? () => pushPage(context, const AttendanceRecapScreen())
              : null,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _AttendancePickerHeader extends StatelessWidget {
  const _AttendancePickerHeader({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Kembali',
        onPressed: onBack,
        icon: const Icon(Icons.arrow_back_rounded),
        style: IconButton.styleFrom(
          backgroundColor: context.colors.primarySoft,
          foregroundColor: context.colors.ink,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pilih Kelas', style: context.styleH1),
            const SizedBox(height: 2),
            Text(
              'Pilih kelas yang akan melakukan absensi',
              style: context.styleCaption.copyWith(
                color: context.colors.secondaryInk,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _AttendanceTodayCard extends StatelessWidget {
  const _AttendanceTodayCard({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return CustomCard(
      dark: true,
      margin: EdgeInsets.zero,
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: colors.primarySoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.fact_check_rounded,
              color: colors.accent,
              size: 25,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Absensi Hari Ini', style: context.styleBold),
                const SizedBox(height: 3),
                Text(formatFullDate(date), style: context.styleCaption),
              ],
            ),
          ),
          Container(width: 1, height: 38, color: colors.si),
          const SizedBox(width: 12),
          Icon(Icons.calendar_month_rounded, color: colors.accent, size: 26),
        ],
      ),
    );
  }
}

class _ClassSearchField extends StatelessWidget {
  const _ClassSearchField({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    textInputAction: TextInputAction.search,
    style: context.styleBody,
    decoration: InputDecoration(
      hintText: 'Cari kelas...',
      prefixIcon: Icon(Icons.search_rounded, color: context.colors.accent),
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Hapus pencarian',
              onPressed: onClear,
              icon: const Icon(Icons.close_rounded),
            ),
      filled: true,
      fillColor: context.colors.su,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: context.colors.si),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: context.colors.si),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: context.colors.accent, width: 1.5),
      ),
    ),
  );
}

class _AttendanceClassCard extends StatelessWidget {
  const _AttendanceClassCard({
    required this.code,
    required this.info,
    required this.selected,
    required this.onTap,
  });

  final String code;
  final ClassInfo? info;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return CustomCard(
      onTap: onTap,
      dark: selected,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colors.primarySoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(Icons.groups_rounded, color: colors.accent, size: 26),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Kelas $code', style: context.styleBold),
                if (info != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${info!.studentCount} siswa  •  '
                    '${info!.attendancePercent}% hadir',
                    style: context.styleCaption.copyWith(
                      color: colors.secondaryInk,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            selected
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            color: selected ? colors.accent : colors.st,
            size: 26,
          ),
        ],
      ),
    );
  }
}

class _ClassPickerEmptyState extends StatelessWidget {
  const _ClassPickerEmptyState({
    required this.title,
    required this.message,
    this.icon = Icons.groups_outlined,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => CustomCard(
    child: Column(
      children: [
        Icon(icon, size: 38, color: context.colors.accent),
        const SizedBox(height: 10),
        Text(title, textAlign: TextAlign.center, style: context.styleBold),
        const SizedBox(height: 4),
        Text(message, textAlign: TextAlign.center, style: context.styleCaption),
      ],
    ),
  );
}

class _AttendancePickerInformation extends StatelessWidget {
  const _AttendancePickerInformation();

  @override
  Widget build(BuildContext context) => CustomCard(
    dark: true,
    margin: const EdgeInsets.only(top: 6, bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_rounded, color: context.colors.accent, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Informasi', style: context.styleMedium),
              const SizedBox(height: 4),
              Text(
                'Pilih kelas yang sesuai untuk melakukan absensi siswa.',
                style: context.styleCaption,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _WaliAttendancePicker extends ConsumerWidget {
  const _WaliAttendancePicker({required this.classes, required this.summaries});

  final List<String> classes;
  final Map<String, ClassInfo> summaries;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ScreenScaffold(
    children: [
      Text('Pilih Kelas', style: context.styleH1),
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          'Pilih kelas yang akan melakukan absensi.',
          style: context.styleMuted,
        ),
      ),
      CustomCard(
        child: RowList(
          children: [
            for (final code in classes)
              InkWell(
                onTap: () {
                  ref.read(selectedClassProvider.notifier).select(code);
                  pushPage(context, const AttendanceClassScreen());
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Kelas $code', style: context.styleBold),
                              if (summaries[code] != null)
                                Text(
                                  '${summaries[code]!.studentCount} siswa',
                                  style: context.styleCaption,
                                ),
                            ],
                          ),
                        ),
                        if (summaries[code] != null)
                          Text(
                            '${summaries[code]!.attendancePercent}% hadir',
                            style: context.styleBold,
                          ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: context.colors.ink,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class AttendanceClassScreen extends ConsumerStatefulWidget {
  const AttendanceClassScreen({super.key});

  @override
  ConsumerState<AttendanceClassScreen> createState() =>
      _AttendanceClassScreenState();
}

class _AttendanceClassScreenState extends ConsumerState<AttendanceClassScreen> {
  final _searchController = TextEditingController();
  final Map<int, AttendanceStatus> _draftStatuses = {};
  final Map<int, String> _draftNotes = {};
  final Set<int> _expandedNotes = {};
  var _query = '';
  var _filter = 'all';
  var _saving = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  AttendanceStatus _statusFor(Student student) =>
      _draftStatuses[student.id] ?? student.status;

  bool _isRecorded(Student student) =>
      _draftStatuses.containsKey(student.id) || student.isAttendanceRecorded;

  void _setStatus(Student student, AttendanceStatus status) {
    setState(() => _draftStatuses[student.id] = status);
  }

  void _markUnrecordedPresent(List<Student> students) {
    final ids = [
      for (final student in students)
        if (!student.isAttendanceRecorded &&
            !_draftStatuses.containsKey(student.id))
          student.id,
    ];
    if (ids.isEmpty) {
      AppToast.show('Semua siswa sudah memiliki status kehadiran.');
      return;
    }

    showConfirmDialog(
      context,
      message:
          'Tandai ${ids.length} siswa yang belum diabsen menjadi Hadir?\nStatus yang sudah ada tidak akan diubah.',
      confirmLabel: 'Tandai Hadir',
      confirmVariant: ButtonVariant.primary,
      onConfirm: () => setState(() {
        for (final id in ids) {
          _draftStatuses[id] = AttendanceStatus.hadir;
        }
      }),
    );
  }

  Future<void> _save(String classCode) async {
    if (_saving || _draftStatuses.isEmpty) return;
    final counts = <AttendanceStatus, int>{
      for (final status in AttendanceStatus.values) status: 0,
    };
    for (final status in _draftStatuses.values) {
      counts[status] = counts[status]! + 1;
    }
    final summary = AttendanceStatus.values
        .where((status) => counts[status]! > 0)
        .map((status) => '${counts[status]} ${status.label}')
        .join(', ');

    await showConfirmDialog(
      context,
      message: 'Simpan perubahan absensi?\n$summary',
      confirmLabel: 'Simpan',
      confirmVariant: ButtonVariant.primary,
      onConfirm: () async {
        if (_saving) return;
        setState(() => _saving = true);
        final error = await ref
            .read(classDataAsyncProvider(classCode).notifier)
            .setStatuses(_draftStatuses, notes: _draftNotes);
        if (!mounted) return;
        setState(() => _saving = false);
        if (error != null) {
          AppToast.show(error);
          return;
        }
        setState(() {
          _draftStatuses.clear();
          _draftNotes.clear();
          _expandedNotes.clear();
        });
        AppToast.show('Absensi berhasil disimpan.');
      },
    );
  }

  void _openStatusPicker(Student student) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: context.colors.su,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: sheetContext.colors.si,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(student.name, style: sheetContext.styleH2),
              Text('Pilih status kehadiran', style: sheetContext.styleCaption),
              const SizedBox(height: 14),
              for (final status in AttendanceStatus.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _StatusOption(
                    status: status,
                    selected: _statusFor(student) == status,
                    onTap: () {
                      _setStatus(student, status);
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final cls = ref.watch(selectedClassProvider);
    final students = ref.watch(studentsProvider);
    final isWali = ref.watch(isWaliProvider);
    final async = ref.watch(currentClassAsyncProvider);
    final today = ref.watch(todayProvider);

    if (async.isLoading && !async.hasValue) {
      return const ScreenScaffold(
        title: 'Absensi Kelas',
        children: [LoadingList()],
      );
    }
    if (async.hasError && !async.hasValue) {
      return ScreenScaffold(
        title: 'Absensi Kelas',
        children: [
          ErrorRetry(
            error: async.error!,
            onRetry: () => ref.invalidate(classDataAsyncProvider(cls)),
          ),
        ],
      );
    }

    final summary = AttendanceSummary.fromStudents([
      for (final student in students)
        student.copyWith(
          status: _statusFor(student),
          isAttendanceRecorded: _isRecorded(student),
        ),
    ]);
    final filtered = [
      for (final student in students)
        if (student.name.toLowerCase().contains(_query.toLowerCase()) &&
            (_filter == 'all' ||
                (_filter == 'unrecorded'
                    ? !_isRecorded(student)
                    : _isRecorded(student) &&
                          _statusFor(student).code == _filter)))
          student,
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                children: [
                  _QuickAttendanceHeader(
                    classCode: cls,
                    date: today,
                    onBack: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(height: 14),
                  _QuickAttendanceSummary(summary: summary),
                  const SizedBox(height: 12),
                  if (!isWali)
                    _QuickAttendanceActions(
                      onMarkAll: () => _markUnrecordedPresent(students),
                      onFaceRecognition: () {
                        final granted = ref.read(cameraPermissionProvider);
                        Navigator.of(context, rootNavigator: true).push(
                          MaterialPageRoute<void>(
                            builder: (routeContext) => Theme(
                              data: Theme.of(context),
                              child: FaceRecognitionScreen(
                                startAtPermission: !granted,
                                onManualInput: () async =>
                                    Navigator.of(routeContext).pop(),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  const SizedBox(height: 14),
                  _AttendanceSearchField(
                    controller: _searchController,
                    onChanged: (value) => setState(() => _query = value),
                    onClear: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                  ),
                  const SizedBox(height: 12),
                  _AttendanceFilterBar(
                    selected: _filter,
                    onSelected: (value) => setState(() => _filter = value),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '${filtered.length} dari ${students.length} siswa',
                    style: context.styleCaption,
                  ),
                  const SizedBox(height: 8),
                  if (filtered.isEmpty)
                    const EmptyState('Siswa tidak ditemukan.')
                  else
                    for (final student in filtered)
                      _QuickAttendanceStudentCard(
                        student: student,
                        status: _statusFor(student),
                        recorded: _isRecorded(student),
                        noteExpanded: _expandedNotes.contains(student.id),
                        note: _draftNotes[student.id] ?? '',
                        onStatusTap: () => _openStatusPicker(student),
                        onNoteTap: () => setState(() {
                          if (_expandedNotes.contains(student.id)) {
                            _expandedNotes.remove(student.id);
                          } else {
                            _expandedNotes.add(student.id);
                          }
                        }),
                        onNoteChanged: (value) =>
                            _draftNotes[student.id] = value,
                      ),
                ],
              ),
            ),
            if (!isWali)
              _QuickSaveBar(
                saving: _saving,
                hasChanges: _draftStatuses.isNotEmpty,
                changedCount: _draftStatuses.length,
                onSave: () => _save(cls),
              ),
          ],
        ),
      ),
    );
  }
}

// ignore: unused_element
class _ClassAttendanceHeader extends StatelessWidget {
  const _ClassAttendanceHeader({
    required this.classCode,
    required this.studentCount,
    required this.date,
  });

  final String classCode;
  final int studentCount;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return CustomCard(
      dark: true,
      margin: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              Icons.groups_rounded,
              color: colors.onPrimary,
              size: 30,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Kelas $classCode', style: context.styleH2),
                const SizedBox(height: 4),
                Text('$studentCount siswa', style: context.styleCaption),
              ],
            ),
          ),
          Container(width: 1, height: 42, color: colors.si),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.success.withAlpha(35),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: colors.success,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Hari Ini',
                      style: context.styleCaption.copyWith(
                        color: colors.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              Text(formatDate(date), style: context.styleCaption),
            ],
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _AttendanceSummaryCard extends StatelessWidget {
  const _AttendanceSummaryCard({required this.summary});

  final AttendanceSummary summary;

  @override
  Widget build(BuildContext context) => CustomCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.equalizer_rounded, color: context.colors.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Ringkasan Kehadiran',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.styleH2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = (constraints.maxWidth - 16) / 3;
            return Wrap(
              spacing: 8,
              runSpacing: 14,
              children: [
                for (final status in AttendanceStatus.values)
                  SizedBox(
                    width: itemWidth,
                    child: _AttendanceStatusItem(
                      status: status,
                      count: summary.countOf(status),
                      percent: summary.total == 0
                          ? null
                          : (summary.countOf(status) / summary.total * 100)
                                .round(),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        ProgressBar(percent: summary.percent, topMargin: 0),
        const SizedBox(height: 6),
        Text(
          '${summary.percent}% kehadiran tercatat',
          style: context.styleCaption,
        ),
      ],
    ),
  );
}

class _AttendanceStatusItem extends StatelessWidget {
  const _AttendanceStatusItem({
    required this.status,
    required this.count,
    required this.percent,
  });

  final AttendanceStatus status;
  final int count;
  final int? percent;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final statusColor = switch (status) {
      AttendanceStatus.hadir => colors.success,
      AttendanceStatus.terlambat => colors.amber,
      AttendanceStatus.izin => colors.info,
      AttendanceStatus.sakit => colors.danger,
      AttendanceStatus.alpa => colors.accent,
    };
    return Column(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
          child: Icon(status.icon, size: 17, color: colors.onPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          status.label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: context.styleCaption,
        ),
        const SizedBox(height: 2),
        Text('$count', style: context.styleNum),
        Text(
          percent == null ? '—' : '($percent%)',
          style: context.styleCaption.copyWith(color: colors.secondaryInk),
        ),
      ],
    );
  }
}

// ignore: unused_element
class _AttendanceActionCard extends StatelessWidget {
  const _AttendanceActionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return CustomCard(
      dark: true,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: colors.primarySoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, size: 27, color: colors.accent),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.styleH2),
                const SizedBox(height: 3),
                Text(description, style: context.styleCaption),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colors.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.arrow_forward_rounded,
              color: colors.onPrimary,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _AttendanceFinishButton extends StatelessWidget {
  const _AttendanceFinishButton({
    required this.loading,
    required this.onPressed,
  });

  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [colors.primary, colors.accent]),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: colors.primary.withAlpha(55),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onPressed,
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading)
                    SizedBox(
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.onPrimary,
                      ),
                    )
                  else
                    Icon(Icons.check_circle_rounded, color: colors.onPrimary),
                  const SizedBox(width: 9),
                  Text(
                    loading ? 'Menyimpan...' : 'Selesaikan Absensi',
                    style: context.styleBold.copyWith(color: colors.onPrimary),
                  ),
                  if (MediaQuery.sizeOf(context).width >= 380) ...[
                    const SizedBox(width: 9),
                    Icon(Icons.chevron_right_rounded, color: colors.onPrimary),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ignore: unused_element
class _AttendanceInformationCard extends StatelessWidget {
  const _AttendanceInformationCard();

  @override
  Widget build(BuildContext context) => CustomCard(
    dark: true,
    margin: const EdgeInsets.only(bottom: 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_rounded, color: context.colors.accent, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Informasi', style: context.styleMedium),
              const SizedBox(height: 4),
              Text(
                'Pastikan semua siswa sudah tercatat kehadirannya sebelum menyelesaikan absensi.',
                style: context.styleCaption,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

void showManualAttendanceSheet(
  BuildContext context,
  WidgetRef ref, {
  int? studentIndex,
}) {
  unawaited(
    openManualAttendanceSheet(context, ref, studentIndex: studentIndex),
  );
}

Future<void> openManualAttendanceSheet(
  BuildContext context,
  WidgetRef ref, {
  int? studentIndex,
}) async {
  if (ref.read(isWaliProvider)) {
    AppToast.show(_viewOnlyMessage);
    return;
  }
  await showAppSheet<void>(
    context,
    builder: (_) => _ManualAttendanceSheet(initialIndex: studentIndex),
  );
}

class _ManualAttendanceSheet extends ConsumerStatefulWidget {
  const _ManualAttendanceSheet({this.initialIndex});

  final int? initialIndex;

  @override
  ConsumerState<_ManualAttendanceSheet> createState() =>
      _ManualAttendanceSheetState();
}

class _ManualAttendanceSheetState
    extends ConsumerState<_ManualAttendanceSheet> {
  late int _index = widget.initialIndex ?? 0;
  final _note = TextEditingController();

  var _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(AttendanceStatus status) async {
    final cls = ref.read(selectedClassProvider);
    final student = ref.read(studentsProvider)[_index];
    setState(() => _saving = true);
    final error = await ref
        .read(classDataAsyncProvider(cls).notifier)
        .setStatus(student.id, status, note: _note.text.trim());
    if (!mounted) return;
    if (error != null) {
      setState(() => _saving = false);
      AppToast.show(error);
      return;
    }
    Navigator.of(context).pop();
    AppToast.show('Absensi berhasil dicatat.');
  }

  @override
  Widget build(BuildContext context) {
    final students = ref.watch(studentsProvider);
    final statuses = AttendanceStatus.values;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.initialIndex == null ? 'Input Manual' : 'Ubah Status',
                style: context.styleH2,
              ),
            ),
            IconButton(
              tooltip: 'Tutup',
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        Text(
          'Pilih siswa lalu ketuk status. Langsung tersimpan.',
          style: context.styleCaption,
        ),
        LabeledDropdown<int>(
          label: 'Pilih siswa',
          value: _index,
          items: [for (var i = 0; i < students.length; i++) i],
          itemLabel: (i) => students[i].name,
          onChanged: (v) => setState(() => _index = v),
        ),
        LabeledField(
          label: 'Catatan (opsional)',
          controller: _note,
          maxLines: 2,
        ),
        const FieldLabel('Status'),
        TwoColumnGrid(
          spacing: 8,
          children: [
            for (final s in statuses)
              CustomButton(
                label: s.label,
                icon: s.icon,
                variant: ButtonVariant.outline,
                expanded: true,
                onPressed: _saving ? null : () => _save(s),
              ),
          ],
        ),
      ],
    );
  }
}

class _QuickAttendanceHeader extends StatelessWidget {
  const _QuickAttendanceHeader({
    required this.classCode,
    required this.date,
    required this.onBack,
  });

  final String classCode;
  final DateTime date;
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
              Text(
                'Input Absensi Manual',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.styleH1Small,
              ),
              const SizedBox(height: 3),
              Text(
                'Kelas $classCode · ${formatFullDate(date)}',
                style: context.styleCaption.copyWith(color: colors.secondaryInk),
              ),
            ],
          ),
        ),
        Icon(Icons.calendar_month_rounded, color: colors.accent, size: 25),
      ],
    );
  }
}

class _QuickAttendanceSummary extends StatelessWidget {
  const _QuickAttendanceSummary({required this.summary});

  final AttendanceSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primarySoft, colors.su],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.accent.withAlpha(100)),
        boxShadow: [
          BoxShadow(
            color: colors.primary.withAlpha(35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  Icons.groups_rounded,
                  color: colors.onPrimary,
                  size: 27,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ringkasan Kehadiran', style: context.styleBold),
                    Text('${summary.total} siswa', style: context.styleCaption),
                  ],
                ),
              ),
              _AttendancePercentRing(percent: summary.percent),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _SummaryMetric(
                  label: 'Sudah diabsen',
                  value: summary.total - summary.unrecorded,
                  color: colors.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SummaryMetric(
                  label: 'Belum diabsen',
                  value: summary.unrecorded,
                  color: colors.amber,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SummaryMetric(
                  label: 'Hadir',
                  value: summary.present,
                  color: colors.success,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AttendancePercentRing extends StatelessWidget {
  const _AttendancePercentRing({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      width: 64,
      height: 64,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.square(
            dimension: 64,
            child: CircularProgressIndicator(
              value: percent / 100,
              strokeWidth: 7,
              backgroundColor: colors.si,
              color: colors.success,
            ),
          ),
          Text(
            '$percent%',
            style: context.styleBold.copyWith(color: colors.ink, fontSize: 16),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    decoration: BoxDecoration(
      color: context.colors.su.withAlpha(180),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: color.withAlpha(75)),
    ),
    child: Column(
      children: [
        Text('$value', style: context.styleH2.copyWith(color: color)),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: context.styleCaption.copyWith(fontSize: 11),
        ),
      ],
    ),
  );
}

class _QuickAttendanceActions extends StatelessWidget {
  const _QuickAttendanceActions({
    required this.onMarkAll,
    required this.onFaceRecognition,
  });

  final VoidCallback onMarkAll;
  final VoidCallback onFaceRecognition;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: CustomButton(
          label: 'Tandai Semua Hadir',
          icon: Icons.done_all_rounded,
          expanded: true,
          onPressed: onMarkAll,
        ),
      ),
      const SizedBox(width: 8),
      IconButton(
        tooltip: 'Face Recognition',
        onPressed: onFaceRecognition,
        icon: const Icon(Icons.face_retouching_natural_rounded),
        style: IconButton.styleFrom(
          minimumSize: const Size(46, 46),
          backgroundColor: context.colors.primarySoft,
          foregroundColor: context.colors.accent,
        ),
      ),
    ],
  );
}

class _AttendanceSearchField extends StatelessWidget {
  const _AttendanceSearchField({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    textInputAction: TextInputAction.search,
    style: context.styleBody,
    decoration: InputDecoration(
      hintText: 'Cari nama siswa...',
      prefixIcon: Icon(Icons.search_rounded, color: context.colors.accent),
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Hapus pencarian',
              onPressed: onClear,
              icon: const Icon(Icons.close_rounded),
            ),
      filled: true,
      fillColor: context.colors.su,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: context.colors.si),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: context.colors.si),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: context.colors.accent, width: 1.5),
      ),
    ),
  );
}

class _AttendanceFilterBar extends StatelessWidget {
  const _AttendanceFilterBar({
    required this.selected,
    required this.onSelected,
  });

  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final item in [
          ('all', 'Semua', Icons.groups_rounded),
          ('unrecorded', 'Belum Diabsen', Icons.pending_outlined),
          ...[
            for (final status in AttendanceStatus.values)
              (status.code, status.label, status.icon),
          ],
        ])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _FilterChip(
              label: item.$2,
              icon: item.$3,
              selected: selected == item.$1,
              onTap: () => onSelected(item.$1),
            ),
          ),
      ],
    ),
  );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: selected ? colors.primary : colors.su,
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: selected ? colors.primary : colors.si),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? colors.onPrimary : colors.secondaryInk,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: context.styleCaption.copyWith(
                  color: selected ? colors.onPrimary : colors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAttendanceStudentCard extends StatelessWidget {
  const _QuickAttendanceStudentCard({
    required this.student,
    required this.status,
    required this.recorded,
    required this.noteExpanded,
    required this.note,
    required this.onStatusTap,
    required this.onNoteTap,
    required this.onNoteChanged,
  });

  final Student student;
  final AttendanceStatus status;
  final bool recorded;
  final bool noteExpanded;
  final String note;
  final VoidCallback onStatusTap;
  final VoidCallback onNoteTap;
  final ValueChanged<String> onNoteChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final statusColor = _attendanceStatusColor(colors, status);
    return Container(
      key: ValueKey('attendance-${student.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colors.su,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: recorded ? colors.si : colors.amber.withAlpha(140),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Avatar(name: student.name, size: 46, fontSize: 14),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        student.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.styleBold,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        recorded
                            ? (student.time.isEmpty
                                  ? 'Status tersimpan'
                                  : 'Masuk ${student.time}')
                            : 'Belum diabsen',
                        style: context.styleCaption.copyWith(
                          color: recorded ? colors.st : colors.amber,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: onStatusTap,
                  borderRadius: BorderRadius.circular(99),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 42),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withAlpha(35),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: statusColor.withAlpha(150)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(status.icon, size: 17, color: statusColor),
                        const SizedBox(width: 6),
                        Text(
                          recorded ? status.label : 'Pilih',
                          style: context.styleCaption.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: statusColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onNoteTap,
                icon: Icon(
                  noteExpanded
                      ? Icons.expand_less_rounded
                      : Icons.note_add_outlined,
                  size: 18,
                ),
                label: Text(
                  noteExpanded
                      ? 'Tutup catatan'
                      : (note.isEmpty ? 'Tambah catatan' : 'Edit catatan'),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: colors.secondaryInk,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
            if (noteExpanded) ...[
              const SizedBox(height: 4),
              TextFormField(
                initialValue: note,
                onChanged: onNoteChanged,
                maxLength: 100,
                maxLines: 2,
                style: context.styleBody,
                decoration: InputDecoration(
                  hintText: 'Catatan opsional...',
                  filled: true,
                  fillColor: colors.mi,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusOption extends StatelessWidget {
  const _StatusOption({
    required this.status,
    required this.selected,
    required this.onTap,
  });

  final AttendanceStatus status;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = _attendanceStatusColor(context.colors, status);
    return Material(
      color: selected ? color.withAlpha(35) : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? color : context.colors.si),
          ),
          child: Row(
            children: [
              Icon(status.icon, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  status.label,
                  style: context.styleBold.copyWith(color: color),
                ),
              ),
              if (selected) Icon(Icons.check_circle_rounded, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickSaveBar extends StatelessWidget {
  const _QuickSaveBar({
    required this.saving,
    required this.hasChanges,
    required this.changedCount,
    required this.onSave,
  });

  final bool saving;
  final bool hasChanges;
  final int changedCount;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.fo,
      border: Border(top: BorderSide(color: context.colors.si)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: CustomButton(
          label: saving
              ? 'Menyimpan...'
              : hasChanges
              ? 'Simpan Absensi ($changedCount)'
              : 'Simpan Absensi',
          icon: saving ? Icons.hourglass_top_rounded : Icons.save_rounded,
          expanded: true,
          onPressed: saving || !hasChanges ? null : onSave,
        ),
      ),
    ),
  );
}

Color _attendanceStatusColor(AppColors colors, AttendanceStatus status) =>
    switch (status) {
      AttendanceStatus.hadir => colors.success,
      AttendanceStatus.terlambat => colors.amber,
      AttendanceStatus.izin => colors.info,
      AttendanceStatus.sakit => colors.danger.withAlpha(220),
      AttendanceStatus.alpa => colors.danger,
    };
