
class UserProfile {
  String? uid;
  String name;
  String age;
  String email;
  String medicalHistory;
  String role;

  UserProfile({
    this.uid,
    required this.name,
    required this.age,
    required this.email,
    required this.medicalHistory,
    this.role = 'patient',
  });

  // Mengubah profil menjadi format Map untuk Firestore.
  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'name': name,
      'age': age,
      'email': email,
      'medicalHistory': medicalHistory,
      'role': role,
      'updatedAt': DateTime.now().toIso8601String(),
    };
  }

  // Membaca profil dari data Firestore.
  factory UserProfile.fromMap(Map<String, dynamic> data) {
    return UserProfile(
      uid: data['uid'] as String?,
      name: data['name'] as String? ?? '',
      age: data['age'] as String? ?? '',
      email: data['email'] as String? ?? '',
      medicalHistory:
          data['medicalHistory'] as String? ?? '',
      role: data['role'] as String? ?? 'patient',
    );
  }

  // Profil sementara untuk kompatibilitas prototype.
  static UserProfile current = UserProfile(
    name: 'Dylan',
    age: '20',
    email: 'dylan@example.com',
    medicalHistory: 'Belum ada catatan',
  );
}
