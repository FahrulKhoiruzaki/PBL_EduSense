import 'face_analyzer.dart';

/// Web: tidak ada analisis di perangkat; layar memakai perilaku lama.
FaceAnalyzer createFaceAnalyzer() => const UnavailableFaceAnalyzer();
