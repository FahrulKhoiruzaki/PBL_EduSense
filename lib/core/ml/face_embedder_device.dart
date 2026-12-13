import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'face_embedder.dart';
import 'face_frame.dart';
import 'face_frame_device.dart';
import 'face_guide.dart';

FaceEmbedder createFaceEmbedder() => DeviceFaceEmbedder();

/// Embedding wajah di HP: ML Kit mendeteksi wajah, crop 160x160, lalu FaceNet TFLite
/// (`assets/ml/facenet_vggface2_512.tflite`) menghasilkan vektor 512-d.
///
/// Pipeline mengikuti `FaceNetEmbedder` di backend: margin proporsional 20/140 dari sisi wajah,
/// koreksi kemiringan kepala dari posisi mata, resize 160x160, gerbang ukuran/kecerahan/
/// kontras/ketajaman yang sama, dan pemilihan wajah dengan [selectGuideFace] (paling dekat
/// pusat panduan) supaya sama dengan wajah yang divalidasi overlay kamera. Bedanya hanya
/// detektor (ML Kit, bukan MTCNN), sehingga skor di HP dapat sedikit bergeser; kalibrasi
/// dengan data uji nyata lewat `backend/scripts/scan_metrics.py`.
class DeviceFaceEmbedder implements FaceEmbedder {
  Future<bool>? _ready;
  Interpreter? _interpreter;
  FaceFrameDetector? _detector;
  Future<void> _tail = Future<void>.value();

  @override
  Future<bool> isAvailable() => _ready ??= _load();

  Future<bool> _load() async {
    // ML Kit hanya ada di Android/iOS. Desktop dan web memakai server.
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return false;
    try {
      final interpreter = await Interpreter.fromAsset(
        faceModelAsset,
        options: InterpreterOptions()..threads = 2,
      );
      final inputShape = interpreter.getInputTensor(0).shape;
      final outputShape = interpreter.getOutputTensor(0).shape;
      if (!listEquals(inputShape, [1, faceInputSize, faceInputSize, 3]) ||
          !listEquals(outputShape, [1, faceEmbeddingSize])) {
        debugPrint(
          'FaceEmbedder: bentuk model tidak cocok (input $inputShape, output $outputShape). '
          'Pakai berkas dari notebook 00 Bagian 10.',
        );
        interpreter.close();
        return false;
      }
      final detector = FaceFrameDetector(mode: FaceDetectorMode.accurate);
      if (!await detector.isAvailable()) {
        interpreter.close();
        await detector.dispose();
        return false;
      }
      _interpreter = interpreter;
      _detector = detector;
      return true;
    } catch (e) {
      // Paling umum: berkas model belum ada di assets/ml/. Aplikasi lanjut dengan server.
      debugPrint(
        'FaceEmbedder: model perangkat tidak tersedia ($e). Memakai server.',
      );
      return false;
    }
  }

  @override
  Future<FaceEmbedOutcome> embed(Uint8List jpeg) {
    // Interpreter tidak aman dipakai paralel; antrekan pemanggilan.
    final run = _tail.then((_) => _embed(jpeg));
    _tail = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  Future<FaceEmbedOutcome> _embed(Uint8List jpeg) async {
    if (!await isAvailable()) {
      throw StateError(
        'FaceEmbedder tidak tersedia; periksa isAvailable() dulu.',
      );
    }

    final frame = decodeFaceFrame(jpeg, maxSide: faceMaxImageSide);
    if (frame == null) {
      return const FaceNotFound('Berkas bukan gambar yang valid.');
    }
    final image = frame.image;
    debugPrint('Embedder: frame ${image.width}x${image.height}.');

    final faces = await _detector!.detect(image);
    if (faces.isEmpty) {
      debugPrint('Embedder: tidak ada wajah terdeteksi.');
      return const FaceNotFound('Tidak ada wajah pada gambar.');
    }

    final index = selectGuideFace(boxes: [for (final face in faces) face.box]);
    final face = faces[index];
    debugPrint(
      'Embedder: ${faces.length} wajah, dipilih #${index + 1} '
      '${(face.box.width * image.width).toStringAsFixed(0)}x'
      '${(face.box.height * image.height).toStringAsFixed(0)} px.',
    );
    if (face.box.width * image.width < faceMinPixels ||
        face.box.height * image.height < faceMinPixels) {
      return const FaceNotFound('Wajah terlalu kecil. Dekatkan kamera.');
    }

    final box = faceCropBox(
      left: face.box.left * image.width,
      top: face.box.top * image.height,
      right: (face.box.left + face.box.width) * image.width,
      bottom: (face.box.top + face.box.height) * image.height,
      imageWidth: image.width,
      imageHeight: image.height,
    );
    final crop = alignedFaceCrop(
      image: image,
      box: box,
      leftEye: face.leftEye,
      rightEye: face.rightEye,
    );
    if (crop == null) {
      return const FaceNotFound('Tidak ada wajah pada gambar.');
    }
    final rgb = crop.getBytes(order: img.ChannelOrder.rgb);

    // Gerbang kualitas sama persis dengan overlay panduan, supaya foto yang
    // ditolak/diterima di layar juga ditolak/diterima model.
    final problem = faceQualityProblem(
      imageMetrics(rgb, faceInputSize, faceInputSize),
    );
    if (problem != null) {
      debugPrint('Embedder: crop ditolak (${problem.$1.name}).');
      return FaceNotFound(problem.$2);
    }

    final input = faceModelInput(rgb)
        .reshape<double>([1, faceInputSize, faceInputSize, 3]);
    final output = [List<double>.filled(faceEmbeddingSize, 0)];
    _interpreter!.run(input, output);

    final vector = l2Normalize(output[0]);
    if (vector == null) {
      return const FaceNotFound('Embedding wajah tidak valid.');
    }
    debugPrint('Embedder: embedding ${vector.length}-d selesai.');
    return FaceEmbedded(FaceEmbedding(vector));
  }
}
