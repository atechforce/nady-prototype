import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:record/record.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'face_monitor.dart';

/// Sumber sinyal yang dipakai mesin deteksi (mengacu UC-008 sampai UC-012).
enum SourceId { voiceTone, speechRate, breathing, movement, face }

enum EngineStatus { calibrating, insufficientData, normal, watchful, detected }

class SourceReading {
  final SourceId id;
  final String title;
  final String detail; // fitur mentah atau alasan tidak tersedia
  final double? score; // 0-100, null = tidak tersedia
  final double weight; // bobot efektif

  const SourceReading({
    required this.id,
    required this.title,
    required this.detail,
    required this.score,
    required this.weight,
  });
}

class EngineSnapshot {
  final EngineStatus status;
  final double? composite; // skor gabungan 0-100
  final List<SourceReading> sources;
  final bool lowAccuracy;
  final int calibrationLeft;
  final bool noisy;
  final bool moving;
  final int availableSources;

  const EngineSnapshot({
    required this.status,
    required this.composite,
    required this.sources,
    required this.lowAccuracy,
    required this.calibrationLeft,
    required this.noisy,
    required this.moving,
    required this.availableSources,
  });
}

class _Frame {
  final double db;
  final double rms;
  final double zcr;
  final double? pitch;
  _Frame(this.db, this.rms, this.zcr, this.pitch);
}

class _Accel {
  final int t;
  final double m;
  _Accel(this.t, this.m);
}

class _Stat {
  final double mean;
  final double std;
  const _Stat(this.mean, this.std);
}

/// Mesin deteksi berbasis aturan (rule-based), berjalan di perangkat.
///
/// PENTING: ini BUKAN model AI yang tervalidasi klinis dan BUKAN diagnosis
/// medis. Mesin membandingkan fitur suara dan gerak dengan baseline pengguna
/// (kalibrasi di awal sesi), lalu menggabungkannya dengan bobot.
/// Audio tidak direkam atau disimpan: hanya fitur numerik yang dihitung
/// di memori (sesuai persyaratan Safety di SRS).
class AnxietyEngine {
  static const int sampleRate = 16000;
  static const int frameSize = 480; // 30 ms
  static const double frameSec = frameSize / sampleRate;
  static const int windowSeconds = 20;
  static const int analysisEverySeconds = 2;

  // Konstanta demo. SRS menyebut durasi minimum "beberapa menit";
  // dipercepat agar mudah didemonstrasikan.
  static const int calibrationSeconds = 30;
  static const int sustainSeconds = 20;

  static const double detectThreshold = 60;
  static const double watchThreshold = 45;
  static const double noisyFloorDb = -35;
  static const double movingActivity = 1.5;

  static const Map<SourceId, double> _baseWeight = {
    SourceId.voiceTone: 0.25,
    SourceId.speechRate: 0.15,
    SourceId.breathing: 0.20,
    SourceId.movement: 0.20,
    SourceId.face: 0.20,
  };

  // Nilai awal umum bila baseline pengguna belum terbentuk (akurasi rendah).
  static const _Stat _priorPitch = _Stat(160, 35);
  static const _Stat _priorCv = _Stat(0.15, 0.06);
  static const _Stat _priorRate = _Stat(4.5, 1.2);
  static const _Stat _priorBreath = _Stat(14, 5);
  static const _Stat _priorJitter = _Stat(0.05, 0.03);

  final void Function(EngineSnapshot snapshot) onUpdate;
  AnxietyEngine({required this.onUpdate});

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _audioSub;
  StreamSubscription<UserAccelerometerEvent>? _accelSub;
  final FaceMonitor _faceMonitor = FaceMonitor();
  Timer? _timer;

  final List<int> _bytes = [];
  final ListQueue<_Frame> _frames = ListQueue<_Frame>();
  final ListQueue<_Accel> _accel = ListQueue<_Accel>();
  final Stopwatch _clock = Stopwatch();

  int _tick = 0;
  int _aboveSeconds = 0;
  bool _calibrated = false;
  bool _usedPrior = false;

  final List<double> _calPitch = [];
  final List<double> _calCv = [];
  final List<double> _calInt = [];
  final List<double> _calRate = [];
  final List<double> _calBreath = [];
  final List<double> _calJitter = [];
  final List<double> _calFace = [];

  _Stat? _bPitch;
  _Stat? _bCv;
  _Stat? _bInt;
  _Stat? _bRate;
  _Stat? _bBreath;
  _Stat? _bJitter;
  _Stat? _bFace;
  double? _smoothedComposite;

  /// Mulai mendengarkan mikrofon dan sensor gerak.
  /// Mengembalikan false jika izin mikrofon ditolak.
  Future<bool> start() async {
    _resetAnalysisState();
    final recorder = AudioRecorder();
    final granted = await recorder.hasPermission();
    if (!granted) {
      await recorder.dispose();
      return false;
    }
    _recorder = recorder;
    final stream = await recorder.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: sampleRate,
      numChannels: 1,
    ));
    _audioSub = stream.listen(_onAudio, onError: (_) {});
    try {
      _accelSub = userAccelerometerEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).listen(_onAccel, onError: (_) {});
    } catch (_) {
      // Sensor gerak tidak tersedia: sumber gerakan ditandai "tidak tersedia".
    }
    unawaited(_faceMonitor.start());
    _clock
      ..reset()
      ..start();
    _timer = Timer.periodic(
      const Duration(seconds: analysisEverySeconds),
      (_) => _analyze(),
    );
    return true;
  }

  Future<void> stop() async {
    _timer?.cancel();
    await _audioSub?.cancel();
    await _accelSub?.cancel();
    await _faceMonitor.stop();
    try {
      await _recorder?.stop();
    } catch (_) {}
    try {
      await _recorder?.dispose();
    } catch (_) {}
    _recorder = null;
    _clock.stop();
    _frames.clear();
    _accel.clear();
    _bytes.clear();
    _smoothedComposite = null;
  }

  void _resetAnalysisState() {
    _tick = 0;
    _aboveSeconds = 0;
    _calibrated = false;
    _usedPrior = false;
    _smoothedComposite = null;
    _calPitch.clear();
    _calCv.clear();
    _calInt.clear();
    _calRate.clear();
    _calBreath.clear();
    _calJitter.clear();
    _calFace.clear();
    _bPitch = null;
    _bCv = null;
    _bInt = null;
    _bRate = null;
    _bBreath = null;
    _bJitter = null;
    _bFace = null;
  }

  /// Dipanggil setelah peringatan dikirim atau dibatalkan.
  void resetSustain() {
    _aboveSeconds = 0;
  }

  // ---------------------------------------------------------------------
  // Pengambilan data
  // ---------------------------------------------------------------------

  void _onAccel(UserAccelerometerEvent e) {
    final m = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
    final t = _clock.elapsedMilliseconds;
    _accel.addLast(_Accel(t, m));
    while (_accel.isNotEmpty && _accel.first.t < t - windowSeconds * 1000) {
      _accel.removeFirst();
    }
  }

  void _onAudio(Uint8List data) {
    _bytes.addAll(data);
    const need = frameSize * 2;
    final maxFrames = (windowSeconds / frameSec).round();
    while (_bytes.length >= need) {
      final x = List<double>.filled(frameSize, 0);
      for (int i = 0; i < frameSize; i++) {
        int v = _bytes[2 * i] | (_bytes[2 * i + 1] << 8);
        if (v >= 32768) v -= 65536;
        x[i] = v / 32768.0;
      }
      _bytes.removeRange(0, need);
      _frames.addLast(_processFrame(x));
      while (_frames.length > maxFrames) {
        _frames.removeFirst();
      }
    }
  }

  _Frame _processFrame(List<double> x) {
    final n = x.length;
    double sum = 0;
    int zc = 0;
    for (int i = 0; i < n; i++) {
      sum += x[i] * x[i];
      if (i > 0 && ((x[i] >= 0) != (x[i - 1] >= 0))) zc++;
    }
    final rms = math.sqrt(sum / n);
    final db = 20 * math.log(rms + 1e-9) / math.ln10;
    final zcr = zc / (n - 1);

    double? pitch;
    if (db > -55 && sum > 0) {
      double best = 0;
      int bestLag = 0;
      // Rentang pitch suara manusia sekitar 70 sampai 400 Hz.
      for (int lag = 40; lag <= 228; lag++) {
        double r = 0;
        for (int i = 0; i + lag < n; i++) {
          r += x[i] * x[i + lag];
        }
        if (r > best) {
          best = r;
          bestLag = lag;
        }
      }
      if (bestLag > 0 && best / sum > 0.35 && zcr < 0.25) {
        pitch = sampleRate / bestLag;
      }
    }
    return _Frame(db, rms, zcr, pitch);
  }

  // ---------------------------------------------------------------------
  // Utilitas statistik
  // ---------------------------------------------------------------------

  static double _mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;

  static double _std(List<double> v, double mean) {
    double s = 0;
    for (final x in v) {
      s += (x - mean) * (x - mean);
    }
    return math.sqrt(s / v.length);
  }

  static double _percentile(List<double> v, double p) {
    final s = List<double>.from(v)..sort();
    return s[((s.length - 1) * p).round()];
  }

  static _Stat? _stat(List<double> v, double minStd) {
    if (v.length < 3) return null;
    final m = _mean(v);
    return _Stat(m, math.max(_std(v, m), minStd));
  }

  static double _score(double z) =>
      ((z - 0.5) * 40).clamp(0.0, 100.0).toDouble();

  void _finalizeBaseline() {
    _calibrated = true;
    _bPitch = _stat(_calPitch, 8);
    _bCv = _stat(_calCv, 0.04);
    _bInt = _stat(_calInt, 3);
    _bRate = _stat(_calRate, 0.5);
    _bBreath = _stat(_calBreath, 3);
    _bJitter = _stat(_calJitter, 0.02);
    _bFace = _stat(_calFace, 5);
    _usedPrior = _bPitch == null ||
        _bRate == null ||
        _bBreath == null ||
        _bJitter == null;
  }

  // ---------------------------------------------------------------------
  // Analisis berkala (UC-008 sampai UC-012)
  // ---------------------------------------------------------------------

  void _analyze() {
    _tick++;
    final elapsed = _tick * analysisEverySeconds;
    final frames = _frames.toList(growable: false);

    double? pitchMean;
    double? pitchCv;
    double? intensity;
    double? rate;
    double? breathRate;
    bool noisy = false;

    if (frames.length >= 100) {
      final n = frames.length;
      final dbs = frames.map((f) => f.db).toList();
      final floorDb = _percentile(dbs, 0.10);
      noisy = floorDb > noisyFloorDb;
      final thr = math.max(floorDb + 10, -50.0);

      // Nada suara (UC-009): pitch rata-rata, variasi pitch, intensitas.
      final voiced =
          frames.where((f) => f.pitch != null && f.db >= thr).toList();
      if (voiced.length >= 20) {
        final ps = voiced.map((f) => f.pitch!).toList();
        pitchMean = _mean(ps);
        pitchCv = _std(ps, pitchMean) / pitchMean;
        intensity = _mean(voiced.map((f) => f.db).toList());
      }

      // Kecepatan bicara (UC-010): puncak envelope energi ~ suku kata.
      final env = List<double>.generate(n, (i) {
        final a = frames[math.max(0, i - 1)].rms;
        final b = frames[i].rms;
        final c = frames[math.min(n - 1, i + 1)].rms;
        return (a + b + c) / 3;
      });
      final thrLin = math.pow(10, thr / 20).toDouble();
      int peaks = 0;
      int lastPeak = -100;
      for (int i = 3; i < n - 3; i++) {
        if (env[i] >= thrLin &&
            env[i] > env[i - 1] &&
            env[i] >= env[i + 1] &&
            i - lastPeak >= 4) {
          final valley = math.min(env[i - 3], env[i + 3]);
          if (env[i] >= valley * 1.25) {
            peaks++;
            lastPeak = i;
          }
        }
      }
      final speechSec = frames.where((f) => f.db >= thr).length * frameSec;
      if (speechSec >= 1.5 && peaks >= 3) {
        rate = peaks / speechSec;
      }

      // Jeda napas (UC-011): kejadian bunyi mirip napas (bising halus,
      // energi di antara lantai derau dan ambang bicara).
      int events = 0;
      int run = 0;
      for (final f in frames) {
        final isBreath = f.pitch == null &&
            f.db >= floorDb + 3 &&
            f.db < thr &&
            f.zcr >= 0.12;
        if (isBreath) {
          run++;
        } else {
          if (run >= 5 && run <= 40) events++;
          run = 0;
        }
      }
      if (run >= 5 && run <= 40) events++;
      final windowSec = n * frameSec;
      if (windowSec >= 10 && events >= 2) {
        breathRate = events / windowSec * 60;
      }
    }

    // Gerakan atau getaran tangan (akselerometer).
    double? jitter;
    double activity = 0;
    bool moving = false;
    if (_accel.length >= 100) {
      final a = _accel.toList(growable: false);
      double s2 = 0;
      double d2 = 0;
      for (int i = 0; i < a.length; i++) {
        s2 += a[i].m * a[i].m;
        if (i > 0) {
          final d = a[i].m - a[i - 1].m;
          d2 += d * d;
        }
      }
      activity = math.sqrt(s2 / a.length);
      jitter = math.sqrt(d2 / (a.length - 1));
      moving = activity > movingActivity;
    }

    // Kalibrasi baseline pengguna di awal sesi.
    final calibrating = elapsed < calibrationSeconds;
    if (calibrating) {
      if (pitchMean != null && pitchCv != null && intensity != null) {
        // Baseline hanya dibentuk dari kondisi suara yang cukup bersih.
        if (!noisy) {
          _calPitch.add(pitchMean);
          _calCv.add(pitchCv);
          _calInt.add(intensity);
        }
      }
      if (rate != null) _calRate.add(rate);
      if (breathRate != null) _calBreath.add(breathRate);
      if (jitter != null && !moving) _calJitter.add(jitter);
      final faceScore = _faceMonitor.currentScore;
      if (faceScore != null) _calFace.add(faceScore);
    } else if (!_calibrated) {
      _finalizeBaseline();
    }

    // Skor per sumber (0-100), null = tidak tersedia.
    double? sVoice;
    double? sRate;
    double? sBreath;
    double? sMove;
    String dVoice;
    String dRate;
    String dBreath;
    String dMove;

    final bp = _bPitch ?? _priorPitch;
    final bc = _bCv ?? _priorCv;
    final br = _bRate ?? _priorRate;
    final bb = _bBreath ?? _priorBreath;
    final bj = _bJitter ?? _priorJitter;
    final bi = _bInt;

    dVoice = noisy
        ? 'Terlalu bising, bobot diturunkan atau data tidak tersedia'
        : 'Tidak ada suara bicara terdeteksi';
    dRate = 'Bicara terlalu singkat atau tidak ada';
    dBreath = 'Napas tidak terdengar jelas';
    dMove = _accel.length < 100
        ? 'Sensor gerak belum memberi data'
        : 'Data gerak belum cukup';

    if (pitchMean != null && pitchCv != null && intensity != null) {
      dVoice = 'F0 ${pitchMean.round()} Hz, variasi '
          '${(pitchCv * 100).toStringAsFixed(0)}%, '
          '${intensity.toStringAsFixed(0)} dBFS';
      if (_calibrated) {
        // Penyimpangan dua arah sama-sama diperhitungkan: suara yang
        // meningkat atau menurun jauh dari baseline dapat menjadi sinyal.
        final zp = ((pitchMean - bp.mean) / bp.std).abs();
        final zv = ((pitchCv - bc.mean) / bc.std).abs();
        final zi = bi == null ? 0.0 : ((intensity - bi.mean) / bi.std).abs();
        sVoice = _score(math.max(zp, math.max(0.8 * zv, 0.8 * zi)));
      }
    }
    if (rate != null) {
      dRate = '${rate.toStringAsFixed(1)} suku kata/detik '
          '(normal pengguna ${br.mean.toStringAsFixed(1)})';
      if (_calibrated) {
        sRate = _score((rate - br.mean).abs() / br.std);
      }
    }
    if (breathRate != null) {
      dBreath = '${breathRate.round()} napas/menit '
          '(normal pengguna ${bb.mean.round()})';
      if (_calibrated) {
        sBreath = _score(((breathRate - bb.mean) / bb.std).abs());
      }
    }
    if (jitter != null) {
      if (moving) {
        dMove = 'Banyak bergerak (aktivitas ${activity.toStringAsFixed(1)}), '
            'tremor tidak dinilai';
      } else {
        dMove = 'Getaran halus ${jitter.toStringAsFixed(3)} '
            '(normal pengguna ${bj.mean.toStringAsFixed(3)})';
        if (_calibrated) {
          sMove = _score((jitter - bj.mean) / bj.std);
        }
      }
    }

    // Bobot efektif (UC-009 dan UC-011: pengecualian bising dan bergerak).
    final wVoice = _baseWeight[SourceId.voiceTone]! * (noisy ? 0.5 : 1.0);
    final wRate = _baseWeight[SourceId.speechRate]!;
    final wBreath = _baseWeight[SourceId.breathing]! * (moving ? 0.3 : 1.0);
    final wMove = _baseWeight[SourceId.movement]!;
    final wFace = _baseWeight[SourceId.face]!;

    final faceScore = _faceMonitor.currentScore;
    double? sFace;
    if (_calibrated && faceScore != null) {
      final faceBaseline = _bFace;
      sFace = faceBaseline == null
          ? faceScore
          : _score(((faceScore - faceBaseline.mean) / faceBaseline.std).abs());
    }
    final String dFace = _faceMonitor.currentDetail;

    final parts = <(double, double)>[];
    if (sVoice != null) parts.add((sVoice, wVoice));
    if (sRate != null) parts.add((sRate, wRate));
    if (sBreath != null) parts.add((sBreath, wBreath));
    if (sMove != null) parts.add((sMove, wMove));
    if (sFace != null) parts.add((sFace, wFace));

    EngineStatus status;
    double? composite;
    if (!_calibrated) {
      status = EngineStatus.calibrating;
      _aboveSeconds = 0;
    } else if (parts.length < 2) {
      // UC-012: minimal 2 sumber data, kalau kurang tidak memutuskan.
      status = EngineStatus.insufficientData;
      _aboveSeconds = 0;
    } else {
      double weighted = 0;
      double den = 0;
      for (final p in parts) {
        weighted += p.$1 * p.$2;
        den += p.$2;
      }
      final rawComposite = weighted / den;
      // Smoothing mengurangi keputusan yang dipicu satu frame/window anomali.
      _smoothedComposite = _smoothedComposite == null
          ? rawComposite
          : (_smoothedComposite! * 0.65) + (rawComposite * 0.35);
      final c = _smoothedComposite!;
      composite = c;
      if (c >= detectThreshold) {
        _aboveSeconds += analysisEverySeconds;
      } else {
        _aboveSeconds = 0;
      }
      if (_aboveSeconds >= sustainSeconds) {
        status = EngineStatus.detected;
      } else if (c >= watchThreshold) {
        status = EngineStatus.watchful;
      } else {
        status = EngineStatus.normal;
      }
    }

    final readings = <SourceReading>[
      SourceReading(
          id: SourceId.voiceTone,
          title: 'Nada suara',
          detail: dVoice,
          score: sVoice,
          weight: wVoice),
      SourceReading(
          id: SourceId.speechRate,
          title: 'Kecepatan bicara',
          detail: dRate,
          score: sRate,
          weight: wRate),
      SourceReading(
          id: SourceId.breathing,
          title: 'Jeda napas',
          detail: dBreath,
          score: sBreath,
          weight: wBreath),
      SourceReading(
          id: SourceId.movement,
          title: 'Gerakan / getaran tangan',
          detail: dMove,
          score: sMove,
          weight: wMove),
      SourceReading(
          id: SourceId.face,
          title: 'Ekspresi wajah',
          detail: dFace,
          score: sFace,
          weight: wFace),
    ];

    onUpdate(EngineSnapshot(
      status: status,
      composite: composite,
      sources: readings,
      lowAccuracy: _usedPrior || noisy,
      calibrationLeft: math.max(0, calibrationSeconds - elapsed),
      noisy: noisy,
      moving: moving,
      availableSources: parts.length,
    ));
  }
}
