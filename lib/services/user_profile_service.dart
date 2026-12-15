
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/user_profile.dart';

class UserProfileService {
  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Mengambil referensi dokumen pengguna berdasarkan UID.
  DocumentReference<Map<String, dynamic>> get _userDocument {
    final user = _auth.currentUser;

    if (user == null) {
      throw StateError(
        'Pengguna belum login menggunakan Firebase.',
      );
    }

    return _firestore
        .collection('users')
        .doc(user.uid);
  }

  // Menyimpan profil pengguna setelah login atau registrasi Firebase.
  Future<UserProfile> saveProfileAfterLogin({
    required String role,
  }) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw StateError(
        'Pengguna belum login menggunakan Firebase.',
      );
    }

    if (role != 'patient' && role != 'partner') {
      throw ArgumentError(
        'Peran pengguna tidak valid.',
      );
    }

    final document = _userDocument;
    final snapshot = await document.get();

    if (snapshot.exists) {
      final existingData = snapshot.data()!;
      final existingRole = existingData['role'];

      // Mencegah satu akun menggunakan dua peran berbeda.
      if (existingRole != role) {
        throw StateError(
          'Akun ini sudah terdaftar dengan peran berbeda.',
        );
      }

      // Memperbarui informasi profil tanpa menghapus data lama.
      // Status langganan tidak diubah agar akun Pro tetap Pro.
      await document.update({
        'uid': user.uid,
        'name': user.displayName ?? 'Pengguna',
        'email': user.email ?? '',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      // Membuat profil baru untuk pengguna.
      final profile = UserProfile(
        uid: user.uid,
        name: user.displayName ?? 'Pengguna',
        email: user.email ?? '',
        age: '',
        medicalHistory: 'Belum ada catatan',
        role: role,
      );

      await document.set({
        ...profile.toMap(),
        'subscriptionStatus': 'free',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    return getCurrentProfile();
  }

  // Dipertahankan agar pemanggil lama tetap kompatibel.
  Future<UserProfile> saveGoogleProfile({
    required String role,
  }) {
    return saveProfileAfterLogin(role: role);
  }

  // Menyimpan atau memperbarui profil secara manual.
  Future<void> saveProfile(UserProfile profile) async {
    final user = _auth.currentUser;

    if (user == null) {
      throw StateError(
        'Pengguna belum login menggunakan Firebase.',
      );
    }

    final profileData = profile.toMap();

    profileData['uid'] = user.uid;
    profileData['email'] = user.email ?? profile.email;
    profileData['updatedAt'] = FieldValue.serverTimestamp();

    await _userDocument.set(
      profileData,
      SetOptions(merge: true),
    );
  }

  // Mengambil profil pengguna yang sedang login.
  Future<UserProfile> getCurrentProfile() async {
    final snapshot = await _userDocument.get();

    if (!snapshot.exists || snapshot.data() == null) {
      throw StateError(
        'Profil pengguna belum tersedia.',
      );
    }

    return UserProfile.fromMap({
      ...snapshot.data()!,
      'uid': snapshot.id,
    });
  }

  // Mengambil profil pengguna dengan hasil null jika belum tersedia.
  Future<UserProfile?> getProfile() async {
    final snapshot = await _userDocument.get();

    if (!snapshot.exists || snapshot.data() == null) {
      return null;
    }

    return UserProfile.fromMap({
      ...snapshot.data()!,
      'uid': snapshot.id,
    });
  }
}
