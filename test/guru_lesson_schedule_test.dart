import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/features/admin/data/lesson_schedule_models.dart';
import 'package:edu_sense/features/guru/screens/lesson_schedule_screen.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/test_env.dart';

void main() {
  final errors = captureErrors();

  testWidgets('date picker and weekday chips load schedules for that day', (
    tester,
  ) async {
    await prepareFonts();
    tester.view
      ..physicalSize = const Size(320, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repository = _ScheduleRepository()
      ..schedules = const [
        LessonSchedule(
          id: 1,
          day: DateTime.tuesday,
          startTime: '08:00',
          endTime: '09:00',
          subjectName: 'Literasi',
          room: 'Ruang 101',
        ),
        LessonSchedule(
          id: 2,
          day: DateTime.tuesday,
          startTime: '10:00',
          endTime: '11:00',
          subjectName: 'Numerasi',
        ),
        LessonSchedule(
          id: 3,
          day: DateTime.wednesday,
          startTime: '09:00',
          endTime: '10:00',
          subjectName: 'Sains',
        ),
        LessonSchedule(
          id: 4,
          day: DateTime.saturday,
          startTime: '11:00',
          endTime: '12:00',
          subjectName: 'Seni',
        ),
      ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          guruRepositoryProvider.overrideWithValue(repository),
          selectedClassProvider.overrideWith(_TestSelectedClassNotifier.new),
          todayProvider.overrideWithValue(DateTime(2026, 12, 8, 9, 30)),
        ],
        child: MaterialApp(
          theme: AppTheme.guruMapelDark,
          home: const LessonScheduleScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sel, 8 Des 2026'), findsOneWidget);
    expect(find.text('Literasi'), findsOneWidget);
    expect(find.text('Numerasi'), findsOneWidget);
    expect(find.text('Selesai'), findsOneWidget);
    expect(find.text('Berikutnya'), findsOneWidget);
    expect(find.text('Sab'), findsOneWidget);

    await tester.tap(find.byTooltip('Pilih tanggal'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('9'),
      ),
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('Rab, 9 Des 2026'), findsOneWidget);
    expect(find.text('Sains'), findsOneWidget);
    expect(find.text('Literasi'), findsNothing);
    expect(repository.requestedDays, contains(DateTime.wednesday));

    await tester.tap(find.byTooltip('Hari sebelumnya'));
    await tester.pumpAndSettle();
    expect(find.text('Sel, 8 Des 2026'), findsOneWidget);
    expect(find.text('Numerasi'), findsOneWidget);
    expect(errors, isEmpty);
  });

  testWidgets(
    'empty state returns to today and has no narrow-screen overflow',
    (tester) async {
      await prepareFonts();
      tester.view
        ..physicalSize = const Size(320, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repository = _ScheduleRepository()
        ..schedules = const [
          LessonSchedule(
            id: 1,
            day: DateTime.tuesday,
            startTime: '08:00',
            endTime: '09:00',
            subjectName: 'Literasi',
          ),
        ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            guruRepositoryProvider.overrideWithValue(repository),
            selectedClassProvider.overrideWith(_TestSelectedClassNotifier.new),
            todayProvider.overrideWithValue(DateTime(2026, 12, 8, 9, 30)),
          ],
          child: MaterialApp(
            theme: AppTheme.guruMapelDark,
            home: const LessonScheduleScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Jum'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jum'));
      await tester.pumpAndSettle();
      expect(find.text('Tidak ada jadwal mengajar'), findsOneWidget);
      expect(find.text('Kembali ke hari ini'), findsOneWidget);

      await tester.tap(find.text('Kembali ke hari ini'));
      await tester.pumpAndSettle();
      expect(find.text('Sel, 8 Des 2026'), findsOneWidget);
      expect(find.text('Literasi'), findsOneWidget);
      expect(errors, isEmpty);
    },
  );
}

class _ScheduleRepository extends FakeGuruRepository {
  List<LessonSchedule> schedules = const [];
  final requestedDays = <int?>[];

  @override
  Future<List<LessonSchedule>> fetchLessonSchedules(
    String classCode, {
    int? day,
  }) async {
    requestedDays.add(day);
    return schedules.where((item) => item.day == day).toList();
  }
}

class _TestSelectedClassNotifier extends SelectedClassNotifier {
  @override
  String build() => '5A';
}
