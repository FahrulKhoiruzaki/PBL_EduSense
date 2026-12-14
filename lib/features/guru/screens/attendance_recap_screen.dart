import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/formatters.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme.dart';
import '../../../features/orang_tua/data/parent_models.dart'
    show HistoryItem, HistoryKind;
import '../../../models/app_models.dart';
import '../../../providers/app_providers.dart';
import '../../../repositories/guru_repository.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/avatar.dart';
import '../../../widgets/axis_chart.dart';
import '../../../widgets/common_widgets.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_card.dart';
import '../../../widgets/status_badge.dart';

enum _RecapPeriod { harian, mingguan, bulanan }

class AttendanceRecapScreen extends ConsumerStatefulWidget {
  const AttendanceRecapScreen({super.key});

  @override
  ConsumerState<AttendanceRecapScreen> createState() =>
      _AttendanceRecapScreenState();
}

class _AttendanceRecapScreenState extends ConsumerState<AttendanceRecapScreen> {
  final _searchController = TextEditingController();
  var _period = _RecapPeriod.harian;
  var _filter = 'all';
  var _query = '';
  var _exporting = false;
  late DateTime _date;
  late DateTime _appliedDate;

  @override
  void initState() {
    super.initState();
    _date = ref.read(todayProvider);
    _appliedDate = _date;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: ref.read(todayProvider),
      helpText: 'Pilih tanggal rekap',
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  void _applyFilter() {
    setState(() => _appliedDate = _date);
  }

  Future<void> _chooseRecap(String classCode) async {
    final part = await showAppSheet<AttendanceRecapPart>(
      context,
      builder: (_) => _RecapExportSheet(date: _appliedDate),
    );
    if (part == null || !mounted) return;
    await _downloadRecap(classCode, part);
  }

  Future<void> _downloadRecap(
    String classCode,
    AttendanceRecapPart part,
  ) async {
    setState(() => _exporting = true);
    try {
      final bytes = await ref
          .read(guruRepositoryProvider)
          .downloadAttendanceRecap(
            classCode,
            date: _appliedDate,
            part: part,
          );
      final tempDir = await getTemporaryDirectory();
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}'
        'rekap_${part.wire}_${classCode}_${isoDate(_appliedDate)}.xlsx',
      );
      await file.writeAsBytes(bytes);
      await Share.shareXFiles([XFile(file.path)], text: _shareText(part, classCode));
    } on ApiException catch (e) {
      if (mounted) AppToast.show(e.message);
    } catch (_) {
      if (mounted) AppToast.show('Gagal mengunduh rekap.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _shareText(AttendanceRecapPart part, String classCode) =>
      switch (part) {
        AttendanceRecapPart.absensi =>
          'Rekap absensi kelas $classCode ${formatDate(_appliedDate)}',
        AttendanceRecapPart.akurasi =>
          'Log pemindaian wajah kelas $classCode (semua sesi uji)',
        AttendanceRecapPart.lengkap =>
          'Rekap absensi dan log pemindaian kelas $classCode '
              '(${formatDate(_appliedDate)})',
      };

  @override
  Widget build(BuildContext context) {
    final classCode = ref.watch(selectedClassProvider);
    final classes = ref.watch(myClassesProvider);
    final data = ref.watch(currentClassDataProvider);
    final summary = AttendanceSummary.fromStudents(data.students);
    final today = ref.watch(todayProvider);
    final period = data.period;
    final isToday = _sameDay(_appliedDate, today);
    final weeklyPoints = weeklyChartPoints(data.trendPoints.attendance);

    final filteredStudents = [
      for (final student in data.students)
        if (student.name.toLowerCase().contains(_query.toLowerCase()) &&
            (_filter == 'all' ||
                (_filter == 'unrecorded'
                    ? !student.isAttendanceRecorded
                    : student.isAttendanceRecorded &&
                          student.status.code == _filter)))
          student,
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          children: [
            _RecapHeader(
              classCode: classCode,
              periodLabel: period?.label ?? 'Periode belum ditetapkan',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(height: 16),
            _PeriodTabs(
              selected: _period,
              onSelected: (value) => setState(() => _period = value),
            ),
            const SizedBox(height: 12),
            _RecapFilters(
              classes: classes,
              selectedClass: classCode,
              date: _date,
              onClassChanged: (value) {
                if (value != null) {
                  ref.read(selectedClassProvider.notifier).select(value);
                }
              },
              onDateTap: _pickDate,
              onApply: _applyFilter,
            ),
            const SizedBox(height: 12),
            CustomButton(
              label: _exporting ? 'Menyiapkan...' : 'Unduh Rekap Excel',
              icon: Icons.download_rounded,
              expanded: true,
              variant: ButtonVariant.outline,
              onPressed: _exporting || classes.isEmpty
                  ? null
                  : () => _chooseRecap(classCode),
            ),
            const SizedBox(height: 16),
            if (_period == _RecapPeriod.harian && isToday)
              _DailyRecap(
                summary: summary,
                isToday: isToday,
                date: _appliedDate,
              )
            else if (_period == _RecapPeriod.harian)
              const _UnavailableRecap(
                title: 'Rekap tanggal ini belum tersedia',
                message:
                    'Backend saat ini hanya menyediakan status absensi hari ini. '
                    'Pilih tanggal hari ini untuk melihat ringkasan aktual.',
              )
            else if (_period == _RecapPeriod.mingguan)
              _WeeklyRecap(points: weeklyPoints)
            else
              const _UnavailableRecap(
                title: 'Rekap bulanan belum tersedia',
                message:
                    'Backend saat ini belum menyediakan rekap absensi bulanan. '
                    'Gunakan filter harian atau mingguan untuk melihat data aktual.',
              ),
            if (_period == _RecapPeriod.harian && isToday) ...[
              const SizedBox(height: 16),
              _AttendanceStatistics(summary: summary),
            ],
            const SizedBox(height: 16),
            if (_period == _RecapPeriod.mingguan)
              _AttendanceTrend(points: weeklyPoints)
            else if (_period == _RecapPeriod.bulanan)
              const _UnavailableRecap(
                title: 'Tren bulanan belum tersedia',
                message:
                    'Data tren 30 hari belum disediakan oleh backend saat ini.',
              )
            else
              const _UnavailableRecap(
                title: 'Tren harian belum tersedia',
                message:
                    'Backend saat ini menyediakan tren absensi mingguan, bukan '
                    'seri harian 7 hari.',
              ),
            const SizedBox(height: 16),
            _AttendanceDetailSection(
              students: filteredStudents,
              total: data.students.length,
              searchController: _searchController,
              filter: _filter,
              isToday: isToday,
              onSearchChanged: (value) => setState(() => _query = value),
              onClearSearch: () {
                _searchController.clear();
                setState(() => _query = '');
              },
              onFilterChanged: (value) => setState(() => _filter = value),
              onStudentTap: (student) =>
                  _showStudentHistory(context, classCode, student),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showStudentHistory(
    BuildContext context,
    String classCode,
    Student student,
  ) async {
    final repository = ref.read(guruRepositoryProvider);
    List<HistoryItem> history;
    try {
      history = await repository.fetchStudentHistory(classCode, student.id);
    } on ApiException catch (error) {
      AppToast.show(error.message);
      return;
    }
    if (!context.mounted) return;
    await showAppSheet<void>(
      context,
      builder: (_) => _StudentHistorySheet(student: student, history: history),
    );
  }
}

class _StudentHistorySheet extends StatelessWidget {
  const _StudentHistorySheet({required this.student, required this.history});

  final Student student;
  final List<HistoryItem> history;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          Avatar(name: student.name, size: 48, fontSize: 14),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(student.name, style: context.styleH2),
                Text('Riwayat kehadiran', style: context.styleCaption),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Tutup',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      const SizedBox(height: 14),
      if ([
        for (final item in history)
          if (item.kind == HistoryKind.kehadiran) item,
      ].isEmpty)
        const EmptyState('Belum ada riwayat kehadiran selain Hadir.')
      else
        Column(
          children: [
            for (final item in history)
              if (item.kind == HistoryKind.kehadiran) _HistoryRow(item: item),
          ],
        ),
    ],
  );
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

class _RecapExportSheet extends StatelessWidget {
  const _RecapExportSheet({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          Expanded(child: Text('Unduh Rekap Excel', style: context.styleH2)),
          IconButton(
            tooltip: 'Tutup',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      Text('Pilih isi berkas yang ingin diunduh.', style: context.styleCaption),
      const SizedBox(height: 14),
      _RecapExportOption(
        part: AttendanceRecapPart.absensi,
        icon: Icons.fact_check_rounded,
        title: 'Rekap kehadiran',
        subtitle: 'Status absensi tanggal ${formatDate(date)} saja.',
      ),
      const SizedBox(height: 10),
      _RecapExportOption(
        part: AttendanceRecapPart.akurasi,
        icon: Icons.insights_rounded,
        title: 'Rekap akurasi',
        subtitle: 'Log semua percobaan pindai kelas ini, tidak terikat tanggal.',
      ),
      const SizedBox(height: 10),
      _RecapExportOption(
        part: AttendanceRecapPart.lengkap,
        icon: Icons.merge_type_rounded,
        title: 'Keduanya',
        subtitle: 'Kehadiran dan log pemindaian dalam satu berkas.',
      ),
    ],
  );
}

class _RecapExportOption extends StatelessWidget {
  const _RecapExportOption({
    required this.part,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final AttendanceRecapPart part;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      key: ValueKey('recap-export-${part.wire}'),
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).pop(part),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.su,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.si),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.accent.withAlpha(45),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: colors.accent, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.styleBold),
                  const SizedBox(height: 2),
                  Text(subtitle, style: context.styleCaption),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: colors.st, size: 19),
          ],
        ),
      ),
    );
  }
}

class _RecapHeader extends StatelessWidget {
  const _RecapHeader({
    required this.classCode,
    required this.periodLabel,
    required this.onBack,
  });

  final String classCode;
  final String periodLabel;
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
              Text('Rekap Absensi', style: context.styleH1Small),
              const SizedBox(height: 3),
              Text(
                'Kelas $classCode · $periodLabel',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.styleCaption.copyWith(color: colors.secondaryInk),
              ),
            ],
          ),
        ),
        Icon(Icons.bar_chart_rounded, color: colors.accent, size: 28),
      ],
    );
  }
}

class _PeriodTabs extends StatelessWidget {
  const _PeriodTabs({required this.selected, required this.onSelected});

  final _RecapPeriod selected;
  final ValueChanged<_RecapPeriod> onSelected;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final period in _RecapPeriod.values)
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              right: period == _RecapPeriod.bulanan ? 0 : 8,
            ),
            child: CustomButton(
              label: switch (period) {
                _RecapPeriod.harian => 'Harian',
                _RecapPeriod.mingguan => 'Mingguan',
                _RecapPeriod.bulanan => 'Bulanan',
              },
              icon: switch (period) {
                _RecapPeriod.harian => Icons.today_rounded,
                _RecapPeriod.mingguan => Icons.date_range_rounded,
                _RecapPeriod.bulanan => Icons.calendar_month_rounded,
              },
              compact: true,
              expanded: true,
              variant: selected == period
                  ? ButtonVariant.primary
                  : ButtonVariant.outline,
              onPressed: () => onSelected(period),
            ),
          ),
        ),
    ],
  );
}

class _RecapFilters extends StatelessWidget {
  const _RecapFilters({
    required this.classes,
    required this.selectedClass,
    required this.date,
    required this.onClassChanged,
    required this.onDateTap,
    required this.onApply,
  });

  final List<String> classes;
  final String selectedClass;
  final DateTime date;
  final ValueChanged<String?> onClassChanged;
  final VoidCallback onDateTap;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) => CustomCard(
    dark: true,
    margin: EdgeInsets.zero,
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _FilterField(
                label: 'Kelas',
                icon: Icons.school_rounded,
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: classes.contains(selectedClass)
                        ? selectedClass
                        : null,
                    isExpanded: true,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    items: [
                      for (final code in classes)
                        DropdownMenuItem(value: code, child: Text(code)),
                    ],
                    onChanged: classes.length > 1 ? onClassChanged : null,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _FilterField(
                label: 'Tanggal',
                icon: Icons.calendar_month_rounded,
                child: InkWell(
                  onTap: onDateTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      formatDate(date),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.styleBold,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        CustomButton(
          label: 'Terapkan Filter',
          icon: Icons.refresh_rounded,
          expanded: true,
          onPressed: onApply,
        ),
      ],
    ),
  );
}

class _FilterField extends StatelessWidget {
  const _FilterField({
    required this.label,
    required this.icon,
    required this.child,
  });

  final String label;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
    decoration: BoxDecoration(
      color: context.colors.su,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: context.colors.si),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: context.colors.accent),
            const SizedBox(width: 5),
            Text(label, style: context.styleCaption),
          ],
        ),
        child,
      ],
    ),
  );
}

class _DailyRecap extends StatelessWidget {
  const _DailyRecap({
    required this.summary,
    required this.isToday,
    required this.date,
  });

  final AttendanceSummary summary;
  final bool isToday;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final percent = summary.percent;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primary, colors.primarySoft],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.accent.withAlpha(120)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            height: 90,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: percent / 100,
                  strokeWidth: 10,
                  backgroundColor: colors.si,
                  color: colors.success,
                ),
                Text(
                  '$percent%',
                  style: context.styleH2.copyWith(color: colors.onPrimary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isToday ? 'Kehadiran Hari Ini' : 'Rekap ${formatDate(date)}',
                  style: context.styleBold.copyWith(color: colors.onPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  '${summary.present} / ${summary.total} siswa',
                  style: context.styleH1Small.copyWith(color: colors.onPrimary),
                ),
                const SizedBox(height: 5),
                Text(
                  isToday
                      ? '${summary.unrecorded} siswa belum diabsen'
                      : 'Data historis untuk tanggal ini belum tersedia.',
                  style: context.styleCaption.copyWith(
                    color: colors.onPrimary.withAlpha(220),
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

class _WeeklyRecap extends StatelessWidget {
  const _WeeklyRecap({required this.points});

  final List<ChartPoint> points;

  @override
  Widget build(BuildContext context) => points.isEmpty
      ? const _UnavailableRecap(
          title: 'Rekap mingguan belum tersedia',
          message:
              'Belum ada catatan absensi mingguan pada periode yang dipilih.',
        )
      : CustomCard(
          dark: true,
          margin: EdgeInsets.zero,
          child: Row(
            children: [
              Icon(
                Icons.trending_up_rounded,
                color: context.colors.success,
                size: 34,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Kehadiran Mingguan', style: context.styleBold),
                    Text(
                      'Terbaru ${points.last.value.round()}% dari '
                      '${points.last.count} catatan',
                      style: context.styleCaption,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
}

class _AttendanceStatistics extends StatelessWidget {
  const _AttendanceStatistics({required this.summary});

  final AttendanceSummary summary;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Icon(
            Icons.donut_large_rounded,
            color: context.colors.accent,
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Statistik Kehadiran',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.styleH2,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final status in AttendanceStatus.values)
            SizedBox(
              width: (MediaQuery.sizeOf(context).width - 40) / 2,
              child: _StatusStatistic(
                status: status,
                count: summary.countOf(status),
                percentage: summary.total == 0
                    ? 0
                    : (summary.countOf(status) / summary.total * 100).round(),
              ),
            ),
        ],
      ),
    ],
  );
}

class _StatusStatistic extends StatelessWidget {
  const _StatusStatistic({
    required this.status,
    required this.count,
    required this.percentage,
  });

  final AttendanceStatus status;
  final int count;
  final int percentage;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(context.colors, status);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.su,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withAlpha(45),
              shape: BoxShape.circle,
            ),
            child: Icon(status.icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(status.label, style: context.styleCaption),
                Text('$count · $percentage%', style: context.styleBold),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AttendanceTrend extends StatelessWidget {
  const _AttendanceTrend({required this.points});

  final List<ChartPoint> points;

  @override
  Widget build(BuildContext context) => ChartPanel(
    title: 'Tren Kehadiran',
    description:
        'Persentase Hadir dan Terlambat dari catatan absensi per minggu. '
        'Sumbu Y = persentase (%).',
    points: points,
    xTitle: 'Minggu',
    yTitle: 'Kehadiran (%)',
    unit: '%',
    countLabel: 'catatan absensi',
    tone: ChartTone.attendance,
    emptyMessage: 'Belum ada data tren kehadiran pada periode ini.',
  );
}

class _AttendanceDetailSection extends StatelessWidget {
  const _AttendanceDetailSection({
    required this.students,
    required this.total,
    required this.searchController,
    required this.filter,
    required this.isToday,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onFilterChanged,
    required this.onStudentTap,
  });

  final List<Student> students;
  final int total;
  final TextEditingController searchController;
  final String filter;
  final bool isToday;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final ValueChanged<String> onFilterChanged;
  final ValueChanged<Student> onStudentTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final filtered = students.length != total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('attendance-detail-back'),
              tooltip: 'Kembali',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
              style: IconButton.styleFrom(
                backgroundColor: c.primarySoft,
                foregroundColor: c.ink,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Detail Kehadiran',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.styleH2,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              key: const ValueKey('attendance-detail-count'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: c.primarySoft,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: c.primary.withAlpha(90)),
              ),
              child: Text(
                filtered ? '${students.length}/$total siswa' : '$total siswa',
                style: context.styleBadge.copyWith(
                  color: c.secondaryInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: searchController,
          onChanged: onSearchChanged,
          style: context.styleBody,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Cari nama siswa...',
            prefixIcon: Icon(Icons.search_rounded, color: c.secondaryInk),
            suffixIcon: searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Hapus pencarian',
                    onPressed: onClearSearch,
                    icon: const Icon(Icons.close_rounded),
                  ),
            filled: true,
            fillColor: c.su,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.si),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.si.withAlpha(160)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.primary, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Icon(Icons.filter_list_rounded, color: c.accent, size: 20),
            const SizedBox(width: 6),
            Text('Status Kehadiran', style: context.styleBold),
          ],
        ),
        const SizedBox(height: 10),
        _AttendanceFilterGrid(filter: filter, onChanged: onFilterChanged),
        const SizedBox(height: 14),
        if (!isToday)
          const _UnavailableRecap(
            title: 'Detail tanggal belum tersedia',
            message:
                'Daftar siswa di bawah tetap menampilkan status hari ini. '
                'Data historis per tanggal belum disediakan backend.',
          )
        else if (students.isEmpty)
          const EmptyState('Siswa tidak ditemukan.')
        else
          Column(
            children: [
              for (var i = 0; i < students.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _StudentAttendanceRow(
                  key: ValueKey('attendance-student-${students[i].id}'),
                  student: students[i],
                  onTap: () => onStudentTap(students[i]),
                ),
              ],
            ],
          ),
      ],
    );
  }
}

class _AttendanceFilterGrid extends StatelessWidget {
  const _AttendanceFilterGrid({required this.filter, required this.onChanged});

  final String filter;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    // Kategori aktual aplikasi: Semua, Belum Diabsen, dan seluruh
    // AttendanceStatus.values (Hadir, Terlambat, Izin, Sakit, Alpa).
    final options = <(String, String, IconData)>[
      ('all', 'Semua', Icons.groups_rounded),
      ('unrecorded', 'Belum Diabsen', Icons.pending_outlined),
      for (final status in AttendanceStatus.values)
        (status.code, status.label, status.icon),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 720
            ? 4
            : constraints.maxWidth >= 500
            ? 3
            : 2;
        const gap = 10.0;
        final itemWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final option in options)
              SizedBox(
                width: itemWidth,
                height: 64,
                child: _AttendanceFilterCard(
                  key: ValueKey('attendance-filter-${option.$1}'),
                  code: option.$1,
                  label: option.$2,
                  icon: option.$3,
                  selected: filter == option.$1,
                  onTap: () => onChanged(option.$1),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _AttendanceFilterCard extends StatelessWidget {
  const _AttendanceFilterCard({
    super.key,
    required this.code,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String code;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = _attendanceCategoryColor(c, code);
    final radius = BorderRadius.circular(14);
    final iconForeground = selected ? _onAttendanceCategoryColor(color) : color;

    return Semantics(
      button: true,
      selected: selected,
      label: 'Filter $label',
      child: DecoratedBox(
        decoration: BoxDecoration(
          // Warna kategori dipakai sebagai aksen lembut di atas Navy agar
          // tidak menyilaukan; kondisi aktif diperkuat border dan highlight.
          color: Color.alphaBlend(color.withAlpha(selected ? 62 : 20), c.su),
          borderRadius: radius,
          border: Border.all(
            color: selected ? color : color.withAlpha(90),
            width: selected ? 2 : 1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: color.withAlpha(45),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: selected ? color : color.withAlpha(40),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 17, color: iconForeground),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      softWrap: true,
                      style: context.styleBadge.copyWith(
                        fontSize: 13.5,
                        height: 1.2,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StudentAttendanceRow extends StatelessWidget {
  const _StudentAttendanceRow({
    super.key,
    required this.student,
    required this.onTap,
  });

  final Student student;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final recorded = student.isAttendanceRecorded;
    final code = recorded ? student.status.code : 'unrecorded';
    final label = recorded ? student.status.label : 'Belum Diabsen';
    final icon = recorded ? student.status.icon : Icons.pending_outlined;
    final badge = _AttendanceStatusPill(code: code, label: label, icon: icon);
    final subtitle = recorded
        ? (student.time.isEmpty
              ? 'Status tercatat'
              : 'Dicatat pukul ${student.time}')
        : 'Belum diabsen';
    final radius = BorderRadius.circular(16);

    return Material(
      color: c.su,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: c.mi),
          ),
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Di layar sempit badge turun ke bawah nama agar nama panjang
              // tetap mendapat lebar penuh.
              final compact = constraints.maxWidth < 300;
              return Row(
                children: [
                  Avatar(name: student.name, size: 44, fontSize: 14),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(student.name, style: context.styleBold),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: context.styleCaption.copyWith(color: c.st),
                        ),
                        if (compact) ...[const SizedBox(height: 8), badge],
                      ],
                    ),
                  ),
                  if (!compact) ...[const SizedBox(width: 8), badge],
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, color: c.st, size: 20),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AttendanceStatusPill extends StatelessWidget {
  const _AttendanceStatusPill({
    required this.code,
    required this.label,
    required this.icon,
  });

  final String code;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final color = _attendanceCategoryColor(context.colors, code);
    final foreground = _onAttendanceCategoryColor(color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: foreground),
          const SizedBox(width: 4),
          Text(
            label,
            maxLines: 1,
            style: context.styleBadge.copyWith(
              color: foreground,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

const _attendanceLateColor = Color(0xFFDD8B4A);
const _attendanceAlpaColor = Color(0xFFA98BE0);

Color _attendanceCategoryColor(AppColors colors, String code) => switch (code) {
  'all' => colors.primary,
  'unrecorded' => colors.info,
  'H' => colors.success,
  'T' => _attendanceLateColor,
  'I' => colors.amber,
  'S' => colors.danger,
  'A' => _attendanceAlpaColor,
  _ => colors.si,
};

Color _onAttendanceCategoryColor(Color color) =>
    ThemeData.estimateBrightnessForColor(color) == Brightness.dark
    ? Colors.white
    : const Color(0xFF101D2B);

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.item});

  final HistoryItem item;

  @override
  Widget build(BuildContext context) => Padding(
    key: ValueKey('attendance-history-${item.date.toIso8601String()}'),
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.schedule_rounded, color: context.colors.accent, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${formatDate(item.date)} · ${item.title}',
                style: context.styleBold,
              ),
              if (item.description.isNotEmpty)
                Text(item.description, style: context.styleCaption),
            ],
          ),
        ),
      ],
    ),
  );
}

class _UnavailableRecap extends StatelessWidget {
  const _UnavailableRecap({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => CustomCard(
    dark: true,
    margin: EdgeInsets.zero,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, color: context.colors.amber, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.styleBold),
              const SizedBox(height: 4),
              Text(message, style: context.styleCaption),
            ],
          ),
        ),
      ],
    ),
  );
}

Color _statusColor(AppColors colors, AttendanceStatus status) =>
    switch (status) {
      AttendanceStatus.hadir => colors.success,
      AttendanceStatus.terlambat => colors.amber,
      AttendanceStatus.izin => colors.info,
      AttendanceStatus.sakit => colors.danger.withAlpha(220),
      AttendanceStatus.alpa => colors.danger,
    };
