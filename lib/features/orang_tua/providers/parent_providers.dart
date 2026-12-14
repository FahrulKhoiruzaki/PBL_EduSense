import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/value_state.dart';
import '../../../models/academic_models.dart';
import '../../../models/app_models.dart';
import '../../../repositories/parent_repository.dart';
import '../data/parent_models.dart';

export '../data/parent_models.dart';

enum ParentTab {
  beranda('Beranda'),
  nilai('Nilai'),
  hadir('Hadir'),
  riwayat('Riwayat');

  const ParentTab(this.label);
  final String label;
}

enum ParentSubPage {
  rapor('Rapor Akademik'),
  profil('Profil Anak'),
  statistik('Statistik'),
  notifikasi('Notifikasi');

  const ParentSubPage(this.label);
  final String label;
}

/// Rentang grafik statistik. Data berasal dari periode akademik aktif (maks. 12 minggu terakhir
/// yang punya data); "Bulan ini" hanya menampilkan minggu yang beririsan dengan bulan berjalan.
enum StatsPeriod {
  semester('Periode aktif'),
  bulan('Bulan ini');

  const StatsPeriod(this.label);
  final String label;
}

List<TrendPoint> pointsIn(List<TrendPoint> points, StatsPeriod period, DateTime today) {
  if (period == StatsPeriod.semester) return points;
  final first = DateTime(today.year, today.month);
  final next = DateTime(today.year, today.month + 1);
  return [
    for (final p in points)
      if (!p.weekEnd.isBefore(first) && p.weekStart.isBefore(next)) p,
  ];
}

final anakListProvider = FutureProvider<List<Anak>>(
  (ref) => ref.watch(parentRepositoryProvider).fetchChildren(),
);

class SelectedKidNotifier extends Notifier<int?> {
  @override
  int? build() {
    ref.listen(anakListProvider, (_, next) {
      final children = next.asData?.value;
      if (children != null && !children.any((kid) => kid.id == state)) {
        _switchTo(children.firstOrNull?.id);
      }
    });
    return ref.read(anakListProvider).asData?.value.firstOrNull?.id;
  }

  void select(int id) {
    final children = ref.read(anakListProvider).value;
    if (children != null && children.any((kid) => kid.id == id)) _switchTo(id);
  }

  void _switchTo(int? id) {
    if (state == id) return;
    state = id;
    ref.invalidate(selectedGradeIdProvider);
    ref.invalidate(attendanceMonthProvider);
    ref.invalidate(attendanceDayProvider);
  }
}

final selectedKidIdProvider =
    NotifierProvider<SelectedKidNotifier, int?>(SelectedKidNotifier.new);

/// Hanya dibaca ketika daftar anak dari akun saat ini sudah terisi.
final selectedKidProvider = Provider<Anak>((ref) {
  final list = ref.watch(anakListProvider).requireValue;
  final id = ref.watch(selectedKidIdProvider);
  return list.firstWhere((kid) => kid.id == id, orElse: () => list.first);
});

final parentPeriodsProvider = FutureProvider<List<AcademicPeriod>>(
  (ref) => ref.watch(parentRepositoryProvider).fetchPeriods(),
);

/// Periode rapor yang dipilih; null = periode aktif.
final reportPeriodProvider = NotifierProvider<ValueState<int?>, int?>(() => ValueState(null));

/// Rapor anak yang sedang dipilih pada periode terpilih (berganti otomatis saat anak/periode
/// berganti, sehingga data anak sebelumnya tidak tertinggal).
final childReportProvider = FutureProvider.autoDispose<StudentReport>((ref) {
  final kid = ref.watch(selectedKidProvider);
  return ref
      .watch(parentRepositoryProvider)
      .fetchReport(kid.id, periodId: ref.watch(reportPeriodProvider));
});

final statsPeriodProvider = NotifierProvider<ValueState<StatsPeriod>, StatsPeriod>(
  () => ValueState(StatsPeriod.semester),
);

final attendanceMonthProvider =
    NotifierProvider<ValueState<DateTime?>, DateTime?>(() => ValueState(null));

final attendanceDayProvider =
    NotifierProvider<ValueState<int>, int>(() => ValueState(0));

final attendanceStatusFilterProvider =
    NotifierProvider<ValueState<AttendanceStatus?>, AttendanceStatus?>(
  () => ValueState(null),
);

final gradeCategoryFilterProvider =
    NotifierProvider<ValueState<SubjectCategory?>, SubjectCategory?>(
  () => ValueState(null),
);

final gradeQueryProvider =
    NotifierProvider<ValueState<String>, String>(() => ValueState(''));

final historyFilterProvider =
    NotifierProvider<ValueState<HistoryKind?>, HistoryKind?>(() => ValueState(null));

final subPageProvider =
    NotifierProvider<ValueState<ParentSubPage?>, ParentSubPage?>(() => ValueState(null));

final selectedGradeIdProvider =
    NotifierProvider<ValueState<int?>, int?>(() => ValueState(null));

class ParentNavigator extends Notifier<ParentTab> {
  @override
  ParentTab build() => ParentTab.beranda;

  void _resetView() {
    ref.invalidate(gradeCategoryFilterProvider);
    ref.invalidate(gradeQueryProvider);
    ref.invalidate(historyFilterProvider);
    ref.invalidate(attendanceDayProvider);
  }

  void openTab(ParentTab tab) {
    _resetView();
    ref.read(subPageProvider.notifier).set(null);
    ref.read(selectedGradeIdProvider.notifier).set(null);
    state = tab;
  }

  void openSubPage(ParentSubPage page) {
    _resetView();
    ref.read(selectedGradeIdProvider.notifier).set(null);
    ref.read(subPageProvider.notifier).set(page);
  }

  void openGrade(int id) {
    _resetView();
    ref.read(subPageProvider.notifier).set(null);
    ref.read(selectedGradeIdProvider.notifier).set(id);
    state = ParentTab.nilai;
  }

  bool back() {
    if (ref.read(subPageProvider) != null) {
      _resetView();
      ref.read(subPageProvider.notifier).set(null);
      return true;
    }
    if (ref.read(selectedGradeIdProvider) != null) {
      _resetView();
      ref.read(selectedGradeIdProvider.notifier).set(null);
      return true;
    }
    return false;
  }
}

final activeTabProvider =
    NotifierProvider<ParentNavigator, ParentTab>(ParentNavigator.new);

final canGoBackProvider = Provider<bool>(
  (ref) =>
      ref.watch(subPageProvider) != null || ref.watch(selectedGradeIdProvider) != null,
);

class ParentNotificationsNotifier extends AsyncNotifier<List<ParentNotification>> {
  ParentRepository get _repo => ref.read(parentRepositoryProvider);

  @override
  Future<List<ParentNotification>> build() =>
      ref.watch(parentRepositoryProvider).fetchNotifications();

  Future<void> markRead(int id) async {
    final previous = state.value;
    if (previous == null) return;
    state = AsyncData([for (final n in previous) n.id == id ? n.copyWith(read: true) : n]);
    try {
      await _repo.markNotificationRead(id);
    } catch (_) {
      state = AsyncData(previous);
    }
  }

  Future<void> markAllRead() async {
    final previous = state.value;
    if (previous == null) return;
    state = AsyncData([for (final n in previous) n.copyWith(read: true)]);
    try {
      await _repo.markAllNotificationsRead();
    } catch (_) {
      state = AsyncData(previous);
    }
  }
}

final parentNotificationsProvider =
    AsyncNotifierProvider<ParentNotificationsNotifier, List<ParentNotification>>(
  ParentNotificationsNotifier.new,
);

final hasUnreadProvider = Provider<bool>(
  (ref) => (ref.watch(parentNotificationsProvider).value ?? const []).any((n) => !n.read),
);

final filteredGradesProvider = Provider.autoDispose<List<NilaiUjian>>((ref) {
  final kid = ref.watch(selectedKidProvider);
  final category = ref.watch(gradeCategoryFilterProvider);
  final query = ref.watch(gradeQueryProvider).toLowerCase();
  return [
    for (final g in kid.nilai)
      if ((category == null || g.kategori == category) &&
          '${g.jenis}${g.mapelLabel}'.toLowerCase().contains(query))
        g,
  ];
});

final attendanceRecordsProvider = FutureProvider.autoDispose<List<HariKehadiran>>((ref) {
  final kid = ref.watch(selectedKidProvider);
  return ref.watch(parentRepositoryProvider).fetchAttendance(kid.id);
});

final attendanceMonthsProvider = Provider.autoDispose<List<DateTime>>((ref) {
  final records = ref.watch(attendanceRecordsProvider).value ?? const [];
  return ({for (final r in records) r.bulan}.toList())..sort();
});

/// Bulan yang dipilih, atau bulan terbaru yang punya data bila belum dipilih.
final selectedMonthProvider = Provider.autoDispose<DateTime?>((ref) {
  final months = ref.watch(attendanceMonthsProvider);
  final chosen = ref.watch(attendanceMonthProvider);
  if (chosen != null && months.contains(chosen)) return chosen;
  return months.isEmpty ? null : months.last;
});

final schoolDaysProvider = Provider.autoDispose<List<HariKehadiran>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final records = ref.watch(attendanceRecordsProvider).value ?? const [];
  return [
    for (final r in records)
      if (r.bulan == month) r,
  ];
});

final monthlyAttendanceSummaryProvider = Provider.autoDispose<AttendanceSummary>((ref) {
  final days = ref.watch(schoolDaysProvider);
  final counts = {for (final s in AttendanceStatus.values) s: 0};
  for (final d in days) {
    counts[d.status] = counts[d.status]! + 1;
  }
  final present = counts[AttendanceStatus.hadir]! + counts[AttendanceStatus.terlambat]!;
  return AttendanceSummary(
    total: days.length,
    counts: counts,
    percent: days.isEmpty ? 0 : (present / days.length * 100).round(),
  );
});

final attendanceHistoryProvider = Provider.autoDispose<List<HariKehadiran>>((ref) {
  final filter = ref.watch(attendanceStatusFilterProvider);
  final days = ref.watch(schoolDaysProvider);
  return [
    for (final d in days.reversed)
      if (filter == null || d.status == filter) d,
  ];
});

final historyAsyncProvider = FutureProvider.autoDispose<List<HistoryItem>>((ref) {
  final kid = ref.watch(selectedKidProvider);
  return ref.watch(parentRepositoryProvider).fetchHistory(kid.id);
});

final historyEntriesProvider = Provider.autoDispose<List<HistoryItem>>((ref) {
  final filter = ref.watch(historyFilterProvider);
  final all = ref.watch(historyAsyncProvider).value ?? const [];
  return [
    for (final e in all)
      if (filter == null || e.kind == filter) e,
  ];
});
