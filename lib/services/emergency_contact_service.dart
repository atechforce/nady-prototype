
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../models/emergency_contact.dart';

class EmergencyContactService {
  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  final FirebaseAuth _auth = FirebaseAuth.instance;

  String get _baseUrl => AppConfig.backendBaseUrl;

  CollectionReference<Map<String, dynamic>> get _contacts {
    final user = _auth.currentUser;

    if (user == null) {
      throw StateError(
        'Pengguna harus login untuk mengakses kontak darurat.',
      );
    }

    return _firestore
        .collection('users')
        .doc(user.uid)
        .collection('emergency_contacts');
  }

  // Mengambil perubahan daftar kontak secara langsung.
  Stream<List<EmergencyContact>> watchContacts() {
    return _contacts
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        return EmergencyContact.fromMap(
          doc.id,
          doc.data(),
        );
      }).toList();
    });
  }

  // Menambahkan kontak sekaligus mengirim undangan ke backend.
  Future<void> addContact({
    required String name,
    required String relation,
    required String phone,
    required String email,
  }) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw StateError(
        'Kamu harus login menggunakan akun Google.',
      );
    }

    final normalizedName = name.trim();
    final normalizedRelation = relation.trim();
    final normalizedPhone = phone.trim();
    final normalizedEmail = email.trim().toLowerCase();

    if (normalizedName.isEmpty ||
        normalizedRelation.isEmpty ||
        normalizedPhone.isEmpty ||
        normalizedEmail.isEmpty) {
      throw ArgumentError(
        'Semua data kontak harus diisi.',
      );
    }

    final emailRegex =
        RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

    if (!emailRegex.hasMatch(normalizedEmail)) {
      throw ArgumentError(
        'Format email Partner tidak valid.',
      );
    }

    // Memeriksa apakah nomor HP sudah pernah ditambahkan.
    final duplicate = await _contacts
        .where('phone', isEqualTo: normalizedPhone)
        .limit(1)
        .get();

    if (duplicate.docs.isNotEmpty) {
      throw StateError(
        'Nomor HP sudah terdaftar.',
      );
    }

    // Mengambil Firebase ID Token untuk autentikasi backend.
    final idToken = await user.getIdToken();

    if (idToken == null || idToken.isEmpty) {
      throw StateError(
        'Firebase ID Token tidak tersedia. Silakan login ulang.',
      );
    }

    // Mengirim undangan ke backend NaDy.
    final response = await http.post(
      Uri.parse(
        '$_baseUrl/api/emergency-contacts/invitations',
      ),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $idToken',
      },
      body: jsonEncode({
        'partnerEmail': normalizedEmail,
        'name': normalizedName,
        'relation': normalizedRelation,
        'phone': normalizedPhone,
      }),
    );

    Map<String, dynamic> result = {};

    try {
      final decoded = jsonDecode(response.body);

      if (decoded is Map<String, dynamic>) {
        result = decoded;
      }
    } catch (_) {
      // Respons bukan JSON.
    }

    if (response.statusCode != 201 ||
        result['success'] != true) {
      throw StateError(
        result['message']?.toString() ??
            'Gagal mengirim undangan ke Partner. '
                'Kode server: ${response.statusCode}',
      );
    }

    // Data kontak dibuat oleh backend.
    // Jangan menambahkan dokumen kedua dari Flutter.
  }

  // Menghapus kontak berdasarkan ID dokumen.
  Future<void> deleteContact(String contactId) async {
    if (contactId.isEmpty) {
      throw ArgumentError(
        'ID kontak tidak valid.',
      );
    }

    await _contacts.doc(contactId).delete();
  }

  Future<Map<String, String>> _headers() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Kamu harus login untuk mengelola kontak.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('Sesi login tidak tersedia. Silakan login ulang.');
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  Future<void> _ensureSuccess(http.Response response, String fallback) async {
    Map<String, dynamic> result = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) result = decoded;
    } catch (_) {}

    if (response.statusCode < 200 || response.statusCode >= 300 ||
        result['success'] != true) {
      throw StateError(result['message']?.toString() ?? fallback);
    }
  }

  Future<void> updateContact({
    required String contactId,
    required String name,
    required String relation,
    required String phone,
  }) async {
    final response = await http.patch(
      Uri.parse('$_baseUrl/api/emergency-contacts/$contactId'),
      headers: await _headers(),
      body: jsonEncode({
        'name': name.trim(),
        'relation': relation.trim(),
        'phone': phone.trim(),
      }),
    );
    await _ensureSuccess(response, 'Gagal memperbarui kontak.');
  }

  Future<void> setActive(String contactId, bool isActive) async {
    final response = await http.patch(
      Uri.parse('$_baseUrl/api/emergency-contacts/$contactId/status'),
      headers: await _headers(),
      body: jsonEncode({'isActive': isActive}),
    );
    await _ensureSuccess(response, 'Gagal memperbarui status kontak.');
  }

  Future<void> setPriority(String contactId, int priority) async {
    final response = await http.patch(
      Uri.parse('$_baseUrl/api/emergency-contacts/$contactId/priority'),
      headers: await _headers(),
      body: jsonEncode({'priority': priority}),
    );
    await _ensureSuccess(response, 'Gagal memperbarui prioritas kontak.');
  }

  Future<void> resendInvitation(String contactId) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/api/emergency-contacts/$contactId/resend'),
      headers: await _headers(),
    );
    await _ensureSuccess(response, 'Gagal mengirim ulang undangan.');
  }
}
