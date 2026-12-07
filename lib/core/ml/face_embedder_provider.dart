import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'face_embedder.dart';
import 'face_embedder_factory.dart';

/// Satu instance seumur aplikasi; model baru dimuat saat pemakaian pertama.
final faceEmbedderProvider = Provider<FaceEmbedder>((ref) => createFaceEmbedder());
