import 'dart:io';
import 'dart:ui' as ui;

import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/features/guru/screens/attendance_recap_screen.dart';
import 'package:edu_sense/features/guru/screens/main_layout.dart';
import 'package:edu_sense/features/orang_tua/data/parent_models.dart';
import 'package:edu_sense/models/academic_models.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/test_env.dart';

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('Inter', 'assets/fonts/Inter.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  final errors = captureErrors();

  testWidgets(
    'recap opens from attendance picker and displays actual daily summary',
    (tester) async {
      await _prepare(tester);
      final repository = FakeGuruRepository();
      _setAttendanceTrend(repository);
      await _openRecap(tester, repository);

      expect(find.text('Rekap Absensi'), findsOneWidget);
      expect(find.textContaining('Kelas 5A'), findsOneWidget);
      expect(find.text('2 / 3 siswa'), findsOneWidget);
      expect(find.text('1 siswa belum diabsen'), findsNothing);
      expect(find.text('Statistik Kehadiran'), findsOneWidget);
      expect(find.text('Hadir'), findsWidgets);
      expect(find.text('Terlambat'), findsWidgets);
      expect(find.text('Alpa'), findsWidgets);
      expect(errors, isEmpty);
    },
  );

  testWidgets(
    'period tabs use available backend data and show honest empty states',
    (tester) async {
      await _prepare(tester);
      final repository = FakeGuruRepository();
      _setAttendanceTrend(repository);
      await _openRecap(tester, repository);

      await tester.tap(find.text('Mingguan'));
      await tester.pumpAndSettle();
      expect(find.text('Kehadiran Mingguan'), findsOneWidget);
      expect(find.text('Tren Kehadiran'), findsOneWidget);

      await tester.tap(find.text('Bulanan'));
      await tester.pumpAndSettle();
      expect(find.text('Rekap bulanan belum tersedia'), findsOneWidget);
      expect(find.text('Tren bulanan belum tersedia'), findsOneWidget);
      expect(errors, isEmpty);
    },
  );

  testWidgets(
    'search, status filter, and student history detail work with real models',
    (tester) async {
      await _prepare(tester);
      final repository = FakeGuruRepository()
        ..studentHistory = [
          HistoryItem(
            kind: HistoryKind.kehadiran,
            date: DateTime(2026, 12, 7),
            title: 'Terlambat',
            description: 'Tiba pukul 07:22.',
          ),
        ];
      await _openRecap(tester, repository);

      final searchField = find.descendant(
        of: find.byType(AttendanceRecapScreen),
        matching: find.byType(TextField),
      );
      await tester.scrollUntilVisible(
        searchField,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(searchField, 'Siti');
      await tester.pumpAndSettle();
      expect(find.text('Siti Aulia'), findsOneWidget);
      expect(find.text('Ahmad Rizky'), findsNothing);

      await tester.enterText(searchField, '');
      await tester.pumpAndSettle();
      final lateFilter = find.byKey(const ValueKey('attendance-filter-T'));
      await tester.scrollUntilVisible(
        lateFilter,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(lateFilter);
      await tester.pumpAndSettle();
      expect(find.text('Siti Aulia'), findsOneWidget);
      expect(find.text('Ahmad Rizky'), findsNothing);

      await tester.ensureVisible(find.text('Siti Aulia'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Siti Aulia'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Riwayat kehadiran'), findsOneWidget);
      final historyRow = find.byKey(
        const ValueKey('attendance-history-2026-12-07T00:00:00.000'),
      );
      expect(historyRow, findsOneWidget);
      expect(
        find.descendant(
          of: historyRow,
          matching: find.text('7 Des 2026 · Terlambat'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: historyRow,
          matching: find.text('Tiba pukul 07:22.'),
        ),
        findsOneWidget,
      );
      expect(errors, isEmpty);
    },
  );

  testWidgets('export button offers three recap choices', (tester) async {
    await _prepare(tester);
    final repository = FakeGuruRepository();
    _setAttendanceTrend(repository);
    await _openRecap(tester, repository);

    await tester.tap(find.text('Unduh Rekap Excel'));
    await tester.pumpAndSettle();

    expect(find.text('Rekap kehadiran'), findsOneWidget);
    expect(find.text('Rekap akurasi'), findsOneWidget);
    expect(find.text('Keduanya'), findsOneWidget);
    expect(find.textContaining('Status absensi tanggal'), findsOneWidget);
    expect(find.textContaining('Log semua percobaan pindai'), findsOneWidget);
    expect(errors, isEmpty);
  });

  for (final part in AttendanceRecapPart.values) {
    testWidgets('export sheet requests the ${part.wire} recap', (tester) async {
      await _prepare(tester);
      final repository = FakeGuruRepository();
      _setAttendanceTrend(repository);
      await _openRecap(tester, repository);

      await tester.tap(find.text('Unduh Rekap Excel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('recap-export-${part.wire}')));
      await tester.pump(const Duration(seconds: 1));

      expect(repository.recapRequests, [part]);
      expect(errors, isEmpty);
    });
  }

  testWidgets(
    'detail filter cards use two columns with all actual statuses at 320 px',
    (tester) async {
      await _prepare(tester, size: const Size(320, 720));
      final repository = FakeGuruRepository();
      _setRecapStudents(repository, _recapStudents);
      final boundaryKey = GlobalKey();
      await _openRecap(tester, repository, boundaryKey: boundaryKey);
      await _showDetailHeader(tester);

      final count = find.byKey(const ValueKey('attendance-detail-count'));
      expect(
        find.descendant(of: count, matching: find.text('6 siswa')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('attendance-detail-back')),
        findsOneWidget,
      );

      final title = tester.renderObject<RenderParagraph>(
        find.text('Detail Kehadiran'),
      );
      expect(title.didExceedMaxLines, isFalse);

      final rects = <Rect>[];
      final backgrounds = <Color>{};
      for (final option in _recapFilters) {
        final card = find.byKey(ValueKey('attendance-filter-${option.code}'));
        expect(card, findsOneWidget);
        final label = find.descendant(
          of: card,
          matching: find.text(option.label),
        );
        expect(label, findsOneWidget);

        final cardRect = tester.getRect(card);
        final labelRect = tester.getRect(label);
        expect(labelRect.left, greaterThanOrEqualTo(cardRect.left));
        expect(labelRect.right, lessThanOrEqualTo(cardRect.right));
        expect(labelRect.top, greaterThanOrEqualTo(cardRect.top));
        expect(labelRect.bottom, lessThanOrEqualTo(cardRect.bottom));

        final paragraph = tester.renderObject<RenderParagraph>(label);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(cardRect.left, greaterThanOrEqualTo(0));
        expect(cardRect.right, lessThanOrEqualTo(320));
        expect(cardRect.height, moreOrLessEquals(64));
        rects.add(cardRect);
        backgrounds.add(_filterDecoration(tester, option.code).color!);
      }

      expect(rects.every((r) => r.width == rects.first.width), isTrue);
      expect(backgrounds, hasLength(_recapFilters.length));
      for (var row = 0; row < 4; row++) {
        final first = rects[row * 2];
        expect(first.left, moreOrLessEquals(rects.first.left));
        if (row > 0) {
          expect(first.top, greaterThan(rects[(row - 1) * 2].bottom));
        }
        if (row * 2 + 1 < rects.length) {
          final second = rects[row * 2 + 1];
          expect(second.top, moreOrLessEquals(first.top));
          expect(second.left, greaterThan(first.right));
          expect(second.width, moreOrLessEquals(first.width));
        }
      }
      expect(rects.last.left, moreOrLessEquals(rects.first.left));
      expect(rects.last.width, moreOrLessEquals(rects.first.width));

      final horizontalScroll = find.descendant(
        of: find.byType(AttendanceRecapScreen),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              (widget.axisDirection == AxisDirection.left ||
                  widget.axisDirection == AxisDirection.right) &&
              widget.restorationId != 'editable',
        ),
      );
      expect(horizontalScroll, findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is SingleChildScrollView &&
              widget.scrollDirection == Axis.horizontal,
        ),
        findsNothing,
      );
      expect(_filterDecoration(tester, 'all').border!.top.width, 2);
      expect(_filterDecoration(tester, 'H').border!.top.width, 1);

      await _capture(tester, boundaryKey, 'attendance-dark-320-semua');
      final alpaCard = find.byKey(const ValueKey('attendance-filter-A'));
      await tester.ensureVisible(alpaCard);
      await tester.tap(alpaCard);
      await tester.pumpAndSettle();
      expect(_filterDecoration(tester, 'A').border!.top.width, 2);
      expect(_filterDecoration(tester, 'all').border!.top.width, 1);
      await _capture(tester, boundaryKey, 'attendance-dark-320-alpa');
      expect(errors, isEmpty);
    },
  );

  testWidgets(
    'detail filters, search, count, and navigation combine for every status',
    (tester) async {
      await _prepare(tester);
      final repository = FakeGuruRepository();
      _setRecapStudents(repository, _recapStudents);
      final boundaryKey = GlobalKey();
      await _openRecap(tester, repository, boundaryKey: boundaryKey);
      await _showDetailHeader(tester);

      final count = find.byKey(const ValueKey('attendance-detail-count'));
      for (final option in _recapFilters) {
        final card = find.byKey(ValueKey('attendance-filter-${option.code}'));
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        await tester.tap(card);
        await tester.pumpAndSettle();

        for (final visible in option.visible) {
          expect(find.text(visible), findsOneWidget);
        }
        for (final hidden in _allNames.where(
          (name) => !option.visible.contains(name),
        )) {
          expect(find.text(hidden), findsNothing);
        }
        final badge = option.code == 'all' ? '6 siswa' : '1/6 siswa';
        expect(
          find.descendant(of: count, matching: find.text(badge)),
          findsOneWidget,
        );
        expect(_filterDecoration(tester, option.code).border!.top.width, 2);
      }

      final allCard = find.byKey(const ValueKey('attendance-filter-all'));
      await tester.ensureVisible(allCard);
      await tester.pumpAndSettle();
      await tester.tap(allCard);
      await tester.pumpAndSettle();

      final searchField = find.descendant(
        of: find.byType(AttendanceRecapScreen),
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(searchField);
      await tester.pumpAndSettle();
      await tester.enterText(searchField, 'Nadia');
      await tester.pumpAndSettle();
      expect(find.text(_longName), findsOneWidget);
      expect(find.text('Ahmad Rizky'), findsNothing);
      expect(
        find.descendant(of: count, matching: find.text('1/6 siswa')),
        findsOneWidget,
      );

      final izinCard = find.byKey(const ValueKey('attendance-filter-I'));
      await tester.ensureVisible(izinCard);
      await tester.pumpAndSettle();
      await tester.tap(izinCard);
      await tester.pumpAndSettle();
      expect(find.text(_longName), findsOneWidget);
      await _capture(tester, boundaryKey, 'attendance-dark-390-cari-izin');

      final hadirCard = find.byKey(const ValueKey('attendance-filter-H'));
      await tester.ensureVisible(hadirCard);
      await tester.pumpAndSettle();
      await tester.tap(hadirCard);
      await tester.pumpAndSettle();
      expect(find.text('Siswa tidak ditemukan.'), findsOneWidget);
      expect(
        find.descendant(of: count, matching: find.text('0/6 siswa')),
        findsOneWidget,
      );

      await tester.enterText(searchField, '');
      await tester.pumpAndSettle();
      expect(find.text('Ahmad Rizky'), findsOneWidget);
      expect(
        find.descendant(of: count, matching: find.text('1/6 siswa')),
        findsOneWidget,
      );

      await tester.ensureVisible(allCard);
      await tester.tap(allCard);
      await tester.pumpAndSettle();
      expect(
        _allNames.every((name) => find.text(name).evaluate().isNotEmpty),
        isTrue,
      );

      final navBar = find.byType(NavigationBar);
      expect(tester.widget<NavigationBar>(navBar).selectedIndex, 2);
      final lastStudent = find.byKey(const ValueKey('attendance-student-6'));
      await tester.ensureVisible(lastStudent);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(lastStudent).bottom,
        lessThanOrEqualTo(
          tester.getRect(find.text('Ruang mengajar').first).top,
        ),
      );

      final back = find.byKey(const ValueKey('attendance-detail-back'));
      await tester.ensureVisible(back);
      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceRecapScreen), findsNothing);
      expect(find.text('Lihat Rekap Absensi'), findsOneWidget);
      expect(errors, isEmpty);
    },
  );

  testWidgets('detail filter cards remain legible in light theme', (
    tester,
  ) async {
    await _prepare(tester);
    final repository = FakeGuruRepository();
    _setRecapStudents(repository, _recapStudents);
    final boundaryKey = GlobalKey();
    await _openRecap(
      tester,
      repository,
      boundaryKey: boundaryKey,
      theme: AppTheme.light,
    );
    await _showDetailHeader(tester);
    for (final option in _recapFilters) {
      expect(
        find.byKey(ValueKey('attendance-filter-${option.code}')),
        findsOneWidget,
      );
    }
    expect(_filterDecoration(tester, 'all').border!.top.width, 2);
    await _capture(tester, boundaryKey, 'attendance-light-390-semua');
    expect(errors, isEmpty);
  });
}

const _longName = 'Nadia Putri Anggraini Kusumawardani';

const _recapStudents = [
  Student(
    id: 1,
    name: 'Ahmad Rizky',
    classification: Classification.cukup,
    status: AttendanceStatus.hadir,
    time: '07:18',
    literasi: 82,
    numerasi: 76,
  ),
  Student(
    id: 2,
    name: 'Siti Aulia',
    classification: Classification.mahir,
    status: AttendanceStatus.terlambat,
    time: '07:22',
    literasi: 93,
    numerasi: 90,
  ),
  Student(
    id: 3,
    name: 'Dimas Arya',
    classification: Classification.perlu,
    status: AttendanceStatus.alpa,
    literasi: 58,
    numerasi: 52,
  ),
  Student(
    id: 4,
    name: _longName,
    classification: Classification.mahir,
    status: AttendanceStatus.izin,
    time: '08:05',
    literasi: 90,
    numerasi: 88,
  ),
  Student(
    id: 5,
    name: 'Bima Pratama',
    classification: Classification.cukup,
    status: AttendanceStatus.sakit,
    time: '07:30',
    literasi: 70,
    numerasi: 72,
  ),
  Student(
    id: 6,
    name: 'Citra Lestari',
    classification: Classification.cukup,
    status: AttendanceStatus.hadir,
    isAttendanceRecorded: false,
    literasi: 75,
    numerasi: 74,
  ),
];

const _recapFilters = <_RecapFilter>[
  _RecapFilter('all', 'Semua', [
    'Ahmad Rizky',
    'Siti Aulia',
    'Dimas Arya',
    _longName,
    'Bima Pratama',
    'Citra Lestari',
  ]),
  _RecapFilter('unrecorded', 'Belum Diabsen', ['Citra Lestari']),
  _RecapFilter('H', 'Hadir', ['Ahmad Rizky']),
  _RecapFilter('T', 'Terlambat', ['Siti Aulia']),
  _RecapFilter('I', 'Izin', [_longName]),
  _RecapFilter('S', 'Sakit', ['Bima Pratama']),
  _RecapFilter('A', 'Alpa', ['Dimas Arya']),
];

const _allNames = [
  'Ahmad Rizky',
  'Siti Aulia',
  'Dimas Arya',
  _longName,
  'Bima Pratama',
  'Citra Lestari',
];

class _RecapFilter {
  const _RecapFilter(this.code, this.label, this.visible);

  final String code;
  final String label;
  final List<String> visible;
}

void _setAttendanceTrend(FakeGuruRepository repository) {
  final data = repository.classes['5A']!;
  repository.classes['5A'] = ClassData(
    students: data.students,
    grades: data.grades,
    averageLiterasi: data.averageLiterasi,
    averageNumerasi: data.averageNumerasi,
    literasiTrend: data.literasiTrend,
    numerasiTrend: data.numerasiTrend,
    attendanceTrend: data.attendanceTrend,
    period: data.period,
    trendPoints: TrendSet(
      attendance: [
        TrendPoint(weekStart: DateTime(2026, 12, 1), value: 82, count: 12),
        TrendPoint(weekStart: DateTime(2026, 12, 7), value: 87, count: 15),
      ],
    ),
  );
}

void _setRecapStudents(FakeGuruRepository repository, List<Student> students) {
  final data = repository.classes['5A']!;
  repository.classes['5A'] = ClassData(
    students: students,
    grades: data.grades,
    averageLiterasi: data.averageLiterasi,
    averageNumerasi: data.averageNumerasi,
    literasiTrend: data.literasiTrend,
    numerasiTrend: data.numerasiTrend,
    attendanceTrend: data.attendanceTrend,
    period: data.period,
    trendPoints: data.trendPoints,
  );
}

BoxDecoration _filterDecoration(WidgetTester tester, String code) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(
          of: find.byKey(ValueKey('attendance-filter-$code')),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
  return box.decoration as BoxDecoration;
}

Future<void> _showDetailHeader(WidgetTester tester) async {
  final count = find.byKey(const ValueKey('attendance-detail-count'));
  await tester.scrollUntilVisible(
    count,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await Scrollable.ensureVisible(tester.element(count), alignment: 0);
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final dest = Platform.environment['EDUSENSE_QA_PNG'];
  if (dest == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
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

Future<void> _prepare(
  WidgetTester tester, {
  Size size = const Size(390, 844),
}) async {
  await prepareFonts();
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..viewPadding = const FakeViewPadding(bottom: 52);
  addTearDown(tester.view.reset);
}

Future<void> _openRecap(
  WidgetTester tester,
  FakeGuruRepository repository, {
  GlobalKey? boundaryKey,
  ThemeData? theme,
}) async {
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme ?? AppTheme.guruMapelDark,
    home: const MainLayout(),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        guruRepositoryProvider.overrideWithValue(repository),
        studentHistoryProvider.overrideWith(
          (ref, key) async => repository.studentHistory,
        ),
        currentUserIdProvider.overrideWithValue(1),
        myClassesProvider.overrideWithValue(['5A']),
        selectedClassProvider.overrideWith(_SelectedClassNotifier.new),
        todayProvider.overrideWithValue(DateTime(2026, 12, 8)),
      ],
      child: boundaryKey == null
          ? app
          : RepaintBoundary(key: boundaryKey, child: app),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Absen'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Kelas 5A'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('Lihat Rekap Absensi'),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.text('Lihat Rekap Absensi'));
  await tester.pumpAndSettle();
  expect(find.byType(AttendanceRecapScreen), findsOneWidget);
}

class _SelectedClassNotifier extends SelectedClassNotifier {
  @override
  String build() => '5A';
}
