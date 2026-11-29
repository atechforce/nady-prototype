
class EmergencyContact {
  final String id;
  final String name;
  final String relation;
  final String phone;

  // Email akun Google Partner yang diundang.
  final String email;

  // UID akun Partner setelah berhasil ditemukan.
  final String? invitedUserUid;

  // Status persetujuan undangan.
  // pending, active, rejected, expired.
  final String status;

  final bool isActive;
  final int priority;

  final DateTime? createdAt;
  final DateTime? invitedAt;
  final DateTime? respondedAt;
  final DateTime? expiresAt;

  // Dipertahankan untuk kompatibilitas fitur FCM.
  // Token bukan bukti persetujuan kontak.
  final String? fcmToken;

  const EmergencyContact({
    this.id = '',
    required this.name,
    required this.relation,
    required this.phone,
    this.email = '',
    this.invitedUserUid,
    this.status = 'pending',
    this.isActive = false,
    this.priority = 1,
    this.createdAt,
    this.invitedAt,
    this.respondedAt,
    this.expiresAt,
    this.fcmToken,
  });

  // Mengubah nilai tanggal dari Firestore menjadi DateTime.
  static DateTime? _parseDate(dynamic value) {
    if (value == null) {
      return null;
    }

    if (value is DateTime) {
      return value;
    }

    if (value is String) {
      return DateTime.tryParse(value);
    }

    try {
      return value.toDate() as DateTime;
    } catch (_) {
      return null;
    }
  }

  // Mengambil data kontak dari Firestore.
  factory EmergencyContact.fromMap(
    String id,
    Map<String, dynamic> data,
  ) {
    return EmergencyContact(
      id: id,
      name: data['name'] as String? ?? '',
      relation: data['relation'] as String? ?? '',
      phone: data['phone'] as String? ?? '',
      email: data['email'] as String? ?? '',
      invitedUserUid: data['invitedUserUid'] as String?,
      status: data['status'] as String? ?? 'pending',
      isActive: data['isActive'] as bool? ?? false,
      priority: (data['priority'] as num?)?.toInt() ?? 1,
      createdAt: _parseDate(data['createdAt']),
      invitedAt: _parseDate(data['invitedAt']),
      respondedAt: _parseDate(data['respondedAt']),
      expiresAt: _parseDate(data['expiresAt']),
      fcmToken: data['fcmToken'] as String?,
    );
  }

  // Mengubah data kontak menjadi Map untuk Firestore.
  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'relation': relation,
      'phone': phone,
      'email': email,
      'invitedUserUid': invitedUserUid,
      'status': status,
      'isActive': isActive,
      'priority': priority,
      'createdAt': createdAt,
      'invitedAt': invitedAt,
      'respondedAt': respondedAt,
      'expiresAt': expiresAt,
      'fcmToken': fcmToken,
    };
  }

  // Dipertahankan sementara untuk kompatibilitas kode lama.
  static final List<EmergencyContact> all = [];
}
