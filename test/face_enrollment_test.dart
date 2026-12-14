import 'dart:convert';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:dio/dio.dart';
import 'package:edu_sense/core/camera.dart';
import 'package:edu_sense/core/media_picker.dart';
import 'package:edu_sense/core/ml/face_analyzer.dart';
import 'package:edu_sense/core/ml/face_guide.dart';
import 'package:edu_sense/core/network/api_client.dart';
import 'package:edu_sense/core/network/token_storage.dart';
import 'package:edu_sense/features/admin/data/cms_models.dart';
import 'package:edu_sense/features/guru/screens/face_enrollment_screen.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/harness.dart';

class _Adapter implements HttpClientAdapter {
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? s,
    Future<void>? c,
  ) async {
    requests.add('${o.method} ${o.uri.path}');
    final body = o.method == 'POST'
        ? {'siswa_id': 1, 'jumlah_foto': 2, 'model_version': 'v'}
        : {'siswa_id': 1, 'jumlah_foto': 2, 'maksimum': 5};
    final status = o.method == 'DELETE'
        ? 204
        : (o.method == 'POST' ? 201 : 200);
    return ResponseBody.fromString(
      o.method == 'DELETE' ? '' : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoCamera implements FaceCamera {
  @override
  CameraLensDirection get lensDirection => CameraLensDirection.front;

  @override
  Future<void> initialize({
    CameraLensDirection preferred = CameraLensDirection.front,
  }) async {
    throw const CameraUnavailable();
  }

  @override
  Widget buildPreview(BuildContext context) => const SizedBox.shrink();

  @override
  Future<Uint8List> capture() async => throw const CameraUnavailable();

  @override
  Future<void> dispose() async {}
}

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

class _Picker implements MediaPicker {
  @override
  Future<PickedImage?> pick() async =>
      PickedImage(name: 'wajah.jpg', bytes: Uint8List.fromList([1, 2, 3]));
}

/// Menolak beberapa unggahan pertama dengan galat validasi (bukan 409), supaya
/// kedua fase pengambilan habis dan bottom sheet darurat muncul.
class _RejectThenAcceptRepo extends FakeGuruRepository {
  /// Empat unggahan pertama ditolak: dua di fase ketat, dua di fase longgar.
  static const rejections = 4;

  var attempts = 0;

  @override
  Future<FaceEnrollment> enrollFace({
    required String classCode,
    required int studentId,
    required Uint8List image,
  }) async {
    attempts++;
    if (attempts <= rejections) {
      throw apiError('Wajah belum terbaca jelas.');
    }
    return super.enrollFace(
      classCode: classCode,
      studentId: studentId,
      image: image,
    );
  }
}

void main() {
  testWidgets(
    'mode gerakan memberi instruksi dan mendaftarkan 5 foto otomatis',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = FakeGuruRepository();
      final camera = _FakeCamera();
      const student = Student(
        id: 1,
        name: 'Ahmad Rizky',
        classification: null,
        status: AttendanceStatus.hadir,
        literasi: 0,
        numerasi: 0,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            guruRepositoryProvider.overrideWithValue(repo),
            mediaPickerProvider.overrideWithValue(_Picker()),
            faceCameraFactoryProvider.overrideWithValue(() => camera),
            faceAnalyzerProvider.overrideWithValue(FakeFaceAnalyzer()),
          ],
          child: harnessApp(
            const FaceEnrollCaptureScreen(classCode: '5A', student: student),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Daftar dengan Gerakan (Otomatis)'));
      await tester.pump();
      expect(find.text('Bersiap…'), findsWidgets);

      // Jeda persiapan 2 detik, lalu tiap gerakan menunggu 2,5 detik sebelum foto diambil.
      await tester.pump(const Duration(milliseconds: 2100));
      // Instruksi tampil di dalam frame kamera.
      expect(find.text('Hadap lurus ke kamera'), findsOneWidget);
      // Foto pertama terdeteksi: tanda hijau muncul.
      await tester.pump(const Duration(milliseconds: 2600));
      expect(find.text('Wajah terdeteksi'), findsOneWidget);
      for (var i = 1; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 2600));
      }
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(repo.enrolledFaces.length, 5);
      expect(find.text('Foto terdaftar: 5 dari 5'), findsOneWidget);
      expect(find.text('Selesai: 5 foto terdaftar.'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );

  test('ApiGuruRepository memakai endpoint pendaftaran wajah', () async {
    final adapter = _Adapter();
    final tokens = MemoryTokenStorage();
    await tokens.write('tok');
    final repo = ApiGuruRepository(
      ApiClient(
        tokens: tokens,
        dio: Dio()..httpClientAdapter = adapter,
        baseUrl: 'http://api.test/api/v1',
      ),
    );

    final result = await repo.enrollFace(
      classCode: '5A',
      studentId: 1,
      image: Uint8List.fromList([1, 2, 3]),
    );
    await repo.resetFace(classCode: '5A', studentId: 1);

    expect(result.photoCount, 2);
    expect(result.maxPhotos, 5);
    expect(adapter.requests, [
      'POST /api/v1/guru/classes/5A/students/1/face',
      'GET /api/v1/guru/classes/5A/students/1/face',
      'DELETE /api/v1/guru/classes/5A/students/1/face',
    ]);
  });

  testWidgets(
    'wali kelas mendaftarkan wajah dari galeri dan jumlah foto bertambah',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = FakeGuruRepository();
      const student = Student(
        id: 1,
        name: 'Ahmad Rizky',
        classification: null,
        status: AttendanceStatus.hadir,
        literasi: 0,
        numerasi: 0,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            guruRepositoryProvider.overrideWithValue(repo),
            mediaPickerProvider.overrideWithValue(_Picker()),
            faceCameraFactoryProvider.overrideWithValue(_NoCamera.new),
          ],
          child: harnessApp(
            const FaceEnrollCaptureScreen(classCode: '5A', student: student),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Foto terdaftar: 0 dari 5'), findsOneWidget);
      expect(
        find.text('Kamera tidak tersedia pada perangkat ini.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Pilih dari Galeri'));
      await tester.pumpAndSettle();

      expect(repo.enrolledFaces.length, 1);
      expect(repo.enrolledFaces.first.$1, '5A');
      expect(repo.enrolledFaces.first.$2, 1);
      expect(find.text('Foto terdaftar: 1 dari 5'), findsOneWidget);
      expect(find.text('Foto berhasil didaftarkan.'), findsOneWidget);

      // Biarkan timer toast selesai agar tidak ada timer tertunda di akhir tes.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'panduan registrasi menunggu pose stabil lalu mengambil lima gerakan',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final repo = FakeGuruRepository();
      final analyzer = FakeFaceAnalyzer();
      const student = Student(
        id: 1,
        name: 'Ahmad Rizky',
        classification: null,
        status: AttendanceStatus.hadir,
        literasi: 0,
        numerasi: 0,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            guruRepositoryProvider.overrideWithValue(repo),
            mediaPickerProvider.overrideWithValue(_Picker()),
            faceCameraFactoryProvider.overrideWithValue(() => _FakeCamera()),
            faceAnalyzerProvider.overrideWithValue(analyzer),
          ],
          child: harnessApp(
            const FaceEnrollCaptureScreen(classCode: '5A', student: student),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Daftar dengan Gerakan (Otomatis)'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      for (var i = 0; i < 50 && repo.enrolledFaces.length < 5; i++) {
        await tester.pump(const Duration(seconds: 1));
      }

      expect(repo.enrolledFaces.length, 5);
      expect(analyzer.analyzed.toSet(), containsAll(faceEnrollmentTargets));
      expect(find.text('Selesai: 5 foto terdaftar.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'gerakan sulit menampilkan pilihan darurat dan tetap melengkapi lima foto',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // Menolak empat unggahan pertama: fase ketat (2) + fase longgar (2).
      // Unggahan darurat kelima diterima, lalu pose lain kembali normal.
      final repo = _RejectThenAcceptRepo();
      final analyzer = FakeFaceAnalyzer();
      const student = Student(
        id: 1,
        name: 'Ahmad Rizky',
        classification: null,
        status: AttendanceStatus.hadir,
        literasi: 0,
        numerasi: 0,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            guruRepositoryProvider.overrideWithValue(repo),
            mediaPickerProvider.overrideWithValue(_Picker()),
            faceCameraFactoryProvider.overrideWithValue(() => _FakeCamera()),
            faceAnalyzerProvider.overrideWithValue(analyzer),
          ],
          child: harnessApp(
            const FaceEnrollCaptureScreen(classCode: '5A', student: student),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Daftar dengan Gerakan (Otomatis)'));
      await tester.pump();

      // Biarkan fase ketat lalu fase longgar habis sampai bottom sheet muncul.
      for (
        var i = 0;
        i < 60 && find.text('Ambil Foto Saja').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 550));
      }
      await tester.pump(const Duration(milliseconds: 400));

      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Coba Lagi')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Ambil Foto Saja')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Hentikan')),
        findsOneWidget,
      );
      // Fase longgar benar-benar dijalankan tanpa menuntut sudut gerakan.
      expect(analyzer.requireTargetAngles, contains(false));
      // Belum ada foto yang diam-diam disimpan sebelum pengguna memilih.
      expect(repo.enrolledFaces, isEmpty);

      await tester.tap(find.text('Ambil Foto Saja'));
      await tester.pump();

      for (var i = 0; i < 80 && repo.enrolledFaces.length < 5; i++) {
        await tester.pump(const Duration(milliseconds: 550));
      }
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(repo.enrolledFaces.length, 5);
      expect(find.text('Foto terdaftar: 5 dari 5'), findsOneWidget);
      expect(find.textContaining('Selesai: 5 foto terdaftar.'), findsOneWidget);
      expect(
        find.textContaining('1 foto dengan panduan lebih longgar.'),
        findsOneWidget,
      );
      expect(find.textContaining('dilewati'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    },
  );
}
