import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

/// Pemantau ekspresi wajah berbasis kamera depan & ML Kit (on-device).
///
/// Tidak ada foto atau video yang disimpan ke penyimpanan; hanya nilai fitur
/// numerik (senyum, keterbukaan mata, dan sudut kepala) yang dihitung di memori.
class FaceMonitor {
  CameraController? _controller;
  FaceDetector? _detector;
  bool _processing = false;
  DateTime _lastProcessed = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _lastFaceSeenAt;

  double? _latestScore;
  String _latestDetail = 'Kamera tidak aktif';
  bool _available = false;

  double? _prevYaw;
  double? _prevRoll;

  bool get isAvailable => _available;

  /// Mengembalikan skor ketegangan wajah (0-100) jika wajah terdeteksi dalam
  /// 6 detik terakhir, atau null bila wajah tidak terlihat / kamera nonaktif.
  double? get currentScore {
    if (!_available || _lastFaceSeenAt == null) return null;
    if (DateTime.now().difference(_lastFaceSeenAt!).inSeconds > 6) {
      return null;
    }
    return _latestScore;
  }

  String get currentDetail {
    if (!_available) return _latestDetail;
    if (_lastFaceSeenAt == null ||
        DateTime.now().difference(_lastFaceSeenAt!).inSeconds > 6) {
      return 'Wajah tidak terlihat di kamera';
    }
    return _latestDetail;
  }

  Future<bool> start() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        _latestDetail = 'Kamera tidak tersedia di perangkat';
        _available = false;
        return false;
      }

      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        front,
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );

      await controller.initialize();

      final detector = FaceDetector(
        options: FaceDetectorOptions(
          enableClassification: true,
          enableTracking: true,
          performanceMode: FaceDetectorMode.fast,
        ),
      );

      _controller = controller;
      _detector = detector;
      _available = true;
      _latestDetail = 'Menunggu deteksi wajah...';

      await controller.startImageStream(
        (image) => _onCameraImage(image, front),
      );
      return true;
    } catch (e) {
      debugPrint('FaceMonitor gagal dimulai (kamera opsional): $e');
      _latestDetail = 'Izin kamera ditolak atau kamera tidak tersedia';
      _available = false;
      await stop();
      return false;
    }
  }

  Future<void> _onCameraImage(
    CameraImage image,
    CameraDescription camera,
  ) async {
    if (_processing || _detector == null) return;

    final now = DateTime.now();
    if (now.difference(_lastProcessed).inMilliseconds < 1200) return;

    _processing = true;
    _lastProcessed = now;

    try {
      final inputImage = _toInputImage(image, camera);
      if (inputImage == null) return;

      final faces = await _detector!.processImage(inputImage);
      if (faces.isEmpty) {
        _latestScore = null;
        return;
      }

      final face = faces.first;
      _lastFaceSeenAt = now;

      final smile = face.smilingProbability;
      final leftEye = face.leftEyeOpenProbability;
      final rightEye = face.rightEyeOpenProbability;
      final yaw = face.headEulerAngleY ?? 0.0;
      final roll = face.headEulerAngleZ ?? 0.0;

      // Hitung indikator ketegangan wajah (0-100):
      // 1) Tidak tersenyum / ekspresi datar-tegang berkontribusi lebih tinggi.
      final flatFactor = smile != null ? (1.0 - smile).clamp(0.0, 1.0) : 0.5;

      // 2) Mata terbuka lebar (> 0.85) atau kedipan tegang memberi kontribusi sedang.
      double eyeFactor = 0.3;
      if (leftEye != null && rightEye != null) {
        final avgEye = (leftEye + rightEye) / 2.0;
        eyeFactor = avgEye > 0.85 ? 0.75 : (avgEye < 0.25 ? 0.6 : 0.25);
      }

      // 3) Perubahan sudut kepala cepat (gelisah).
      double headDelta = 0.0;
      if (_prevYaw != null && _prevRoll != null) {
        headDelta =
            ((yaw - _prevYaw!).abs() + (roll - _prevRoll!).abs()) / 30.0;
      }
      _prevYaw = yaw;
      _prevRoll = roll;
      final headFactor = headDelta.clamp(0.0, 1.0);

      final rawScore =
          (flatFactor * 45.0) + (eyeFactor * 30.0) + (headFactor * 25.0);
      final boundedScore = rawScore.clamp(0.0, 100.0).toDouble();
      // Smoothing temporal mengurangi perubahan skor akibat satu frame
      // berkedip atau perubahan sudut kepala yang sangat singkat.
      _latestScore = _latestScore == null
          ? boundedScore
          : (_latestScore! * 0.7) + (boundedScore * 0.3);

      final smilePct = smile != null ? '${(smile * 100).round()}%' : '-';
      final eyePct = (leftEye != null && rightEye != null)
          ? '${(((leftEye + rightEye) / 2) * 100).round()}%'
          : '-';
      _latestDetail =
          'Wajah terdeteksi (senyum $smilePct, mata terbuka $eyePct)';
    } catch (e) {
      debugPrint('FaceMonitor error proses frame: $e');
    } finally {
      _processing = false;
    }
  }

  InputImage? _toInputImage(CameraImage image, CameraDescription camera) {
    final rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null ||
        (Platform.isAndroid && format != InputImageFormat.nv21) ||
        (Platform.isIOS && format != InputImageFormat.bgra8888)) {
      if (image.planes.isEmpty) return null;
    }

    final WriteBuffer allBytes = WriteBuffer();
    for (final Plane plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }
    final Uint8List bytes = allBytes.done().buffer.asUint8List();

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format ?? InputImageFormat.nv21,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  Future<void> stop() async {
    _available = false;
    _latestScore = null;
    _lastFaceSeenAt = null;
    _prevYaw = null;
    _prevRoll = null;

    final controller = _controller;
    _controller = null;
    if (controller != null) {
      try {
        if (controller.value.isStreamingImages) {
          await controller.stopImageStream();
        }
      } catch (_) {}
      try {
        await controller.dispose();
      } catch (_) {}
    }

    final detector = _detector;
    _detector = null;
    if (detector != null) {
      try {
        await detector.close();
      } catch (_) {}
    }
  }
}
