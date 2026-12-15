import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// Pengiriman notifikasi melalui backend terautentikasi.
/// Credential Firebase tidak disimpan di aplikasi client.
class NotificationService {
  /// Memicu pengiriman peringatan ke kontak aktif melalui backend.
  static Future<int> sendAnxietyAlert() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return 0;

      final idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) return 0;

      final response = await http
          .post(
            Uri.parse('${AppConfig.backendBaseUrl}/api/alerts/trigger'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode({'score': 70}),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        debugPrint('[NotificationService] Gagal: ${response.statusCode}');
        return 0;
      }

      final data = jsonDecode(response.body);
      return data is Map && data['success'] == true ? 1 : 0;
    } catch (e) {
      debugPrint('[NotificationService] Error: $e');
      return 0;
    }
  }
}
