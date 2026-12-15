import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

/// Satu giliran percakapan yang dikirim ke server.
/// role harus 'user' atau 'model' (sesuai validasi di backend/server.js).
class ChatTurn {
  final String role;
  final String text;
  const ChatTurn(this.role, this.text);

  Map<String, dynamic> toJson() => {'role': role, 'text': text};
}

class ChatException implements Exception {
  final String message;
  ChatException(this.message);

  @override
  String toString() => message;
}

/// Klien untuk backend NaDy (Express + Gemini).
/// Endpoint: POST {baseUrl}/api/chat  dan  GET {baseUrl}/
class ChatService {
  /// Alamat server. Bisa diubah dari aplikasi (ikon server di layar chatbot)
  /// atau saat build: --dart-define=BACKEND_URL=http://192.168.1.10:3000
  ///
  /// Emulator Android : http://10.0.2.2:3000
  /// HP via USB       : http://127.0.0.1:3000  (setelah: adb reverse tcp:3000 tcp:3000)
  /// HP via Wi-Fi     : http://IP-LAPTOP:3000
  static String get baseUrl => AppConfig.backendBaseUrl;
  static set baseUrl(String value) => AppConfig.backendBaseUrl = value;

  static const Duration timeout = Duration(seconds: 25);

  static String normalize(String url) {
    var u = url.trim();
    if (u.isEmpty) return u;
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      u = 'http://$u';
    }
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  static void setBaseUrl(String url) {
    baseUrl = normalize(url);
  }

  /// Cek apakah server terjangkau.
  static Future<bool> ping() async {
    try {
      final res =
          await http.get(Uri.parse('$baseUrl/')).timeout(const Duration(seconds: 6));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Kirim pesan ke server dan kembalikan jawaban AI.
  /// Melempar [ChatException] bila gagal (server mati, timeout, error AI).
  static Future<String> send(String message, List<ChatTurn> history) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw ChatException('Silakan login terlebih dahulu untuk menggunakan chatbot.');
    }

    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw ChatException('Sesi login tidak tersedia. Silakan login kembali.');
    }

    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final res = await http
            .post(
              Uri.parse('$baseUrl/api/chat'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $idToken',
              },
              body: jsonEncode({
                'message': message,
                'history': history.map((h) => h.toJson()).toList(),
              }),
            )
            .timeout(timeout);

        if (res.statusCode >= 500 || res.statusCode == 408 || res.statusCode == 429) {
          lastError = ChatException('Server sementara tidak tersedia.');
          if (attempt < 2) {
            await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
            continue;
          }
        }
        return _parse(res);
      } on ChatException catch (e) {
        lastError = e;
        rethrow;
      } on TimeoutException catch (e) {
        lastError = e;
        if (attempt < 2) {
          await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
          continue;
        }
      } catch (e) {
        lastError = e;
        if (attempt < 2) {
          await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
          continue;
        }
      }
    }

    if (lastError is TimeoutException) {
      throw ChatException('Server tidak menjawab setelah beberapa percobaan.');
    }
    if (lastError is ChatException) throw lastError as ChatException;
    throw ChatException('Tidak dapat terhubung ke server setelah beberapa percobaan.');
  }

  static String _parse(http.Response res) {
    Map<String, dynamic>? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      data = null;
    }

    if (res.statusCode == 200 &&
        data != null &&
        data['success'] == true &&
        data['reply'] is String) {
      final reply = (data['reply'] as String).trim();
      if (reply.isNotEmpty) return reply;
    }

    final serverMessage = data?['message'];
    throw ChatException(
      serverMessage is String
          ? serverMessage
          : 'Respons server tidak dikenali (kode ${res.statusCode}).',
    );
  }
}
