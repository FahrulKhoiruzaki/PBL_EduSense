import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/features/guru/screens/history_screen.dart';
import 'package:edu_sense/features/guru/screens/main_layout.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:edu_sense/repositories/auth_repository.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:edu_sense/widgets/common_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

class _Teacher extends SessionNotifier {
  @override
  Session build() => const Session(
    status: AuthStatus.signedIn,
    role: TeacherRole.guruMapel,
    classes: ['5A'],
    user: AuthUser(
      id: 7,
      name: 'Guru Uji',
      email: 'qa@example.invalid',
      mustChangePassword: false,
    ),
  );
}

// Waktu tetap di dalam periode aktif FakeGuruRepository (13 Jul - 19 Des 2026)
// supaya hasil filter tidak bergantung pada tanggal saat tes dijalankan.
final _now = DateTime(2026, 10, 7, 10);

const _todayValue = 'Nilai hari ini';
const _todayAttendance = 'Absensi hari ini';
const _weekValue = 'Nilai awal minggu';
const _monthAttendance = 'Absensi awal bulan';
const _oldAttendance = 'Absensi bulan lalu';
const _titles = [
  _todayValue,
  _todayAttendance,
  _weekValue,
  _monthAttendance,
  _oldAttendance,
];

FakeGuruRepository _repository() => FakeGuruRepository()
  ..activities = [
    ActivityItem(
      title: _todayValue,
      when: '2 jam lalu',
      at: DateTime(2026, 10, 7, 8),
      target: NavTarget(AppRoute.gradeDetail, arg: 1),
    ),
    ActivityItem(
      title: _todayAttendance,
      when: '1 jam lalu',
      at: DateTime(2026, 10, 7, 9),
      target: NavTarget(AppRoute.attendanceClass),
    ),
    ActivityItem(
      title: _weekValue,
      when: '2 hari lalu',
      at: DateTime(2026, 10, 5, 8),
      target: NavTarget(AppRoute.gradeDetail, arg: 2),
    ),
    ActivityItem(
      title: _monthAttendance,
      when: '6 hari lalu',
      at: DateTime(2026, 10, 1, 8),
      target: NavTarget(AppRoute.attendanceClass),
    ),
    ActivityItem(
      title: _oldAttendance,
      when: '2 minggu lalu',
      at: DateTime(2026, 9, 20, 8),
      target: NavTarget(AppRoute.attendanceClass),
    ),
  ];

FakeGuruRepository _realisticRepository() =>
    FakeGuruRepository()
      ..activities = [
        ActivityItem(
          title: 'Nilai Bahasa Indonesia Ahmad Rizky ditambahkan',
          when: '1 jam lalu',
          at: DateTime(2026, 10, 7, 9),
          target: NavTarget(AppRoute.gradeDetail, arg: 1),
        ),
        ActivityItem(
          title: 'Absensi Ahmad Rizky tercatat: Sakit',
          when: '2 jam lalu',
          at: DateTime(2026, 10, 7, 8),
          target: NavTarget(AppRoute.attendanceClass),
        ),
        ActivityItem(
          title: 'Absensi Muhammad Rizky Pratama tercatat: Terlambat',
          when: 'Kemarin',
          at: DateTime(2026, 10, 6, 7, 30),
          target: NavTarget(AppRoute.attendanceClass),
        ),
        ActivityItem(
          title: 'Absensi Dimas Arya tercatat: Izin',
          when: '2 hari lalu',
          at: DateTime(2026, 10, 5, 8),
          target: NavTarget(AppRoute.attendanceClass),
        ),
        ActivityItem(
          title: 'Absensi Siti Aulia tercatat: Hadir',
          when: '3 hari lalu',
          at: DateTime(2026, 10, 4, 7, 10),
          target: NavTarget(AppRoute.attendanceClass),
        ),
      ];

class _PendingGuruRepository extends FakeGuruRepository {
  final completer = Completer<List<ActivityItem>>();

  @override
  Future<List<ActivityItem>> fetchActivities() => completer.future;
}

class _FailingGuruRepository extends FakeGuruRepository {
  bool fail = true;

  @override
  Future<List<ActivityItem>> fetchActivities() async {
    if (fail) throw apiError('Server sedang sibuk.');
    return activities;
  }
}

ProviderContainer _container(FakeGuruRepository repo) => ProviderContainer(
  overrides: [
    authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
    guruRepositoryProvider.overrideWithValue(repo),
    sessionProvider.overrideWith(_Teacher.new),
    todayProvider.overrideWithValue(_now),
  ],
);

Future<void> _pump(
  WidgetTester t,
  ProviderContainer c,
  double width, {
  double height = 900,
  ThemeData? theme,
  GlobalKey? boundaryKey,
}) async {
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, height);
  addTearDown(t.view.reset);
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme ?? AppTheme.dark,
    home: const HistoryScreen(),
  );
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: boundaryKey == null
          ? app
          : RepaintBoundary(key: boundaryKey, child: app),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _capture(WidgetTester t, GlobalKey key, String name) async {
  final dest = Platform.environment['EDUSENSE_QA_PNG'];
  if (dest == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final raw = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$dest/$name.png').writeAsBytes(
        raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

Future<void> _selectPeriod(WidgetTester t, HistoryPeriod period) async {
  await t.tap(find.byKey(const ValueKey('history-period')));
  await t.pumpAndSettle();
  await t.tap(find.text(period.label).last);
  await t.pumpAndSettle();
}

Future<void> _selectKind(WidgetTester t, String value) async {
  await t.tap(find.byKey(ValueKey('history-kind-$value')));
  await t.pumpAndSettle();
}

void _expectVisible(List<String> visible) {
  for (final title in _titles) {
    expect(
      find.text(title),
      visible.contains(title) ? findsOneWidget : findsNothing,
      reason: 'aktivitas "$title"',
    );
  }
}

Color? _segmentColor(WidgetTester t, String value) => t
    .widget<Material>(
      find
          .descendant(
            of: find.byKey(ValueKey('history-kind-$value')),
            matching: find.byType(Material),
          )
          .first,
    )
    .color;

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  testWidgets('period dropdown filters real activity dates and keeps kind', (
    t,
  ) async {
    final c = _container(_repository());
    addTearDown(c.dispose);
    await _pump(t, c, 360);

    expect(t.takeException(), isNull);
    expect(find.text('Riwayat Kelas'), findsOneWidget);
    expect(find.text('Periode Aktivitas'), findsOneWidget);
    expect(find.text('Jenis Aktivitas'), findsOneWidget);
    expect(find.text('Semester Ini'), findsOneWidget);
    // Default Semester Ini: seluruh aktivitas dalam periode tampil.
    _expectVisible(_titles);

    // Dropdown bisa dibuka lalu ditutup tanpa mengubah pilihan.
    await t.tap(find.byKey(const ValueKey('history-period')));
    await t.pumpAndSettle();
    for (final p in HistoryPeriod.values) {
      expect(find.text(p.label), findsWidgets);
    }
    await t.tapAt(const Offset(8, 8));
    await t.pumpAndSettle();
    expect(find.text('Bulan Ini'), findsNothing);
    expect(find.text('Semester Ini'), findsOneWidget);

    // Hari Ini.
    await _selectPeriod(t, HistoryPeriod.today);
    expect(find.text('Hari Ini'), findsWidgets);
    expect(
      find.byKey(const ValueKey('history-group-2026-10-07')),
      findsOneWidget,
    );
    _expectVisible([_todayValue, _todayAttendance]);

    // Kombinasi Hari Ini + Nilai.
    await _selectKind(t, 'Nilai');
    expect(_segmentColor(t, 'Nilai'), AppColors.dark.primary);
    expect(_segmentColor(t, 'all'), Colors.transparent);
    _expectVisible([_todayValue]);

    // Ganti periode tidak menghapus pilihan jenis aktivitas.
    await _selectPeriod(t, HistoryPeriod.week);
    expect(_segmentColor(t, 'Nilai'), AppColors.dark.primary);
    _expectVisible([_todayValue, _weekValue]);

    // Minggu Ini + Kehadiran.
    await _selectKind(t, 'Kehadiran');
    _expectVisible([_todayAttendance]);

    // Bulan Ini + Kehadiran (tetap aktif).
    await _selectPeriod(t, HistoryPeriod.month);
    _expectVisible([_todayAttendance, _monthAttendance]);

    // Semester Ini + Kehadiran mencakup aktivitas bulan lalu.
    await _selectPeriod(t, HistoryPeriod.semester);
    _expectVisible([_todayAttendance, _monthAttendance, _oldAttendance]);

    // Semua jenis aktivitas pada Semester Ini.
    await _selectKind(t, 'all');
    _expectVisible(_titles);
    expect(t.takeException(), isNull);
  });

  testWidgets('filter layout fits a 320 px phone without horizontal scroll', (
    t,
  ) async {
    final c = _container(_repository());
    addTearDown(c.dispose);
    await _pump(t, c, 320);

    expect(t.takeException(), isNull);
    expect(find.byType(SingleChildScrollView), findsNothing);

    final rects = [
      for (final value in ['all', 'Nilai', 'Kehadiran'])
        t.getRect(find.byKey(ValueKey('history-kind-$value'))),
    ];
    for (final r in rects) {
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(320));
      expect(r.height, moreOrLessEquals(40));
    }
    expect(rects[1].top, moreOrLessEquals(rects[0].top));
    expect(rects[2].top, moreOrLessEquals(rects[0].top));
    expect(rects[1].width, moreOrLessEquals(rects[0].width));
    expect(rects[2].width, moreOrLessEquals(rects[0].width));

    final dropdown = t.getRect(find.byKey(const ValueKey('history-period')));
    expect(dropdown.left, greaterThanOrEqualTo(0));
    expect(dropdown.right, lessThanOrEqualTo(320));
    expect(dropdown.height, greaterThanOrEqualTo(44));
  });

  testWidgets('activity feed groups by date and renders real card details', (
    t,
  ) async {
    final c = _container(_realisticRepository());
    addTearDown(c.dispose);
    c.read(selectedClassProvider.notifier).select('5A');
    await _pump(t, c, 390, height: 1200);
    expect(t.takeException(), isNull);

    final today = find.byKey(const ValueKey('history-group-2026-10-07'));
    final yesterday = find.byKey(const ValueKey('history-group-2026-10-06'));
    final older = find.byKey(const ValueKey('history-group-2026-10-05'));
    expect(today, findsOneWidget);
    expect(yesterday, findsOneWidget);
    expect(older, findsOneWidget);
    expect(
      find.descendant(of: today, matching: find.text('Hari Ini')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: today, matching: find.text('2 aktivitas')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: yesterday, matching: find.text('Kemarin')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: yesterday, matching: find.text('1 aktivitas')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: older, matching: find.text('Senin, 5 Oktober 2026')),
      findsOneWidget,
    );
    final todayRect = t.getRect(today);
    final yesterdayRect = t.getRect(yesterday);
    final olderRect = t.getRect(older);
    expect(todayRect.top, lessThan(yesterdayRect.top));
    expect(yesterdayRect.top, lessThan(olderRect.top));

    final gradeCard = find.byKey(const ValueKey('history-activity-0'));
    final sickCard = find.byKey(const ValueKey('history-activity-1'));
    final lateCard = find.byKey(const ValueKey('history-activity-2'));
    expect(gradeCard, findsOneWidget);
    expect(sickCard, findsOneWidget);
    expect(lateCard, findsOneWidget);
    expect(
      find.descendant(of: gradeCard, matching: find.text('Ahmad Rizky')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: gradeCard,
        matching: find.text('Nilai Bahasa Indonesia ditambahkan'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: gradeCard, matching: find.text('Nilai')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: gradeCard, matching: find.text('1 jam lalu')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: gradeCard,
        matching: find.byIcon(Icons.edit_note_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: gradeCard,
        matching: find.byIcon(Icons.chevron_right_rounded),
      ),
      findsOneWidget,
    );

    expect(
      find.descendant(of: sickCard, matching: find.text('Ahmad Rizky')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sickCard,
        matching: find.text('Absensi tercatat: Sakit'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sickCard, matching: find.text('Sakit')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sickCard, matching: find.text('2 jam lalu')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sickCard,
        matching: find.byIcon(Icons.medical_services_outlined),
      ),
      findsOneWidget,
    );

    expect(
      find.descendant(
        of: lateCard,
        matching: find.text('Muhammad Rizky Pratama'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: lateCard,
        matching: find.text('Absensi tercatat: Terlambat'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: lateCard, matching: find.text('Terlambat')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: lateCard,
        matching: find.byIcon(Icons.schedule_rounded),
      ),
      findsWidgets,
    );

    // Tap card membuka halaman Detail Aktivitas yang sudah tersedia.
    await t.tap(gradeCard);
    await t.pumpAndSettle();
    expect(find.text('Detail Aktivitas'), findsOneWidget);
    expect(
      find.text('Nilai Bahasa Indonesia Ahmad Rizky ditambahkan'),
      findsOneWidget,
    );
    await t.tap(find.byIcon(Icons.arrow_back));
    await t.pumpAndSettle();
    expect(find.text('Riwayat Kelas'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('activity cards fit 320 px and wrap long student names', (
    t,
  ) async {
    final c = _container(_realisticRepository());
    addTearDown(c.dispose);
    c.read(selectedClassProvider.notifier).select('5A');
    await _pump(t, c, 320, height: 1200);
    expect(t.takeException(), isNull);
    expect(find.byType(SingleChildScrollView), findsNothing);

    final lateCard = find.byKey(const ValueKey('history-activity-2'));
    final cardRect = t.getRect(lateCard);
    expect(cardRect.left, greaterThanOrEqualTo(0));
    expect(cardRect.right, lessThanOrEqualTo(320));

    final nameFinder = find.descendant(
      of: lateCard,
      matching: find.text('Muhammad Rizky Pratama'),
    );
    expect(nameFinder, findsOneWidget);
    final nameParagraph = t.renderObject<RenderParagraph>(nameFinder);
    expect(nameParagraph.didExceedMaxLines, isFalse);
    expect(t.getRect(nameFinder).height, greaterThan(20));

    for (final text in [
      'Terlambat',
      'Kemarin',
      'Absensi tercatat: Terlambat',
    ]) {
      final finder = find.descendant(of: lateCard, matching: find.text(text));
      expect(finder, findsOneWidget, reason: text);
      final rect = t.getRect(finder);
      expect(rect.left, greaterThanOrEqualTo(cardRect.left), reason: text);
      expect(rect.right, lessThanOrEqualTo(cardRect.right), reason: text);
    }
  });

  testWidgets('loading state shows the skeleton before real activity data', (
    t,
  ) async {
    final pending = _PendingGuruRepository();
    final c = _container(pending);
    addTearDown(c.dispose);
    c.read(selectedClassProvider.notifier).select('5A');
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 900);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark,
          home: const HistoryScreen(),
        ),
      ),
    );
    await t.pump();
    expect(find.text('Riwayat Kelas'), findsOneWidget);
    expect(find.byType(SkeletonBlock), findsWidgets);

    pending.completer.complete([_realisticRepository().activities.first]);
    await t.pumpAndSettle();
    expect(find.byType(SkeletonBlock), findsNothing);
    expect(find.text('Nilai Bahasa Indonesia ditambahkan'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('error state offers retry and recovers with real data', (
    t,
  ) async {
    final failing = _FailingGuruRepository();
    final c = _container(failing);
    addTearDown(c.dispose);
    await _pump(t, c, 360);

    expect(find.text('Data belum dapat dimuat.'), findsOneWidget);
    expect(find.text('Server sedang sibuk.'), findsOneWidget);
    failing
      ..fail = false
      ..activities = _realisticRepository().activities;
    await t.tap(find.text('Coba Lagi'));
    await t.pumpAndSettle();
    expect(find.text('Data belum dapat dimuat.'), findsNothing);
    expect(find.byKey(const ValueKey('history-activity-0')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('empty state distinguishes default and filtered results', (
    t,
  ) async {
    final c = _container(FakeGuruRepository());
    addTearDown(c.dispose);
    await _pump(t, c, 360);

    expect(
      find.text('Belum ada aktivitas dalam 14 hari terakhir.'),
      findsOneWidget,
    );
    await _selectKind(t, 'Nilai');
    expect(
      find.text(
        'Tidak ada aktivitas yang cocok dengan periode dan jenis aktivitas ini.',
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('riwayat kelas keeps bottom navigation clear of activity cards', (
    t,
  ) async {
    final c = _container(_realisticRepository());
    addTearDown(c.dispose);
    c.read(selectedClassProvider.notifier).select('5A');
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark,
          home: const MainLayout(),
        ),
      ),
    );
    await t.pumpAndSettle();

    final seeAll = find.text('Lihat Semua');
    await t.scrollUntilVisible(
      seeAll,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.tap(seeAll);
    await t.pumpAndSettle();

    expect(find.text('Riwayat Kelas'), findsOneWidget);
    final nav = find.byType(NavigationBar);
    expect(nav, findsOneWidget);
    for (final label in ['Home', 'Jadwal', 'Absen', 'Kelas']) {
      expect(
        find.descendant(of: nav, matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }
    final firstCard = find.byKey(const ValueKey('history-activity-0'));
    expect(firstCard, findsOneWidget);
    expect(t.getRect(firstCard).bottom, lessThanOrEqualTo(t.getRect(nav).top));
    expect(t.takeException(), isNull);
  });

  testWidgets('capture redesigned history views for visual review', (t) async {
    for (final (name, width, height, theme) in [
      ('history-redesign-dark-360', 360.0, 820.0, AppTheme.dark),
      ('history-redesign-dark-320', 320.0, 800.0, AppTheme.dark),
      ('history-redesign-light-360', 360.0, 820.0, AppTheme.light),
    ]) {
      final c = _container(_realisticRepository());
      c.read(selectedClassProvider.notifier).select('5A');
      final key = GlobalKey();
      await _pump(t, c, width, height: height, theme: theme, boundaryKey: key);
      expect(t.takeException(), isNull);
      await _capture(t, key, name);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      c.dispose();
    }
  });
}
