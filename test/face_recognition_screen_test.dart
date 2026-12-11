import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:edu_sense/core/camera.dart';
import 'package:edu_sense/core/ml/face_analyzer.dart';
import 'package:edu_sense/core/network/api_exception.dart';
import 'package:edu_sense/features/guru/providers/face_scan_provider.dart';
import 'package:edu_sense/features/guru/screens/face_recognition_screen.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/fakes.dart';

class _FakeCamera implements FaceCamera {
  var captures = 0;

  @override
  CameraLensDirection get lensDirection => CameraLensDirection.front;

  @override
  Future<void> initialize({
    CameraLensDirection preferred = CameraLensDirection.front,
  }) async {}

  @override
  Widget buildPreview(BuildContext context) => const SizedBox.expand();

  @override
  Future<Uint8List> capture() async => Uint8List.fromList([++captures]);

  @override
  Future<void> dispose() async {}
}

/// Maju [ms] milidetik lalu satu frame lagi supaya hasil pindai (async) ikut tergambar.
/// Tidak memakai pumpAndSettle karena layar ini memindai terus sampai ditutup.
Future<void> advance(WidgetTester tester, int ms) async {
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
}

Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

void main() {
  Future<_FakeCamera> open(
    WidgetTester tester,
    FaceScanner scanner, {
    VoidCallback? onManual,
    FaceAnalyzer? analyzer,
    bool asRoute = false,
  }) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final camera = _FakeCamera();
    final screen = FaceRecognitionScreen(
      startAtPermission: false,
      onManualInput: onManual,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          faceCameraFactoryProvider.overrideWithValue(() => camera),
          faceScannerProvider.overrideWithValue(scanner),
          if (analyzer != null)
            faceAnalyzerProvider.overrideWithValue(analyzer),
        ],
        child: harnessApp(
          asRoute
              ? Builder(
                  builder: (context) => Scaffold(
                    body: Center(
                      child: TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => screen),
                        ),
                        child: const Text('Buka'),
                      ),
                    ),
                  ),
                )
              : screen,
        ),
      ),
    );
    if (asRoute) await tester.tap(find.text('Buka'));
    await tester.pump(); // kamera selesai dibuka
    return camera;
  }

  FaceMatched match(int id, String name) => FaceMatched(
    studentId: id,
    studentName: name,
    time: '07:41',
    studentNis: '12345',
    accuracy: 0.87,
  );

  testWidgets(
    'tidak ada tombol Mulai Scan; wajah dipindai otomatis lalu ditandai hijau',
    (tester) async {
      var scans = 0;
      final camera = await open(tester, (cls, image) async {
        scans++;
        return match(1, 'Ahmad Rizky');
      });

      expect(find.text('Mulai Scan'), findsNothing);
      expect(find.textContaining('berjalan otomatis'), findsOneWidget);
      expect(find.text('Tercatat hadir: 0 siswa'), findsOneWidget);
      expect(scans, 0, reason: 'belum dipindai sebelum jeda posisi selesai');

      // Pindai pertama ~1,8 dtk.
      await advance(tester, 1900);

      expect(scans, 1);
      expect(camera.captures, 1);
      // Penanda hijau di wajah: centang di frame kamera, tanpa kartu hasil.
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.textContaining('Ahmad Rizky'), findsWidgets);
      // Kartu data: identitas sesuai data tersimpan + akurasi + jam real-time.
      expect(find.text('Hadir tercatat • 07:41'), findsOneWidget);
      expect(find.textContaining('NIS 12345'), findsOneWidget);
      expect(find.text('Akurasi cocok'), findsOneWidget);
      expect(find.text('87.0%'), findsOneWidget);
      expect(
        find.textContaining('Tercatat hadir: 1 siswa'),
        findsOneWidget,
        reason: 'ringkasan hadir (dan tombol Input Manual/Selesai) tetap tampil',
      );
      expect(find.text('Absensi Berhasil dicatat'), findsNothing);

      await close(tester);
    },
  );

  testWidgets(
    'absen berhasil: panel hasil dan tombol tetap tampil, layar terus memindai',
    (tester) async {
      var scans = 0;
      await open(
        tester,
        (cls, image) async {
          scans++;
          return match(1, 'Ahmad Rizky');
        },
        asRoute: true,
      );

      await advance(tester, 1900);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Hadir tercatat • 07:41'), findsOneWidget);
      expect(find.text('87.0%'), findsOneWidget);
      expect(
        find.text('Selesai'),
        findsOneWidget,
        reason: 'bar bawah tetap tampil seperti di pendaftaran wajah',
      );

      // Tanpa menyentuh apa pun: penanda tampil sebentar, lalu kamera lanjut
      // memindai siswa berikutnya — layar tidak menutup otomatis lagi.
      await advance(tester, 2500);

      expect(scans, 2);
      expect(find.byType(FaceRecognitionScreen), findsOneWidget);
      expect(find.text('Scan Ulang'), findsNothing);
      expect(find.text('Scan Siswa Berikutnya'), findsNothing);

      await close(tester);
    },
  );

  testWidgets(
    'hasil duplikat ditandai kuning dan layar tetap memindai',
    (tester) async {
      var scans = 0;
      await open(tester, (cls, image) async {
        scans++;
        return const FaceDuplicate(
          studentId: 1,
          studentName: 'Ahmad Rizky',
          time: '07:41',
          studentNis: '12345',
          accuracy: 0.91,
        );
      });

      await advance(tester, 1900);

      expect(find.text('Sudah tercatat hari ini • 07:41'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);
      // Akurasi tetap ditampilkan walau sudah absen: bukti model mengenali wajahnya.
      expect(find.textContaining('NIS 12345'), findsOneWidget);
      expect(find.text('91.0%'), findsOneWidget);

      // Duplikat bukan absen baru: layar tidak menutup otomatis dan terus
      // memindai sampai ditutup manual.
      await advance(tester, 2500);

      expect(scans, 2);
      expect(find.byType(FaceRecognitionScreen), findsOneWidget);

      await close(tester);
    },
  );

  testWidgets('siswa yang sudah tercatat sebelumnya ikut dihitung hadir', (
    tester,
  ) async {
    await open(tester, (cls, image) async {
      return const FaceDuplicate(
        studentId: 7,
        studentName: 'Alfan',
        time: '08:33',
      );
    });

    expect(find.text('Tercatat hadir: 0 siswa'), findsOneWidget);
    await advance(tester, 1900);

    expect(find.textContaining('Alfan'), findsWidgets);
    expect(find.text('Sudah tercatat hari ini • 08:33'), findsOneWidget);
    expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);

    await close(tester);
  });

  testWidgets(
    'hitungan menggabungkan siswa baru dan yang sudah tercatat tanpa ganda',
    (tester) async {
      final queue = <FaceScanResult>[
        const FaceDuplicate(studentId: 7, studentName: 'Alfan', time: '08:33'),
        const FaceDuplicate(studentId: 7, studentName: 'Alfan', time: '08:33'),
        FaceMatched(studentId: 8, studentName: 'Yanuar', time: '08:40'),
      ];
      var scans = 0;
      await open(tester, (cls, image) async => queue[scans++]);

      await advance(tester, 1900);
      expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);
      await advance(tester, 2500);
      expect(
        find.textContaining('Tercatat hadir: 1 siswa'),
        findsOneWidget,
        reason: 'Alfan tidak dihitung dua kali',
      );
      await advance(tester, 2500);
      expect(scans, 3);
      // Yanuar berhasil: bar bawah tetap tampil, tetapi centang sukses tampil.
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Yanuar'), findsWidgets);

      await close(tester);
    },
  );

  testWidgets('server lama tanpa id: hasil duplikat dikunci dengan nama', (
    tester,
  ) async {
    await open(tester, (cls, image) async {
      return const FaceDuplicate(studentName: 'Alfan', time: '08:33');
    });

    await advance(tester, 1900);
    await advance(tester, 2500);

    expect(find.textContaining('Tercatat hadir: 1 siswa'), findsOneWidget);

    await close(tester);
  });

  testWidgets(
    'wajah belum terdaftar: petunjuk merah di layar, lalu terus memindai',
    (tester) async {
      var scans = 0;
      await open(tester, (cls, image) async {
        scans++;
        return scans == 1 ? const FaceNotRecognized() : match(1, 'Ahmad Rizky');
      });

      await advance(tester, 1900);
      // Tampil sebagai nilai baris Status di kartu data.
      expect(find.text('Wajah belum terdaftar'), findsOneWidget);
      expect(
        find.text('Coba Lagi'),
        findsNothing,
        reason: 'tanpa kartu hasil yang memblokir kamera',
      );

      await advance(tester, 1600);

      expect(scans, 2);
      // Pindai kedua berhasil: bar bawah tetap tampil, centang sukses tampil.
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.textContaining('Ahmad Rizky'), findsWidgets);

      await close(tester);
    },
  );

  testWidgets('galat jaringan menghentikan pindai dan menawarkan Coba Lagi', (
    tester,
  ) async {
    var scans = 0;
    await open(tester, (cls, image) async {
      scans++;
      if (scans == 1) {
        throw const ApiException(
          type: ApiErrorType.network,
          message: 'Koneksi terputus',
        );
      }
      return match(1, 'Ahmad Rizky');
    });

    await advance(tester, 1900);
    expect(find.text('Scan tidak dapat diproses'), findsOneWidget);
    expect(find.text('Koneksi terputus'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    expect(scans, 1, reason: 'tidak mengulang sendiri saat galat');

    await tester.tap(find.text('Coba Lagi'));
    await advance(tester, 1900);

    expect(scans, 2);
    // Pindai ulang berhasil: bar bawah tetap tampil, centang sukses tampil.
    expect(find.byIcon(Icons.check_circle), findsOneWidget);

    await close(tester);
  });

  testWidgets(
    'Input Manual tersedia di bilah bawah dan Selesai menutup layar',
    (tester) async {
      var manual = 0;
      await open(
        tester,
        (cls, image) async => const FaceNotRecognized(),
        onManual: () => manual++,
      );

      await tester.tap(find.text('Input Manual'));
      expect(manual, 1);
      expect(find.text('Selesai'), findsOneWidget);

      await close(tester);
    },
  );

  testWidgets(
    'menutup layar sebelum jeda selesai tidak memindai dan tidak menyisakan timer',
    (tester) async {
      var scans = 0;
      await open(tester, (cls, image) async {
        scans++;
        return const FaceNotRecognized();
      });

      await close(tester);

      expect(scans, 0);
    },
  );

  testWidgets(
    'panduan absensi menunggu dua frame stabil sebelum mengirim foto',
    (tester) async {
      var scans = 0;
      final analyzer = FakeFaceAnalyzer();
      await open(tester, (cls, image) async {
        scans++;
        return match(1, 'Ahmad Rizky');
      }, analyzer: analyzer);

      await advance(tester, 1900);
      expect(analyzer.analyzed, isNotEmpty);
      // Gerbang capture butuh frame stabil kedua: jeda poll 0,65 dtk.
      await advance(tester, 700);
      expect(scans, 1);
      // Absen berhasil: bar bawah tetap tampil, centang sukses tampil.
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(
        analyzer.analyzed.every((target) => target.name == 'center'),
        isTrue,
      );

      await close(tester);
    },
  );
}
