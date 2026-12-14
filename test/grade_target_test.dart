import 'package:edu_sense/core/theme.dart';
import 'package:edu_sense/features/guru/screens/grades_screen.dart';
import 'package:edu_sense/features/guru/screens/students_screen.dart';
import 'package:edu_sense/features/orang_tua/data/parent_models.dart' show HistoryItem;
import 'package:edu_sense/models/academic_models.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/providers/app_providers.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:edu_sense/widgets/custom_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/test_env.dart';

class _Repo extends FakeGuruRepository {
  final creates = <(String, int, int, int)>[];
  final updates = <int>[];
  final histories = <(String, int)>[];
  final subjectReads = <(String, int?)>[];

  @override
  Future<void> createGrade(String classCode, GradeInput input) async {
    creates.add((classCode, input.studentId, input.componentId, input.value));
  }

  @override
  Future<void> updateGrade(int gradeId, GradeInput input) async => updates.add(gradeId);

  @override
  Future<List<HistoryItem>> fetchStudentHistory(String classCode, int studentId) async {
    histories.add((classCode, studentId));
    return [];
  }

  @override
  Future<List<ClassSubject>> fetchClassSubjects(String classCode, {int? periodId}) async {
    subjectReads.add((classCode, periodId));
    return [ClassSubject(id: 10, code: 'BIN', name: 'Bahasa Indonesia', type: SubjectType.umum,
      canInput: true, components: [GradeComponent(id: periodId == 1 ? 201 : 202, name: 'Tugas',
        category: SubjectCategory.literasi, weight: null, active: true)])];
  }

  void change({List<int> order = const [1, 2, 3], bool removeGrade = false, int period = 2}) {
    final old = classes['5A']!;
    classes['5A'] = ClassData(students: [for (final id in order) old.students.singleWhere((s) => s.id == id)],
      grades: removeGrade ? [] : old.grades, period: periods.singleWhere((p) => p.id == period),
      averageLiterasi: old.averageLiterasi, averageNumerasi: old.averageNumerasi,
      literasiTrend: old.literasiTrend, numerasiTrend: old.numerasiTrend, attendanceTrend: old.attendanceTrend);
  }
}

Future<ProviderContainer> _open(WidgetTester t, _Repo repo, {bool list = false, int? gradeId, int? period}) async {
  await prepareFonts();
  t.view.physicalSize = const Size(850, 1200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = ProviderContainer(overrides: [guruRepositoryProvider.overrideWithValue(repo),
    currentUserIdProvider.overrideWithValue(7)]);
  addTearDown(c.dispose);
  c.read(selectedClassProvider.notifier).select('5A');
  c.read(selectedPeriodProvider.notifier).select(period);
  await t.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp(theme: AppTheme.light,
    home: list ? const StudentsScreen() : Scaffold(body: Builder(builder: (context) => TextButton(
      onPressed: () => showGradeFormSheet(context, gradeId: gradeId), child: const Text('Buka form')))))));
  await t.pumpAndSettle();
  if (list) {
    await t.tap(find.text('Siti Aulia'));
    await t.pumpAndSettle();
    expect(repo.studentReportCalls.last, ('5A', 2, period));
  } else {
    await t.tap(find.text('Buka form'));
    await t.pumpAndSettle();
  }
  return c;
}

Future<void> _tap(WidgetTester t, String text) async {
  final target = find.text(text);
  if (target.evaluate().isEmpty) {
    final scroll = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
    await t.scrollUntilVisible(target, 350, scrollable: scroll.first);
  }
  final f = target.last;
  await Scrollable.ensureVisible(t.element(f), alignment: 0.5);
  await t.pumpAndSettle();
  expect(f.hitTestable(), findsOneWidget);
  await t.tap(f);
  await t.pumpAndSettle();
}

final _valueField = find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)).first;

void main() {
  final errors = captureErrors();
  testWidgets('detail siswa kedua: satu create sesuai kelas, ID dan komponen periode setelah reorder', (t) async {
    final repo = _Repo()..change(period: 1);
    final c = await _open(t, repo, list: true, period: 1);
    await _tap(t, 'Tambah Nilai');
    expect(find.text('Pilih siswa'), findsNothing);
    await t.enterText(_valueField, '91');
    repo.change(order: [3, 1, 2], period: 1);
    c.invalidate(classDataAsyncProvider('5A'));
    await t.pumpAndSettle();
    await _tap(t, 'Simpan Nilai');
    expect(repo.subjectReads, contains(('5A', 1)));
    expect(repo.creates, [('5A', 2, 201, 91)]);
    expect(repo.updates, isEmpty);
    expect(errors, isEmpty);
  });

  testWidgets('tambah umum mempertahankan pilihan manual melewati refresh', (t) async {
    final repo = _Repo();
    final c = await _open(t, repo);
    await _tap(t, 'Ahmad Rizky');
    await _tap(t, 'Siti Aulia');
    await t.enterText(_valueField, '84');
    repo.change(order: [3, 1, 2]);
    c.invalidate(classDataAsyncProvider('5A'));
    await t.pumpAndSettle();
    await _tap(t, 'Simpan Nilai');
    expect(repo.creates, [('5A', 2, 202, 84)]);
    expect(repo.updates, isEmpty);
    expect(errors, isEmpty);
  });

  testWidgets('riwayat setelah reorder tetap untuk siswa kedua di kelas asal', (t) async {
    final repo = _Repo();
    final c = await _open(t, repo, list: true);
    repo.change(order: [2, 3, 1]);
    c.invalidate(classDataAsyncProvider('5A'));
    await t.pumpAndSettle();
    await _tap(t, 'Riwayat Perkembangan');
    expect(repo.histories, [('5A', 2)]);
    expect(errors, isEmpty);
  });

  for (final change in ['kelas', 'periode', 'periode aktif server', 'siswa', 'nilai edit']) {
    testWidgets('$change berubah: callback simpan lama tidak boleh create atau update', (t) async {
      final repo = _Repo();
      final edit = change == 'nilai edit';
      final c = await _open(t, repo, list: !edit, gradeId: edit ? 1 : null);
      if (!edit) await _tap(t, 'Tambah Nilai');
      await t.enterText(_valueField, '88');
      final save = t.widget<CustomButton>(find.widgetWithText(CustomButton, 'Simpan Nilai')).onPressed!;
      if (change == 'kelas') {
        c.read(selectedClassProvider.notifier).select('5B');
      } else if (change == 'periode') {
        c.read(selectedPeriodProvider.notifier).select(1);
      } else {
        repo.change(order: change == 'siswa' ? [1, 3] : [1, 2, 3], removeGrade: edit,
          period: change == 'periode aktif server' ? 1 : 2);
        await c.read(classDataAsyncProvider('5A').notifier).refresh();
      }
      save(); // Perubahan provider sudah berlaku; tombol belum sempat digambar ulang.
      await t.pumpAndSettle();
      expect(find.text('Simpan Nilai'), findsNothing);
      expect(find.widgetWithText(CustomButton, 'Tutup'), findsOneWidget);
      expect(repo.creates, isEmpty);
      expect(repo.updates, isEmpty);
      expect(errors, isEmpty);
    });
  }
}
