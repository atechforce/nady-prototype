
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
}
