import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'face_embedder.dart';

FaceEmbedder createFaceEmbedder() => DeviceFaceEmbedder();

/// Embedding wajah di HP: ML Kit mendeteksi wajah, crop 160x160, lalu FaceNet TFLite
/// (`assets/ml/facenet_vggface2_512.tflite`) menghasilkan vektor 512-d.
///
/// Pipeline mengikuti `FaceNetEmbedder` di backend: margin 20 px, wajah terbesar, resize
/// 160x160, gerbang ukuran dan ketajaman yang sama. Bedanya hanya detektor (ML Kit, bukan
/// MTCNN), sehingga skor di HP dapat sedikit bergeser; validasi dengan foto siswa nyata.
class DeviceFaceEmbedder implements FaceEmbedder {
  Future<bool>? _ready;
  Interpreter? _interpreter;
  FaceDetector? _detector;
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
      _interpreter = interpreter;
      _detector = FaceDetector(
        options: FaceDetectorOptions(performanceMode: FaceDetectorMode.accurate),
      );
      return true;
    } catch (e) {
      // Paling umum: berkas model belum ada di assets/ml/. Aplikasi lanjut dengan server.
      debugPrint('FaceEmbedder: model perangkat tidak tersedia ($e). Memakai server.');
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
      throw StateError('FaceEmbedder tidak tersedia; periksa isAvailable() dulu.');
    }

    final decoded = img.decodeImage(jpeg);
    if (decoded == null) return const FaceNotFound('Berkas bukan gambar yang valid.');
    var image = img.bakeOrientation(decoded);
    final longest = image.width > image.height ? image.width : image.height;
    if (longest > faceMaxImageSide) {
      image = image.width >= image.height
          ? img.copyResize(image, width: faceMaxImageSide, interpolation: img.Interpolation.linear)
          : img.copyResize(image, height: faceMaxImageSide, interpolation: img.Interpolation.linear);
    }

    final face = await _largestFace(image);
    if (face == null) return const FaceNotFound('Tidak ada wajah pada gambar.');
    if (face.width < faceMinPixels || face.height < faceMinPixels) {
      return const FaceNotFound('Wajah terlalu kecil. Dekatkan kamera.');
    }

    final box = faceCropBox(
      left: face.left,
      top: face.top,
      right: face.right,
      bottom: face.bottom,
      imageWidth: image.width,
      imageHeight: image.height,
    );
    final cropWidth = box.right - box.left;
    final cropHeight = box.bottom - box.top;
    if (cropWidth <= 0 || cropHeight <= 0) {
      return const FaceNotFound('Tidak ada wajah pada gambar.');
    }

    final crop = img.copyResize(
      img.copyCrop(image, x: box.left, y: box.top, width: cropWidth, height: cropHeight),
      width: faceInputSize,
      height: faceInputSize,
      interpolation: img.Interpolation.linear,
    );
    final rgb = crop.getBytes(order: img.ChannelOrder.rgb);

    if (laplacianVariance(rgb, faceInputSize, faceInputSize) < faceMinSharpness) {
      return const FaceNotFound('Foto terlalu buram. Ulangi pengambilan foto.');
    }

    final input = faceModelInput(rgb).reshape<double>([1, faceInputSize, faceInputSize, 3]);
    final output = [List<double>.filled(faceEmbeddingSize, 0)];
    _interpreter!.run(input, output);

    final vector = l2Normalize(output[0]);
    if (vector == null) return const FaceNotFound('Embedding wajah tidak valid.');
    return FaceEmbedded(FaceEmbedding(vector));
  }

  /// Wajah terbesar (piksel pada gambar yang sudah diputar sesuai EXIF), atau `null`.
  ///
  /// ML Kit hanya menerima berkas, jadi gambar yang sudah dinormalkan orientasinya ditulis
  /// ke berkas sementara. Crop untuk model tetap diambil dari piksel asli, bukan dari berkas ini.
  Future<({double left, double top, double right, double bottom, double width, double height})?>
      _largestFace(img.Image image) async {
    final dir = await Directory.systemTemp.createTemp('wajah_');
    try {
      final file = File('${dir.path}/frame.jpg');
      await file.writeAsBytes(img.encodeJpg(image, quality: 92));
      final faces = await _detector!.processImage(InputImage.fromFilePath(file.path));
      if (faces.isEmpty) return null;

      final largest = faces.reduce((a, b) {
        final areaA = a.boundingBox.width * a.boundingBox.height;
        final areaB = b.boundingBox.width * b.boundingBox.height;
        return areaA >= areaB ? a : b;
      });
      final r = largest.boundingBox;
      return (
        left: r.left,
        top: r.top,
        right: r.right,
        bottom: r.bottom,
        width: r.width,
        height: r.height,
      );
    } finally {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Berkas sementara; sistem akan membersihkannya.
      }
    }
  }
}
