import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../navigation/app_router.dart';
import '../../../core/formatters.dart';
import '../navigation/tab_navigation.dart';
import '../../../core/theme.dart';
import 'face_recognition_screen.dart';
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/async_body.dart';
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
                color: context.colors.lavender,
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
                      color: colors.lavender,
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
  var _finishingAttendance = false;

  Future<void> _finishAttendance(String classCode) async {
    if (_finishingAttendance) return;
    setState(() => _finishingAttendance = true);
    String? error;
    try {
      error = await ref
          .read(classDataAsyncProvider(classCode).notifier)
          .finishAttendance();
    } finally {
      if (mounted) setState(() => _finishingAttendance = false);
    }

    if (!mounted) return;
    if (error != null) {
      AppToast.show(error);
      return;
    }
    AppToast.show('Absensi Kelas $classCode selesai.');
    goTab(ref, 0);
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final cls = ref.watch(selectedClassProvider);
    final summary = ref.watch(attendanceSummaryProvider);
    final isWali = ref.watch(isWaliProvider);
    final filter = ref.watch(filterProvider(Scopes.attendance));
    final list = ref.watch(attendanceListProvider);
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

    return ScreenScaffold(
      title: 'Absensi Kelas',
      banner: ref.watch(waliBannerProvider),
      children: [
        _ClassAttendanceHeader(
          classCode: cls,
          studentCount: summary.total,
          date: today,
        ),
        const ClassPill(),
        _AttendanceSummaryCard(summary: summary),
        if (!isWali) ...[
          _AttendanceActionCard(
            icon: Icons.face_retouching_natural_rounded,
            title: 'Face Recognition',
            description: 'Catat kehadiran siswa menggunakan kamera.',
            onTap: () {
              final granted = ref.read(cameraPermissionProvider);
              Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (routeContext) => Theme(
                    data: Theme.of(context),
                    child: FaceRecognitionScreen(
                      startAtPermission: !granted,
                      onManualInput: () =>
                          openManualAttendanceSheet(routeContext, ref),
                    ),
                  ),
                ),
              );
            },
          ),
          _AttendanceActionCard(
            icon: Icons.assignment_turned_in_rounded,
            title: 'Input Absensi Manual',
            description: 'Catat atau perbarui status siswa secara manual.',
            onTap: () => showManualAttendanceSheet(context, ref),
          ),
          _AttendanceFinishButton(
            loading: _finishingAttendance,
            onPressed: _finishingAttendance
                ? null
                : () => showConfirmDialog(
                    context,
                    message: 'Selesaikan absensi Kelas $cls?',
                    confirmLabel: 'Selesaikan',
                    confirmVariant: ButtonVariant.primary,
                    onConfirm: () => _finishAttendance(cls),
                  ),
          ),
          const _AttendanceInformationCard(),
        ],
        Kick('Daftar kehadiran — Kelas $cls', bottom: 6),
        const SearchField(scope: Scopes.attendance, hint: 'Cari nama siswa'),
        FilterChips(
          options: [
            ('all', 'Semua'),
            for (final s in AttendanceStatus.values) (s.code, s.label),
          ],
          selected: filter,
          onSelected: (v) =>
              ref.read(filterProvider(Scopes.attendance).notifier).set(v),
        ),
        CustomCard(
          child: list.isEmpty
              ? const EmptyState('Siswa tidak ditemukan.')
              : RowList(
                  children: [
                    for (final e in list)
                      PersonRow(
                        name: e.student.name,
                        subtitle: e.student.time.isEmpty ? '—' : e.student.time,
                        trailing: StatusBadge.attendance(e.student.status),
                        onTap: () => showManualAttendanceSheet(
                          context,
                          ref,
                          studentIndex: e.index,
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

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
          style: context.styleCaption.copyWith(color: colors.lavender),
        ),
      ],
    );
  }
}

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
