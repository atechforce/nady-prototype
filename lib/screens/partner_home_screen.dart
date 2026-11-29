
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../models/auth_session.dart';
import '../models/monitoring_records.dart';
import 'role_selection_screen.dart';

class PartnerHomeScreen extends StatefulWidget {
  const PartnerHomeScreen({super.key});

  @override
  State<PartnerHomeScreen> createState() => _PartnerHomeScreenState();
}

class _PartnerHomeScreenState extends State<PartnerHomeScreen> {
  String get _baseUrl => AppConfig.backendBaseUrl;

  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  String? _currentFcmToken;
  bool _isFcmTokenRegistered = false;

  // Data undangan Partner.
  List<Map<String, dynamic>> _invitations = [];
  bool _isLoadingInvitations = false;
  String? _invitationError;
  final Set<String> _respondingInvitationIds = {};

  @override
  void initState() {
    super.initState();

    _initializeFcm();
    _loadInvitations();
    _loadPartnerAlerts();
  }

  // =====================================================
  // AUTHENTICATION DAN API UNDANGAN
  // =====================================================

  Future<String> _getFirebaseToken() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception(
        'Kamu belum login menggunakan akun Google. '
        'Silakan login kembali.',
      );
    }

    final token = await user.getIdToken();

    if (token == null || token.isEmpty) {
      throw Exception('Firebase ID Token tidak tersedia.');
    }

    return token;
  }

  Future<void> _loadInvitations({
    bool showLoading = true,
  }) async {
    if (!_isFcmTokenRegistered && _currentFcmToken != null) {
      unawaited(_registerFcmToken(_currentFcmToken!));
    }

    if (showLoading && mounted) {
      setState(() {
        _isLoadingInvitations = true;
        _invitationError = null;
      });
    }

    try {
      final token = await _getFirebaseToken();

      final response = await http.get(
        Uri.parse('$_baseUrl/api/emergency-contacts/invitations'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
      );

      final result = jsonDecode(response.body);

      if (response.statusCode != 200) {
        final message = result is Map
            ? result['message']?.toString()
            : null;

        throw Exception(
          message ?? 'Gagal mengambil undangan dari server.',
        );
      }

      if (result is! Map || result['success'] != true) {
        throw Exception('Format respons server tidak valid.');
      }

      final invitationData = result['invitations'];

      if (invitationData is! List) {
        throw Exception('Daftar undangan tidak valid.');
      }

      final invitations = invitationData
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

      if (!mounted) return;

      setState(() {
        _invitations = invitations;
        _invitationError = null;
      });

      debugPrint(
        'Jumlah undangan Partner: ${_invitations.length}',
      );
    } catch (e) {
      debugPrint('Gagal mengambil undangan: $e');

      if (!mounted) return;

      setState(() {
        _invitationError = e.toString().replaceFirst(
          'Exception: ',
          '',
        );
      });
    } finally {
      if (mounted && showLoading) {
        setState(() {
          _isLoadingInvitations = false;
        });
      }
    }
  }

  Future<void> _respondToInvitation({
    required String invitationId,
    required String responseType,
  }) async {
    if (_respondingInvitationIds.contains(invitationId)) {
      return;
    }

    setState(() {
      _respondingInvitationIds.add(invitationId);
    });

    try {
      final token = await _getFirebaseToken();

      final response = await http.patch(
        Uri.parse(
          '$_baseUrl/api/emergency-contacts/invitations/'
          '${Uri.encodeComponent(invitationId)}',
        ),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'response': responseType,
        }),
      );

      final result = jsonDecode(response.body);

      final message = result is Map
          ? result['message']?.toString()
          : null;

      if (response.statusCode != 200) {
        throw Exception(
          message ?? 'Gagal memproses undangan.',
        );
      }

      if (result is! Map || result['success'] != true) {
        throw Exception(
          message ?? 'Respons undangan tidak berhasil.',
        );
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            message ??
                (responseType == 'accepted'
                    ? 'Undangan berhasil diterima.'
                    : 'Undangan berhasil ditolak.'),
          ),
          backgroundColor: Colors.green,
        ),
      );

      // Memuat ulang daftar undangan setelah respons berhasil.
      await _loadInvitations(showLoading: false);
    } catch (e) {
      debugPrint('Gagal merespons undangan: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst('Exception: ', ''),
          ),
          backgroundColor: Colors.red,
        ),
      );

      // Memuat ulang daftar untuk memeriksa status terbaru.
      await _loadInvitations(showLoading: false);
    } finally {
      if (mounted) {
        setState(() {
          _respondingInvitationIds.remove(invitationId);
        });
      }
    }
  }

  // =====================================================
  // FIREBASE CLOUD MESSAGING
  // =====================================================

  Future<void> _initializeFcm() async {
    try {
      final messaging = FirebaseMessaging.instance;

      _foregroundSubscription =
          FirebaseMessaging.onMessage.listen(_handleRemoteMessage);

      _openedSubscription =
          FirebaseMessaging.onMessageOpenedApp.listen(
        _handleRemoteMessage,
      );

      final initialMessage = await messaging.getInitialMessage();

      if (initialMessage != null) {
        _handleRemoteMessage(initialMessage);
      }

      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      debugPrint(
        'Status izin notifikasi Partner: '
        '${settings.authorizationStatus}',
      );

      final token = await messaging.getToken();

      if (token != null) {
        _currentFcmToken = token;
        debugPrint('FCM Token Partner berhasil diperoleh.');
        await _registerFcmToken(token);
      } else {
        debugPrint('FCM Token belum tersedia.');
      }

      _tokenRefreshSubscription =
          messaging.onTokenRefresh.listen((newToken) {
        _currentFcmToken = newToken;
        _isFcmTokenRegistered = false;
        debugPrint('FCM Token Partner diperbarui.');
        _registerFcmToken(newToken);
      });
    } catch (e) {
      debugPrint('Gagal menginisialisasi FCM: $e');
    }
  }

  Future<void> _registerFcmToken(
    String fcmToken, {
    int maxRetries = 3,
  }) async {
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        final idToken = await _getFirebaseToken();

        final response = await http
            .post(
              Uri.parse('$_baseUrl/api/fcm/token'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $idToken',
              },
              body: jsonEncode({'token': fcmToken}),
            )
            .timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          _isFcmTokenRegistered = true;
          debugPrint('FCM Token Partner tersimpan di backend.');
          return;
        }

        debugPrint(
          'Gagal menyimpan FCM Token (${response.statusCode}): ${response.body}',
        );
        return;
      } catch (e) {
        debugPrint(
          'Error registrasi FCM Token (percobaan $attempt/$maxRetries): $e',
        );
        if (attempt < maxRetries) {
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    }
  }

  Future<void> _handleLogout() async {
    try {
      final fcmToken =
          _currentFcmToken ?? await FirebaseMessaging.instance.getToken();

      if (fcmToken != null &&
          fcmToken.isNotEmpty &&
          FirebaseAuth.instance.currentUser != null) {
        final idToken = await _getFirebaseToken();
        await http
            .delete(
              Uri.parse('$_baseUrl/api/fcm/token'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $idToken',
              },
              body: jsonEncode({'token': fcmToken}),
            )
            .timeout(const Duration(seconds: 3));
      }
    } catch (e) {
      debugPrint('Gagal menghapus FCM Token saat logout: $e');
    }

    if (!mounted) return;
    logoutToRoleSelection(context);
  }

  void _handleRemoteMessage(RemoteMessage message) {
    final data = message.data;

    final patientName =
        data['patientName'] ??
        data['patient'] ??
        message.notification?.title ??
        'Pasien NaDy';

    final score =
        double.tryParse(data['score']?.toString() ?? '') ?? 0.0;

    final time =
        DateTime.tryParse(data['time']?.toString() ?? '') ??
        DateTime.now();

    final contactNames = data['contactNames'] != null
        ? data['contactNames']!
            .split(',')
            .map((name) => name.trim())
            .where((name) => name.isNotEmpty)
            .toList()
        : <String>[];

    final alertId = data['alertId']?.toString();
    final patientUid = data['patientUid']?.toString();

    if (alertId != null &&
        AlertStore.events.any((item) => item.alertId == alertId)) {
      return;
    }

    final alert = AlertEvent(
      alertId: alertId,
      patientUid: patientUid,
      patientName: patientName,
      time: time,
      score: score,
      contactNames: contactNames,
    );

    AlertStore.add(alert);

    if (!mounted) return;

    setState(() {});

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Peringatan baru diterima dari Firebase.'),
      ),
    );

    debugPrint(
      'Peringatan FCM berhasil ditambahkan ke AlertStore.',
    );
  }

  @override
  void dispose() {
    _tokenRefreshSubscription?.cancel();
    _foregroundSubscription?.cancel();
    _openedSubscription?.cancel();

    super.dispose();
  }

  // =====================================================
  // RESPONS TERHADAP PERINGATAN KECEMASAN
  // =====================================================

  Future<void> _loadPartnerAlerts() async {
    try {
      final token = await _getFirebaseToken();
      final response = await http
          .get(
            Uri.parse('$_baseUrl/api/alerts/partner'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) return;

      final result = jsonDecode(response.body);
      if (result is! Map || result['success'] != true) return;

      final rawAlerts = result['alerts'];
      if (rawAlerts is! List) return;

      final loaded = <AlertEvent>[];
      for (final item in rawAlerts) {
        if (item is! Map) continue;
        loaded.add(
          AlertEvent(
            alertId: item['alertId']?.toString(),
            patientUid: item['patientUid']?.toString(),
            patientName: item['patientName']?.toString() ?? 'Pasien NaDy',
            time: DateTime.tryParse(item['createdAtIso']?.toString() ?? '') ??
                DateTime.now(),
            score: (item['score'] as num?)?.toDouble() ?? 0.0,
            contactNames: const [],
            response: PartnerResponse.fromName(
              item['responseStatus']?.toString(),
            ),
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        AlertStore.events
          ..clear()
          ..addAll(loaded);
      });
    } catch (e) {
      debugPrint('Gagal memuat riwayat peringatan Partner: $e');
    }
  }

  Future<void> _respond(AlertEvent e, PartnerResponse r) async {
    final previous = e.response;
    setState(() => e.response = r);

    if (e.alertId == null || e.alertId!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Respons lokal tercatat untuk ${e.patientName}'),
        ),
      );
      return;
    }

    try {
      final token = await _getFirebaseToken();
      final response = await http
          .post(
            Uri.parse('$_baseUrl/api/alerts/${e.alertId}/respond'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'responseType': r.name}),
          )
          .timeout(const Duration(seconds: 5));

      final result = jsonDecode(response.body);
      if (response.statusCode != 200 ||
          result is! Map ||
          result['success'] != true) {
        final msg = result is Map ? result['message']?.toString() : null;
        throw Exception(msg ?? 'Gagal menyimpan respons ke server.');
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Respons tersimpan untuk ${e.patientName}'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (err) {
      if (!mounted) return;
      setState(() => e.response = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // =====================================================
  // TAMPILAN UNDANGAN MASUK
  // =====================================================

  Widget _invitationCard(Map<String, dynamic> invitation) {
    final id = invitation['id']?.toString() ?? '';

    final patientName =
        invitation['patientName']?.toString() ?? 'Patient';

    final name = invitation['name']?.toString() ?? '-';

    final relation =
        invitation['relation']?.toString() ?? '-';

    final phone = invitation['phone']?.toString() ?? '-';

    final isResponding =
        _respondingInvitationIds.contains(id);

    return Card(
      elevation: 0,
      color: Colors.blue.shade50,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: Colors.blue.shade100,
                  child: const Icon(
                    Icons.person_add_alt_1,
                    color: Colors.blue,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Undangan dari $patientName',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const Text(
                        'Menunggu respons kamu',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.mark_email_unread_outlined,
                  color: Colors.blue,
                ),
              ],
            ),

            const Divider(height: 24),

            _invitationInfo(
              Icons.person_outline,
              'Nama kontak',
              name,
            ),

            const SizedBox(height: 8),

            _invitationInfo(
              Icons.people_outline,
              'Hubungan',
              relation,
            ),

            const SizedBox(height: 8),

            _invitationInfo(
              Icons.phone_outlined,
              'Nomor telepon',
              phone,
            ),

            const SizedBox(height: 16),

            if (isResponding)
              const Center(
                child: CircularProgressIndicator(),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: id.isEmpty
                          ? null
                          : () => _respondToInvitation(
                                invitationId: id,
                                responseType: 'accepted',
                              ),
                      icon: const Icon(Icons.check),
                      label: const Text('Terima'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.green,
                      ),
                    ),
                  ),

                  const SizedBox(width: 10),

                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: id.isEmpty
                          ? null
                          : () => _respondToInvitation(
                                invitationId: id,
                                responseType: 'rejected',
                              ),
                      icon: const Icon(Icons.close),
                      label: const Text('Tolak'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _invitationInfo(
    IconData icon,
    String label,
    String value,
  ) {
    return Row(
      children: [
        Icon(
          icon,
          size: 18,
          color: Colors.black54,
        ),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: const TextStyle(
            color: Colors.black54,
            fontSize: 13,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }

  Widget _invitationSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Undangan Masuk',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Muat ulang undangan',
              onPressed: _isLoadingInvitations
                  ? null
                  : () => _loadInvitations(),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),

        const SizedBox(height: 8),

        if (_isLoadingInvitations)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_invitationError != null)
          Card(
            color: Colors.red.shade50,
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: Colors.red,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Gagal memuat undangan',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _invitationError!,
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => _loadInvitations(),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Coba lagi'),
                  ),
                ],
              ),
            ),
          )
        else if (_invitations.isEmpty)
          Card(
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.mail_outline,
                      size: 34,
                      color: Colors.black38,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Belum ada undangan masuk',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Undangan dari Patient akan muncul di sini.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          for (final invitation in _invitations) ...[
            _invitationCard(invitation),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  // =====================================================
  // TAMPILAN PERINGATAN
  // =====================================================

  Widget _emptyCard() {
    final color = Theme.of(context).colorScheme;

    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: color.primaryContainer,
              child: Icon(
                Icons.notifications_none,
                color: color.primary,
                size: 28,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Belum ada peringatan',
              style: TextStyle(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Saat pasien terdeteksi cemas dan tidak membatalkan '
              'peringatan, notifikasi akan tampil di sini.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _alertCard(AlertEvent e) {
    final answered = e.response != PartnerResponse.none;

    return Card(
      elevation: 0,
      color: answered ? Colors.white : Colors.red.shade50,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${e.patientName} menunjukkan tanda kecemasan',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 4),

            Text(
              'Pukul ${formatClock(e.time)} • skor '
              '${e.score.toStringAsFixed(0)}',
              style: const TextStyle(
                fontSize: 12,
                color: Colors.black54,
              ),
            ),

            const SizedBox(height: 4),

            const Text(
              'Saran: tetap tenang, hubungi atau temui pasien, '
              'ajak bernapas pelan.',
              style: TextStyle(fontSize: 12),
            ),

            const SizedBox(height: 12),

            if (answered)
              Row(
                children: [
                  const Icon(
                    Icons.check_circle,
                    color: Colors.green,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    e.response.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: () =>
                        _respond(e, PartnerResponse.calling),
                    child: const Text('Saya menghubungi'),
                  ),
                  FilledButton.tonal(
                    onPressed: () =>
                        _respond(e, PartnerResponse.onTheWay),
                    child: const Text('Saya menuju lokasi'),
                  ),
                  OutlinedButton(
                    onPressed: () =>
                        _respond(e, PartnerResponse.unavailable),
                    child: const Text('Tidak bisa sekarang'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  // =====================================================
  // HALAMAN UTAMA PARTNER
  // =====================================================

  @override
  Widget build(BuildContext context) {
    final events = AlertStore.events;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'NaDy Partner',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: 'Keluar',
            icon: const Icon(Icons.logout),
            onPressed: _handleLogout,
          ),
        ],
      ),

      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.amber.shade50,
            padding: const EdgeInsets.all(8),
            child: const Text(
              'Prototype: peringatan berasal dari aplikasi yang sama, '
              'bukan dari perangkat pasien lain.',
              style: TextStyle(fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Halo, ${AuthSession.name ?? 'Partner'}!',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),

                const SizedBox(height: 4),

                const Text(
                  'Kamu terdaftar sebagai orang terdekat. '
                  'Peringatan dari pasien muncul di sini.',
                  style: TextStyle(color: Colors.black54),
                ),

                const SizedBox(height: 20),

                // Bagian undangan dari Patient.
                _invitationSection(),

                const SizedBox(height: 20),

                const Text(
                  'Peringatan Kecemasan',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 10),

                if (events.isEmpty)
                  _emptyCard()
                else
                  for (final e in events) ...[
                    _alertCard(e),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
