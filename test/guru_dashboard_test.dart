import 'package:edu_sense/features/guru/screens/main_layout.dart';
import 'package:edu_sense/main.dart';
import 'package:edu_sense/repositories/auth_repository.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/test_env.dart';

void main() {
  final errors = captureErrors();

  testWidgets('dashboard keeps its sections and notification route', (
    tester,
  ) async {
    await prepareFonts();
    tester.view
      ..physicalSize = const Size(780, 1688)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          guruRepositoryProvider.overrideWithValue(FakeGuruRepository()),
        ],
        child: const AplikasiGuruApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guru Mapel'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'pak.andi@contoh.id');
    await tester.enterText(find.byType(TextField).at(1), 'Guru12345');
    await tester.tap(find.text('Masuk').last);
    await tester.pumpAndSettle();

    expect(find.byType(MainLayout), findsOneWidget);
    expect(find.text('Selamat pagi, Pak Andi'), findsOneWidget);
    expect(find.text('Ringkasan hari ini'), findsOneWidget);
    expect(find.text('Aksi cepat'), findsOneWidget);
    expect(find.text('Perlu perhatian'), findsOneWidget);
    expect(find.text('Aktivitas terbaru'), findsOneWidget);
    expect(find.text('Perkembangan minggu ini'), findsOneWidget);

    await tester.tap(find.byTooltip('Notifikasi'));
    await tester.pumpAndSettle();
    expect(find.text('Notifikasi'), findsOneWidget);
    expect(errors, isEmpty);
  });
}
