import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../config/app_config.dart';
import '../models/auth_session.dart';
import '../models/emergency_contact.dart';
import '../models/monitoring_records.dart';
import '../services/anxiety_engine.dart';
import '../services/background_monitoring_service.dart';
import '../services/emergency_contact_service.dart';
import 'contacts_screen.dart';

const int kSessionLimitSeconds = 3600; // batas 1 jam versi gratis
const int kSessionReminderBeforeSeconds = 300; // pengingat 5 menit sebelum berakhir
const int kAlertCountdownSeconds = 30; // jeda pembatalan 30 detik
const int kCooldownSeconds = 20; // jeda sebelum peringatan baru
const double kThreshold = 70; // ambang skor pada mode simulasi
String get _backendBaseUrl => AppConfig.backendBaseUrl;

class MonitoringScreen extends StatefulWidget {
  const MonitoringScreen({super.key});

  @override
  State<MonitoringScreen> createState() => _MonitoringScreenState();
}

class _MonitoringScreenState extends State<MonitoringScreen> {
  final _rand = Random();
  Timer? _timer;
  StreamSubscription<List<EmergencyContact>>? _contactsSub;
  List<EmergencyContact> _activeContacts = [];

  // Mesin sensor (null = mode simulasi acak).
  AnxietyEngine? _engine;
  EngineSnapshot? _snap;
  bool _useSensors = true;
  bool _starting = false;

  bool _active = false;
  bool _finished = false;
  String _endReason = '';

  int _elapsed = 0;
  DateTime? _startedAt;
  double _score = 20;
  int _highStreak = 0;
  int _cooldown = 0;
  int? _countdown;

  final List<double> _scores = [];
  final List<String> _log = [];
  int _alerts = 0;
  int _falseAlarms = 0;
  int _sent = 0;
  String? _lastAlertId;
  String? _partnerResponseText;
  bool _isPro = false;
  bool _reminderShown = false;
  EngineStatus? _lastEngineStatus;
  bool? _lastNoisyState;

  @override
  void initState() {
    super.initState();
    _listenActiveContacts();
    unawaited(_loadUserSubscriptionAndHistory());
  }

  Future<void> _loadUserSubscriptionAndHistory() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(user.uid);

      final userSnap = await userRef.get();
      final sub = userSnap.data()?['subscriptionStatus']
              ?.toString()
              .toLowerCase() ??
          'free';

      final sessionsSnap = await userRef
          .collection('monitoring_sessions')
          .orderBy('createdAt', descending: true)
          .limit(5)
          .get();

      final alertsSnap = await userRef
          .collection('alert_logs')
          .orderBy('createdAt', descending: true)
          .limit(5)
          .get();

      final loadedSessions = sessionsSnap.docs.map((doc) {
        final d = doc.data();
        final startTs = d['start'];
        final start = startTs is Timestamp
            ? startTs.toDate()
            : DateTime.tryParse(d['startIso']?.toString() ?? '') ??
                DateTime.now();
        return SessionRecord(
          start: start,
          durationSeconds: (d['durationSeconds'] as num?)?.toInt() ?? 0,
          average: (d['average'] as num?)?.toDouble() ?? 0.0,
          peak: (d['peak'] as num?)?.toDouble() ?? 0.0,
          alerts: (d['alerts'] as num?)?.toInt() ?? 0,
          falseAlarms: (d['falseAlarms'] as num?)?.toInt() ?? 0,
          sent: (d['sent'] as num?)?.toInt() ?? 0,
          endReason: d['endReason']?.toString() ?? '',
        );
      }).toList();

      final loadedAlerts = alertsSnap.docs.map((doc) {
        final d = doc.data();
        return AlertEvent(
          alertId: doc.id,
          patientUid: d['patientUid']?.toString(),
          patientName: d['patientName']?.toString() ?? 'Pengguna NaDy',
          time: DateTime.tryParse(d['createdAtIso']?.toString() ?? '') ??
              DateTime.now(),
          score: (d['score'] as num?)?.toDouble() ?? 0.0,
          contactNames: const [],
          response: PartnerResponse.fromName(
            d['lastResponseStatus']?.toString(),
          ),
        );
      }).toList();

      if (!mounted) return;
      setState(() {
        _isPro = sub == 'pro';
        if (loadedSessions.isNotEmpty) {
          SessionHistory.records
            ..clear()
            ..addAll(loadedSessions);
        }
        if (loadedAlerts.isNotEmpty) {
          AlertStore.events
            ..clear()
            ..addAll(loadedAlerts);
        }
      });
    } catch (e) {
      debugPrint('Gagal memuat status langganan/riwayat sesi: $e');
    }
  }

  Future<void> _saveSessionToFirestore(SessionRecord record) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('monitoring_sessions')
          .add({
        'start': Timestamp.fromDate(record.start),
        'startIso': record.start.toIso8601String(),
        'durationSeconds': record.durationSeconds,
        'average': record.average,
        'peak': record.peak,
        'alerts': record.alerts,
        'falseAlarms': record.falseAlarms,
        'sent': record.sent,
        'endReason': record.endReason,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Gagal menyimpan riwayat sesi ke Firestore: $e');
    }
  }

  void _listenActiveContacts() {
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      _contactsSub = EmergencyContactService().watchContacts().listen(
        (contacts) {
          if (!mounted) return;
          setState(() {
            _activeContacts = contacts
                .where((c) => c.status == 'accepted' && c.isActive)
                .toList();
          });
        },
        onError: (e) {
          debugPrint('Gagal memuat kontak darurat aktif: $e');
        },
      );
    } catch (e) {
      debugPrint('Tidak dapat memantau kontak darurat: $e');
    }
  }

  @override
  void dispose() {
    _contactsSub?.cancel();
    _timer?.cancel();
    _engine?.stop();
    unawaited(BackgroundMonitoringService.stop());
    super.dispose();
  }

  String _fmt(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _addLog(String text) {
    _log.insert(0, '[${_fmt(_elapsed)}] $text');
  }

  bool get _sensorMode => _engine != null;

  Future<void> _start() async {
    if (_activeContacts.isEmpty || _starting) return;
    setState(() => _starting = true);

    AnxietyEngine? engine;
    if (_useSensors) {
      engine = AnxietyEngine(onUpdate: _onEngineUpdate);
      bool ok = false;
      try {
        ok = await engine.start();
      } catch (_) {
        ok = false;
      }
      if (!ok) {
        await engine.stop();
        if (!mounted) return;
        setState(() => _starting = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Izin mikrofon ditolak atau mikrofon tidak tersedia. '
              'Pemantauan tidak dimulai. Izinkan mikrofon, atau matikan '
              '"Gunakan sensor perangkat" untuk mode simulasi.'),
          duration: Duration(seconds: 6),
        ));
        return;
      }
    }

    if (!mounted) {
      await engine?.stop();
      return;
    }

    setState(() {
      _engine = engine;
      _snap = null;
      _starting = false;
      _active = true;
      _finished = false;
      _elapsed = 0;
      _startedAt = DateTime.now();
      _score = 20;
      _highStreak = 0;
      _cooldown = 0;
      _countdown = null;
      _scores.clear();
      _log.clear();
      _alerts = 0;
      _falseAlarms = 0;
      _sent = 0;
      _lastAlertId = null;
      _partnerResponseText = null;
      _reminderShown = false;
      _lastEngineStatus = null;
      _lastNoisyState = null;
      _addLog(engine == null
          ? 'Sesi dimulai (mode simulasi).'
          : 'Sesi dimulai (sensor mikrofon dan gerak). Kalibrasi baseline '
              '${AnxietyEngine.calibrationSeconds} detik.');
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    unawaited(BackgroundMonitoringService.start());
  }

  void _onEngineUpdate(EngineSnapshot s) {
    if (!mounted || !_active) return;
    setState(() {
      _snap = s;
      if (s.composite != null) {
        _score = s.composite!;
        _scores.add(_score);
      }
      if (s.status != _lastEngineStatus) {
        _lastEngineStatus = s.status;
        _addLog('Status sensor: ${_statusText(s)}. Sumber tersedia: '
            '${s.availableSources}/5.');
      }
      if (s.noisy != _lastNoisyState) {
        _lastNoisyState = s.noisy;
        if (s.noisy) _addLog('Peringatan: lingkungan terlalu bising; '
            'bobot suara diturunkan.');
      }
      if (s.status == EngineStatus.detected &&
          _countdown == null &&
          _cooldown == 0) {
        _triggerAlert();
      }
    });
  }

  void _stop(String reason) {
    if (!_active) return;
    _timer?.cancel();
    final engine = _engine;
    _engine = null;
    _startedAt = null;
    engine?.stop();
    unawaited(BackgroundMonitoringService.stop());

    final avg = _scores.isEmpty
        ? 0.0
        : _scores.reduce((a, b) => a + b) / _scores.length;
    final peak =
        _scores.isEmpty ? 0.0 : _scores.reduce((a, b) => a > b ? a : b);
    final record = SessionRecord(
      start: DateTime.now().subtract(Duration(seconds: _elapsed)),
      durationSeconds: _elapsed,
      average: avg,
      peak: peak,
      alerts: _alerts,
      falseAlarms: _falseAlarms,
      sent: _sent,
      endReason: reason,
    );
    SessionHistory.add(record);
    unawaited(_saveSessionToFirestore(record));
    setState(() {
      _active = false;
      _finished = true;
      _endReason = reason;
      _countdown = null;
    });
  }

  void _tick() {
    final wallElapsed = _startedAt == null
        ? _elapsed + 1
        : DateTime.now().difference(_startedAt!).inSeconds;
    final elapsedDelta = wallElapsed - _elapsed < 1
        ? 1
        : wallElapsed - _elapsed;
    bool shouldSendNotification = false;

    setState(() {
      _elapsed = wallElapsed;
      if (_cooldown > 0) {
        _cooldown -= elapsedDelta;
        if (_cooldown < 0) _cooldown = 0;
      }

      if (_countdown != null) {
        _countdown = _countdown! - elapsedDelta;
        if (_countdown! < 0) _countdown = 0;
        if (_countdown == 0) shouldSendNotification = true;
      } else if (_engine == null && _elapsed % 2 == 0) {
        // Mode simulasi: skor acak, cenderung kembali ke nilai rendah.
        _score += (25 - _score) * 0.1 + (_rand.nextDouble() * 16 - 8);
        _score = _score.clamp(5, 100).toDouble();
        _scores.add(_score);

        _highStreak = _score >= kThreshold ? _highStreak + 1 : 0;
        if (_highStreak >= 3 && _cooldown == 0) _triggerAlert();
      }
    });

    if (shouldSendNotification && mounted) _sendNotification();

    // Pengingat sebelum sesi gratis berakhir (5 menit terakhir).
    if (!_isPro &&
        !_reminderShown &&
        _elapsed >= kSessionLimitSeconds - kSessionReminderBeforeSeconds) {
      _reminderShown = true;
      setState(() {
        _addLog('Pengingat: sesi gratis akan berakhir dalam 5 menit.');
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pengingat: sesi gratis tersisa 5 menit lagi.'),
          backgroundColor: Colors.orange,
        ),
      );
    }

    // Sesi gratis berakhir hanya jika tidak ada peringatan yang sedang berjalan.
    if (!_isPro && _elapsed >= kSessionLimitSeconds && _countdown == null) {
      _stop('Batas versi gratis (1 jam) tercapai');
      return;
    }

    if (_lastAlertId != null &&
        _partnerResponseText == null &&
        _elapsed % 5 == 0) {
      unawaited(_checkPartnerResponse(_lastAlertId!));
    }
  }

  void _simulateSpike() {
    if (_countdown != null || _cooldown > 0) return;
    setState(() {
      _score = 88;
      _scores.add(_score);
      _addLog('Uji alur peringatan secara manual (skor 88).');
      _triggerAlert();
    });
  }

  void _triggerAlert() {
    _alerts++;
    _countdown = kAlertCountdownSeconds;
    _addLog(_sensorMode
        ? 'Skor gabungan sensor tinggi dan bertahan. Hitung mundur dimulai.'
        : 'Skor tinggi terdeteksi. Hitung mundur dimulai.');
  }

  void _cancelAlert() {
    setState(() {
      _countdown = null;
      _falseAlarms++;
      _score = 30;
      _highStreak = 0;
      _cooldown = kCooldownSeconds;
      _engine?.resetSustain();
      _addLog('Pengguna membatalkan: dicatat sebagai alarm palsu.');
    });
  }

  void _sendNotification() {
    final name = _userName();
    final currentScore = _score;
    final contactsSnapshot = List<EmergencyContact>.from(_activeContacts);
    final names = contactsSnapshot.map((c) => c.name).toList();

    for (final c in contactsSnapshot) {
      _addLog('Mengirim peringatan FCM ke ${c.name} (${c.relation})...');
    }

    AlertStore.add(AlertEvent(
      patientName: name,
      time: DateTime.now(),
      score: currentScore,
      contactNames: names,
    ));

    _sent += contactsSnapshot.length;
    _countdown = null;
    _highStreak = 0;
    _cooldown = kCooldownSeconds;
    _engine?.resetSustain();

    unawaited(_dispatchEmergencyFcm(currentScore));
  }

  Future<Map<String, dynamic>?> _getCurrentLocationPayload() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 5),
        ),
      );
      return {
        'latitude': pos.latitude,
        'longitude': pos.longitude,
        'mapsUrl': 'https://maps.google.com/?q=${pos.latitude},${pos.longitude}',
      };
    } catch (e) {
      debugPrint('Gagal mengambil lokasi GPS: $e');
      return null;
    }
  }

  Future<void> _triggerSmsFallback(
    double score,
    Map<String, dynamic>? location,
  ) async {
    final targetContact = _activeContacts.where((c) => c.phone.trim().isNotEmpty).firstOrNull;
    if (targetContact == null) return;

    final locText = location != null && location['mapsUrl'] != null
        ? ' Lokasi: ${location['mapsUrl']}'
        : '';
    final message =
        'DARURAT NaDy: Saya terdeteksi mengalami tanda kecemasan (skor ${score.round()}). Mohon segera hubungi saya.$locText';
    final smsUri = Uri(
      scheme: 'sms',
      path: targetContact.phone.trim(),
      queryParameters: {'body': message},
    );

    try {
      if (await canLaunchUrl(smsUri)) {
        await launchUrl(smsUri);
        if (mounted) {
          setState(() {
            _addLog('Fallback SMS dibuka untuk ${targetContact.name}.');
          });
        }
      }
    } catch (e) {
      debugPrint('Gagal membuka fallback SMS: $e');
    }
  }

  Future<void> _dispatchEmergencyFcm(double score) async {
    Map<String, dynamic>? location;
    try {
      final user = FirebaseAuth.instance.currentUser;
      final idToken = await user?.getIdToken();

      if (idToken == null || idToken.isEmpty) {
        if (!mounted) return;
        setState(() {
          _addLog('Gagal kirim FCM: sesi login tidak ditemukan.');
        });
        return;
      }

      location = await _getCurrentLocationPayload();

      final response = await http
          .post(
            Uri.parse('$_backendBaseUrl/api/alerts/trigger'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode({
              'score': score,
              'location': ?location,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final body = jsonDecode(response.body);
      final msg = body is Map ? body['message']?.toString() : null;

      if (!mounted) return;
      setState(() {
        if (response.statusCode == 200 &&
            body is Map &&
            body['success'] == true) {
          _lastAlertId = body['alertId']?.toString();
          _partnerResponseText = null;
          _addLog(msg ?? 'Notifikasi FCM berhasil dikirim ke Partner.');
        } else {
          _addLog(msg ?? 'Gagal mengirim FCM (${response.statusCode}).');
        }
      });
    } catch (e) {
      debugPrint('Error memicu peringatan FCM ke backend: $e');
      if (!mounted) return;
      setState(() {
        _addLog('Error koneksi saat mengirim FCM. Mencoba fallback SMS...');
      });
      await _triggerSmsFallback(score, location);
    }
  }

  Future<void> _checkPartnerResponse(String alertId) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final idToken = await user?.getIdToken();
      if (idToken == null || idToken.isEmpty) return;

      final response = await http
          .get(
            Uri.parse('$_backendBaseUrl/api/alerts/patient/$alertId'),
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) return;

      final body = jsonDecode(response.body);
      if (body is! Map || body['success'] != true) return;
      final status = body['status'];
      if (status is! Map) return;

      final label = status['lastResponseLabel']?.toString();
      final responder = status['lastResponderName']?.toString() ?? 'Partner';
      if (label == null || label.isEmpty) return;

      if (!mounted) return;
      setState(() {
        _partnerResponseText = '$responder: $label';
        _addLog('Respons Partner ($responder): $label.');
      });
    } catch (e) {
      debugPrint('Gagal memeriksa respons Partner: $e');
    }
  }

  String _userName() => AuthSession.name ?? 'Pengguna NaDy';

  bool get _scoreAvailable => !_sensorMode || _snap?.composite != null;

  Color _scoreColor() {
    if (!_scoreAvailable) return Colors.grey;
    if (_sensorMode) {
      if (_score >= AnxietyEngine.detectThreshold) return Colors.red;
      if (_score >= AnxietyEngine.watchThreshold) return Colors.orange;
      return Colors.green;
    }
    if (_score >= kThreshold) return Colors.red;
    if (_score >= 50) return Colors.orange;
    return Colors.green;
  }

  String _statusText(EngineSnapshot s) {
    switch (s.status) {
      case EngineStatus.calibrating:
        return 'Kalibrasi baseline (${s.calibrationLeft} dtk): tetap tenang '
            'dan bicara santai';
      case EngineStatus.insufficientData:
        return 'Data belum cukup (butuh minimal 2 sumber data)';
      case EngineStatus.normal:
        return 'Normal';
      case EngineStatus.watchful:
        return 'Waspada';
      case EngineStatus.detected:
        return 'Tanda kecemasan terdeteksi';
    }
  }

  Widget _banner(bool sensor) => Container(
        width: double.infinity,
        color: Colors.amber.shade50,
        padding: const EdgeInsets.all(8),
        child: Text(
          sensor
              ? 'Prototype: deteksi berbasis aturan sederhana dari mikrofon dan '
                  'gerak, belum tervalidasi klinis, bukan diagnosis medis. '
                  'Audio tidak direkam atau disimpan.'
              : 'Mode simulasi: skor acak, bukan deteksi sensor atau diagnosis '
                  'medis.',
          style: const TextStyle(fontSize: 12),
          textAlign: TextAlign.center,
        ),
      );

  Widget _card({required Widget child, Color? color}) => Card(
        elevation: 0,
        color: color ?? Colors.white,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      );

  Widget _logCard() {
    if (_log.isEmpty) return const SizedBox.shrink();
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Catatan kejadian',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          for (final l in _log.take(12))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(l, style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Widget _historyCard() {
    final sessions = SessionHistory.records;
    final alerts = AlertStore.events;
    if (sessions.isEmpty && alerts.isEmpty) return const SizedBox.shrink();
    const small = TextStyle(fontSize: 12);
    const label = TextStyle(fontSize: 12, color: Colors.black54);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Riwayat',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (alerts.isNotEmpty) ...[
              const Text('Peringatan ke orang terdekat', style: label),
              for (final a in alerts.take(5))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '${formatClock(a.time)} • skor ${a.score.toStringAsFixed(0)}'
                    ' • ${a.response.label}',
                    style: small,
                  ),
                ),
              const SizedBox(height: 8),
            ],
            if (sessions.isNotEmpty) ...[
              const Text('Sesi sebelumnya', style: label),
              for (final s in sessions.take(5))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '${formatClock(s.start)} • ${_fmt(s.durationSeconds)}'
                    ' • rata-rata ${s.average.toStringAsFixed(0)}'
                    ' • ${s.alerts} peringatan',
                    style: small,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _idleView() {
    final hasContacts = _activeContacts.isNotEmpty;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Mulai sesi pemantauan',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(
            _isPro
                ? 'Paket Pro aktif: pemantauan berjalan 24/7 tanpa batas waktu.'
                : 'Versi gratis dibatasi ${_fmt(kSessionLimitSeconds)} (1 jam) '
                    'per sesi, dengan pengingat 5 menit sebelum berakhir.',
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Gunakan sensor perangkat'),
            subtitle: const Text(
                'Mikrofon dan gerak (akselerometer). Jika dimatikan, skor '
                'acak (mode simulasi).'),
            value: _useSensors,
            onChanged: (v) => setState(() => _useSensors = v),
          ),
          if (_useSensors)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                '30 detik pertama dipakai untuk kalibrasi: tetap tenang dan '
                'berbicara santai. Pegang ponsel di tangan agar gerak dan '
                'ekspresi wajah terbaca (tanpa menyimpan foto/rekaman).',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          const SizedBox(height: 4),
          if (!hasContacts) ...[
            const Text(
              'Belum ada kontak darurat aktif. Tambahkan dan tunggu Partner '
              'menerima undangan sebelum memulai sesi.',
              style: TextStyle(color: Colors.red),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.contacts),
                label: const Text('Tambah kontak darurat'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ContactsScreen()),
                ).then((_) => setState(() {})),
              ),
            ),
          ] else ...[
            Text('Kontak darurat aktif: ${_activeContacts.length} orang'),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: _starting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow),
                label: const Text('Mulai sesi'),
                onPressed: _starting ? null : _start,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sourceRow(SourceReading r) {
    final score = r.score;
    final available = score != null;
    Color color = Colors.grey;
    if (score != null) {
      color = score >= 60
          ? Colors.red
          : (score >= 40 ? Colors.orange : Colors.green);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(r.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13)),
              ),
              Text(
                score != null ? score.toStringAsFixed(0) : 'tidak tersedia',
                style: TextStyle(
                    color: color, fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ],
          ),
          if (score != null) ...[
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: score / 100,
              minHeight: 5,
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ],
          const SizedBox(height: 2),
          Text(r.detail,
              style: TextStyle(
                  fontSize: 11,
                  color: available ? Colors.black54 : Colors.black38)),
        ],
      ),
    );
  }

  Widget _sourcesCard() {
    final s = _snap;
    if (!_sensorMode) return const SizedBox.shrink();
    if (s == null) {
      return _card(
        child: const Text(
          'Menyiapkan sensor... hasil pertama muncul sekitar 2 detik.',
          style: TextStyle(fontSize: 12),
        ),
      );
    }
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_statusText(s),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          Text(
            'Sumber data aktif: ${s.availableSources} dari ${s.sources.length}'
            '${s.lowAccuracy ? ' • akurasi rendah (baseline belum lengkap atau bising)' : ''}',
            style: const TextStyle(fontSize: 11, color: Colors.black54),
          ),
          const Divider(height: 20),
          for (final r in s.sources) _sourceRow(r),
        ],
      ),
    );
  }

  Widget _activeView() {
    final remaining = kSessionLimitSeconds - _elapsed;
    return Column(
      children: [
        _card(
          child: Column(
            children: [
              Text(
                  _sensorMode
                      ? 'Pemantauan aktif (sensor)'
                      : 'Pemantauan aktif (simulasi)',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text('Sisa waktu: ${_fmt(remaining < 0 ? 0 : remaining)}'),
              const SizedBox(height: 16),
              Text(_scoreAvailable ? _score.toStringAsFixed(0) : '--',
                  style: TextStyle(
                      fontSize: 56,
                      fontWeight: FontWeight.bold,
                      color: _scoreColor())),
              Text(_sensorMode
                  ? 'Skor gabungan sensor (0-100)'
                  : 'Skor kecemasan simulasi (0-100)'),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: _scoreAvailable ? _score / 100 : 0,
                minHeight: 10,
                color: _scoreColor(),
                borderRadius: BorderRadius.circular(8),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _sourcesCard(),
        if (_sensorMode) const SizedBox(height: 12),
        if (_countdown != null)
          _card(
            color: Colors.red.shade50,
            child: Column(
              children: [
                const Text(
                  'Kami mendeteksi tanda kecemasan.',
                  style: TextStyle(fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text('Notifikasi ke orang terdekat dikirim dalam '
                    '$_countdown detik.'),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _cancelAlert,
                    child: const Text('Saya baik-baik saja'),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.warning_amber),
                label: Text(
                    _sensorMode ? 'Uji alur peringatan' : 'Simulasikan lonjakan'),
                onPressed: _simulateSpike,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.stop),
                label: const Text('Akhiri sesi'),
                onPressed: () => _stop('Sesi diakhiri pengguna'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _logCard(),
      ],
    );
  }

  Widget _finishedView() {
    final avg = _scores.isEmpty
        ? 0
        : _scores.reduce((a, b) => a + b) / _scores.length;
    final max = _scores.isEmpty ? 0 : _scores.reduce(math_max);
    return Column(
      children: [
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Hasil sesi',
                  style:
                      TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(_endReason,
                  style: const TextStyle(color: Colors.black54)),
              const Divider(height: 24),
              Text('Durasi: ${_fmt(_elapsed)}'),
              Text('Skor rata-rata: ${avg.toStringAsFixed(0)}'),
              Text('Skor tertinggi: ${max.toStringAsFixed(0)}'),
              Text('Peringatan muncul: $_alerts'),
              Text('Dibatalkan pengguna (alarm palsu): $_falseAlarms'),
              Text('Notifikasi simulasi terkirim: $_sent'),
              const SizedBox(height: 12),
              const Text(
                'Hasil ini bukan diagnosis medis. Jika kamu merasa tidak '
                'baik-baik saja, hubungi orang terdekat atau tenaga '
                'profesional.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text('Mulai sesi baru'),
                  onPressed: _starting ? null : _start,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _logCard(),
      ],
    );
  }

  double math_max(double a, double b) => a > b ? a : b;

  @override
  Widget build(BuildContext context) {
    final bannerSensor = _active ? _sensorMode : _useSensors;
    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Sesi Monitoring'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Chip(
                avatar: Icon(
                  _isPro ? Icons.workspace_premium : Icons.timer_outlined,
                  size: 16,
                  color: _isPro ? Colors.amber.shade900 : Colors.grey.shade700,
                ),
                label: Text(
                  _isPro ? 'PRO 24/7' : 'FREE',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color:
                        _isPro ? Colors.amber.shade900 : Colors.grey.shade800,
                  ),
                ),
                backgroundColor:
                    _isPro ? Colors.amber.shade100 : Colors.grey.shade200,
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            _banner(bannerSensor),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_active)
                    _activeView()
                  else if (_finished)
                    _finishedView()
                  else
                    _idleView(),
                  if (!_active) _historyCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
