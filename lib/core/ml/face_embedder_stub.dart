import 'face_embedder.dart';

/// Web: tidak ada ML perangkat. Foto dikirim ke server.
FaceEmbedder createFaceEmbedder() => const UnavailableFaceEmbedder();
