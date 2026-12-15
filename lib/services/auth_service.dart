import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

class AuthService {
  static bool _initialized = false;

  static Future<void> _ensureInit() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize();
    _initialized = true;
  }

  /// Masuk dengan akun Google lalu hubungkan ke Firebase Auth.
  static Future<User?> signInWithGoogle() async {
    await _ensureInit();
    final googleUser = await GoogleSignIn.instance.authenticate();
    final idToken = googleUser.authentication.idToken;
    final credential = GoogleAuthProvider.credential(idToken: idToken);
    final result =
        await FirebaseAuth.instance.signInWithCredential(credential);
    return result.user;
  }

  /// Masuk dengan email & kata sandi melalui Firebase Auth.
  static Future<User?> signInWithEmail(String email, String password) async {
    final result = await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return result.user;
  }

  /// Mendaftar akun baru menggunakan email & kata sandi melalui Firebase Auth.
  static Future<User?> registerWithEmail(String email, String password) async {
    final result = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return result.user;
  }

  /// Mengirim email reset kata sandi ke alamat akun Firebase.
  static Future<void> sendPasswordResetEmail(String email) async {
    final normalizedEmail = email.trim();
    if (normalizedEmail.isEmpty) {
      throw const FormatException('Email wajib diisi.');
    }

    await FirebaseAuth.instance.sendPasswordResetEmail(
      email: normalizedEmail,
    );
  }

  /// Mengembalikan true bila akun saat ini dibuat dengan email/password.
  static bool get hasPasswordProvider {
    final user = FirebaseAuth.instance.currentUser;
    return user?.providerData.any(
          (provider) => provider.providerId == 'password',
        ) ??
        false;
  }

  /// Mengubah kata sandi setelah memverifikasi kata sandi lama.
  static Future<void> updatePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) {
      throw Exception('Belum ada akun email yang sedang login.');
    }

    final credential = EmailAuthProvider.credential(
      email: user.email!,
      password: currentPassword,
    );
    await user.reauthenticateWithCredential(credential);
    await user.updatePassword(newPassword);
  }

  static Future<void> signOut() async {
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
  }
}
