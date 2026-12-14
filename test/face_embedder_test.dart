import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:edu_sense/core/ml/face_embedder.dart';
import 'package:edu_sense/core/network/api_client.dart';
import 'package:edu_sense/core/network/api_exception.dart';
import 'package:edu_sense/core/network/token_storage.dart';
import 'package:edu_sense/models/app_models.dart';
import 'package:edu_sense/repositories/guru_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Merekam isi permintaan multipart supaya terlihat apa yang benar-benar dikirim ke server.
class _Adapter implements HttpClientAdapter {
  final requests = <String>[];
  final fields = <Map<String, String>>[];
  final fileNames = <List<String>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    requests.add('${o.method} ${o.uri.path}');
    final data = o.data;
    if (data is FormData) {
      fields.add({for (final f in data.fields) f.key: f.value});
      fileNames.add([for (final f in data.files) f.key]);
    }
    final Map<String, Object?> body;
    if (o.uri.path.endsWith('/attendance/face')) {
      body = {'hasil': 'tidak_dikenali'};
    } else if (o.method == 'POST') {
      body = {'siswa_id': 1, 'jumlah_foto': 1, 'model_version': faceModelVersion};
    } else {
      body = {'siswa_id': 1, 'jumlah_foto': 1, 'maksimum': 5};
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      o.method == 'POST' && !o.uri.path.endsWith('/attendance/face') ? 201 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeEmbedder implements FaceEmbedder {
  _FakeEmbedder({this.available = true, this.outcome});

  final bool available;
  FaceEmbedOutcome? outcome;
  var embedCalls = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<FaceEmbedOutcome> embed(Uint8List jpeg) async {
    embedCalls++;
    return outcome!;
  }
}

List<double> _unitVector() => [1.0, ...List<double>.filled(faceEmbeddingSize - 1, 0)];

Future<(ApiGuruRepository, _Adapter)> _repo(FaceEmbedder? embedder) async {
  final adapter = _Adapter();
  final tokens = MemoryTokenStorage();
  await tokens.write('tok');
  final repo = ApiGuruRepository(
    ApiClient(
      tokens: tokens,
      dio: Dio()..httpClientAdapter = adapter,
      baseUrl: 'http://api.test/api/v1',
    ),
    faceEmbedder: embedder,
  );
  return (repo, adapter);
}

void main() {
  group('faceCropBox', () {
    test('margin proporsional: wajah 100 px memakai ~7 px per sisi', () {
      final box = faceCropBox(
        left: 100, top: 100, right: 200, bottom: 200, imageWidth: 1000, imageHeight: 1000,
      );
      expect(box, (left: 92, top: 92, right: 207, bottom: 207));
    });

    test('margin proporsional: wajah besar memakai margin lebih lebar', () {
      final box = faceCropBox(
        left: 200, top: 200, right: 400, bottom: 400, imageWidth: 1000, imageHeight: 1000,
      );
      expect(box, (left: 185, top: 185, right: 414, bottom: 414));
    });

    test('margin proporsional: wajah kecil memakai margin lebih sempit', () {
      final box = faceCropBox(
        left: 100, top: 100, right: 140, bottom: 140, imageWidth: 1000, imageHeight: 1000,
      );
      expect(box, (left: 97, top: 97, right: 142, bottom: 142));
    });

    test('dipotong ke batas gambar', () {
      final box = faceCropBox(
        left: 2, top: 3, right: 990, bottom: 995, imageWidth: 1000, imageHeight: 1000,
      );
      expect(box, (left: 0, top: 0, right: 1000, bottom: 1000));
    });

    test('membulatkan ke bawah seperti int() di backend', () {
      final box = faceCropBox(
        left: 100.9, top: 100.9, right: 200.9, bottom: 200.9, imageWidth: 1000, imageHeight: 1000,
      );
      expect(box, (left: 93, top: 93, right: 208, bottom: 208));
    });
  });

  group('laplacianVariance', () {
    Uint8List solid(int value, int w, int h) => Uint8List(w * h * 3)..fillRange(0, w * h * 3, value);

    test('gambar rata (buram/kosong) bernilai 0', () {
      expect(laplacianVariance(solid(128, 32, 32), 32, 32), 0);
    });

    test('pola papan catur sangat tajam, jauh di atas ambang', () {
      const w = 32, h = 32;
      final rgb = Uint8List(w * h * 3);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final v = (x + y).isEven ? 255 : 0;
          final i = (y * w + x) * 3;
          rgb[i] = rgb[i + 1] = rgb[i + 2] = v;
        }
      }
      expect(laplacianVariance(rgb, w, h), greaterThan(faceMinSharpness * 100));
    });

    test('gambar terlalu kecil atau data kurang tidak error', () {
      expect(laplacianVariance(Uint8List(12), 2, 2), 0);
      expect(laplacianVariance(Uint8List(5), 32, 32), 0);
    });
  });

  group('faceModelInput', () {
    test('memakai piksel mentah 0-255 sebagai float32 (praproses ada di dalam model)', () {
      const n = faceInputSize * faceInputSize * 3;
      final rgb = Uint8List.fromList([for (var i = 0; i < n; i++) i % 256]);
      final input = faceModelInput(rgb);
      expect(input.length, n);
      expect(input[0], 0);
      expect(input[255], 255);
      expect(input[n - 1], (n - 1) % 256);
    });

    test('menolak ukuran crop yang salah', () {
      expect(() => faceModelInput(Uint8List(10)), throwsArgumentError);
    });
  });

  group('l2Normalize', () {
    test('menormalkan ke panjang 1', () {
      final v = l2Normalize([3, 4])!;
      expect(v[0], closeTo(0.6, 1e-12));
      expect(v[1], closeTo(0.8, 1e-12));
    });

    test('vektor nol atau tidak terbatas ditolak', () {
      expect(l2Normalize([0, 0, 0]), isNull);
      expect(l2Normalize([1, double.nan]), isNull);
      expect(l2Normalize([1, double.infinity]), isNull);
    });
  });

  group('ApiGuruRepository + model di HP', () {
    final photo = Uint8List.fromList([1, 2, 3]);

    test('pindai: mengirim embedding dan model_version, BUKAN foto', () async {
      final embedder = _FakeEmbedder(outcome: FaceEmbedded(FaceEmbedding(_unitVector())));
      final (repo, adapter) = await _repo(embedder);

      await repo.recognizeFace(classCode: '5A', image: photo);

      expect(adapter.requests, ['POST /api/v1/guru/classes/5A/attendance/face']);
      expect(adapter.fileNames.single, isEmpty);
      expect(adapter.fields.single['model_version'], faceModelVersion);
      final sent = jsonDecode(adapter.fields.single['embedding']!) as List;
      expect(sent.length, faceEmbeddingSize);
      expect(sent.first, 1.0);
    });

    test('daftar wajah: mengirim embedding, bukan foto', () async {
      final embedder = _FakeEmbedder(outcome: FaceEmbedded(FaceEmbedding(_unitVector())));
      final (repo, adapter) = await _repo(embedder);

      final result = await repo.enrollFace(classCode: '5A', studentId: 1, image: photo);

      expect(result.photoCount, 1);
      expect(adapter.fileNames.first, isEmpty);
      expect(adapter.fields.first.keys, containsAll(['embedding', 'model_version']));
      expect(adapter.fields.first.containsKey('foto'), isFalse);
    });

    test('pindai tanpa wajah: tidak dikenali, tanpa memanggil server', () async {
      final embedder = _FakeEmbedder(outcome: const FaceNotFound('Tidak ada wajah pada gambar.'));
      final (repo, adapter) = await _repo(embedder);

      final result = await repo.recognizeFace(classCode: '5A', image: photo);

      expect(result, isA<FaceNotRecognized>());
      expect(adapter.requests, isEmpty);
    });

    test('daftar wajah tanpa wajah: ApiException 422 seperti penolakan server', () async {
      final embedder = _FakeEmbedder(outcome: const FaceNotFound('Tidak ada wajah pada gambar.'));
      final (repo, adapter) = await _repo(embedder);

      await expectLater(
        repo.enrollFace(classCode: '5A', studentId: 1, image: photo),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 422)
              .having((e) => e.type, 'type', ApiErrorType.validation)
              // Alasan spesifik dari embedder diteruskan apa adanya, seperti
              // penolakan server (mis. "Wajah terlalu kecil").
              .having((e) => e.message, 'message', 'Tidak ada wajah pada gambar.')
              .having(
                (e) => e.fieldErrors,
                'fieldErrors',
                containsPair('foto', 'Wajah tidak terdeteksi.'),
              ),
        ),
      );
      expect(adapter.requests, isEmpty);
    });

    test('model belum tersedia: kembali mengirim foto ke server', () async {
      final embedder = _FakeEmbedder(available: false);
      final (repo, adapter) = await _repo(embedder);

      await repo.recognizeFace(classCode: '5A', image: photo);

      expect(embedder.embedCalls, 0);
      expect(adapter.fileNames.single, ['foto']);
      expect(adapter.fields.single.containsKey('embedding'), isFalse);
    });

    test('tanpa FaceEmbedder sama sekali: perilaku lama (foto)', () async {
      final (repo, adapter) = await _repo(null);

      await repo.enrollFace(classCode: '5A', studentId: 1, image: photo);

      expect(adapter.fileNames.first, ['foto']);
    });

    test('UnavailableFaceEmbedder (web) tidak pernah dianggap siap', () async {
      const embedder = UnavailableFaceEmbedder();
      expect(await embedder.isAvailable(), isFalse);
      expect(() => embedder.embed(photo), throwsStateError);
    });
  });
}
