
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/auth_session.dart';
import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/user_profile_service.dart';

import 'dashboard_screen.dart';
import 'partner_home_screen.dart';

class LoginScreen extends StatefulWidget {
  final UserRole role;

  const LoginScreen({
    super.key,
    required this.role,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();

  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _hide = true;
  bool _isRegister = true;
  bool _emailLoading = false;
  bool _resetLoading = false;
  bool _googleLoading = false;
  String? _error;

  bool get _isPatient => widget.role == UserRole.patient;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  // Mengarahkan pengguna ke halaman utama sesuai peran.
  void _enter() {
    final Widget next = _isPatient
        ? const DashboardScreen()
        : const PartnerHomeScreen();

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => next),
      (route) => false,
    );
  }

  // Login atau daftar menggunakan email & kata sandi.
  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _emailLoading = true;
      _error = null;
    });

    final email = _email.text.trim();
    final password = _password.text;

    try {
      final user = _isRegister
          ? await AuthService.registerWithEmail(email, password)
          : await AuthService.signInWithEmail(email, password);

      if (user == null) {
        throw Exception('Akun Firebase tidak berhasil dibuat atau ditemukan.');
      }

      await _completeFirebaseLogin();

      if (!mounted) return;
      _enter();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _isRegister
            ? 'Pendaftaran gagal: ${_friendlyAuthError(e)}'
            : 'Login gagal: ${_friendlyAuthError(e)}';
      });
    } finally {
      if (mounted) {
        setState(() {
          _emailLoading = false;
        });
      }
    }
  }

  Future<void> _completeFirebaseLogin() async {
    final role = _isPatient ? 'patient' : 'partner';
    final profile = await UserProfileService().saveProfileAfterLogin(
      role: role,
    );

    AuthSession.loginExternal(
      r: widget.role,
      displayName: profile.name,
      mail: profile.email,
    );

    UserProfile.current
      ..uid = profile.uid
      ..name = profile.name
      ..email = profile.email
      ..age = profile.age
      ..medicalHistory = profile.medicalHistory
      ..role = profile.role;
  }

  String _friendlyAuthError(Object error) {
    final message = error.toString();
    if (message.contains('email-already-in-use')) {
      return 'Email sudah terdaftar. Silakan masuk.';
    }
    if (message.contains('invalid-credential') ||
        message.contains('wrong-password') ||
        message.contains('user-not-found')) {
      return 'Email atau kata sandi salah.';
    }
    if (message.contains('weak-password')) {
      return 'Kata sandi terlalu lemah.';
    }
    if (message.contains('network-request-failed')) {
      return 'Tidak dapat terhubung ke layanan autentikasi.';
    }
    return message.replaceFirst('Exception: ', '');
  }

  Future<void> _forgotPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _error = 'Masukkan email akun terlebih dahulu.';
      });
      return;
    }

    setState(() {
      _resetLoading = true;
      _error = null;
    });

    try {
      await AuthService.sendPasswordResetEmail(email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Link reset password sudah dikirim ke $email. Periksa inbox dan folder spam.',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = switch (e.code) {
          'user-not-found' => 'Email tersebut belum terdaftar.',
          'invalid-email' => 'Format email tidak valid.',
          'network-request-failed' =>
            'Tidak dapat terhubung ke layanan Firebase.',
          _ => 'Gagal mengirim link reset password. Coba lagi.',
        };
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _friendlyAuthError(e));
    } finally {
      if (mounted) setState(() => _resetLoading = false);
    }
  }

  // Login Google sekaligus menyimpan profil ke Firestore.
  Future<void> _googleLogin() async {
    setState(() {
      _googleLoading = true;
      _error = null;
    });

    try {
      // 1. Login menggunakan akun Google.
      final user = await AuthService.signInWithGoogle();

      if (user == null) {
        throw Exception('Akun Google tidak ditemukan.');
      }

      // 2. Menentukan peran pengguna.
      final role = _isPatient ? 'patient' : 'partner';

      // 3. Menyimpan atau mengambil profil dari Firestore.
      final profile = await UserProfileService()
          .saveGoogleProfile(role: role);

      // 4. Mengambil informasi akun.
      final name = user.displayName ?? user.email ?? 'Pengguna';
      final mail = user.email ?? '';

      // 5. Menyimpan sesi login aplikasi.
      AuthSession.loginExternal(
        r: widget.role,
        displayName: name,
        mail: mail,
      );

      // 6. Memperbarui profil lokal aplikasi.
      UserProfile.current.uid = profile.uid;
      UserProfile.current.name = profile.name;
      UserProfile.current.email = profile.email;
      UserProfile.current.age = profile.age;
      UserProfile.current.medicalHistory =
          profile.medicalHistory;
      UserProfile.current.role = profile.role;

      if (!mounted) return;

      // 7. Masuk ke halaman utama.
      _enter();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = 'Login Google gagal: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _googleLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isRegister
              ? (_isPatient ? 'Daftar Pasien' : 'Daftar Partner')
              : (_isPatient ? 'Login Pasien' : 'Login Partner'),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isRegister
                    ? (_isPatient
                        ? 'Buat akun Pasien'
                        : 'Buat akun Partner')
                    : (_isPatient
                        ? 'Masuk sebagai Pasien'
                        : 'Masuk sebagai Partner'),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 20),

              // Tombol login Google.
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed:
                      _googleLoading ? null : _googleLogin,
                  icon: _googleLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.account_circle),
                  label: const Text(
                    'Lanjutkan dengan Google',
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              const Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 12,
                    ),
                    child: Text(
                      'atau',
                      style: TextStyle(
                        color: Colors.black54,
                      ),
                    ),
                  ),
                  Expanded(child: Divider()),
                ],
              ),

              const SizedBox(height: 16),

              // Input email.
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  border: OutlineInputBorder(),
                ),
                validator: (v) {
                  if (v == null || !v.contains('@')) {
                    return 'Format email salah';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 12),

              // Input kata sandi.
              TextFormField(
                controller: _password,
                obscureText: _hide,
                decoration: InputDecoration(
                  labelText: 'Kata sandi',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _hide
                          ? Icons.visibility
                          : Icons.visibility_off,
                    ),
                    onPressed: () {
                      setState(() {
                        _hide = !_hide;
                      });
                    },
                  ),
                ),
                validator: (v) {
                  if (v == null || v.length < 6) {
                    return 'Kata sandi minimal 6 karakter';
                  }
                  return null;
                },
              ),

              if (!_isRegister) ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _emailLoading || _resetLoading
                        ? null
                        : _forgotPassword,
                    child: _resetLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Lupa password?'),
                  ),
                ),
              ],

              // Pesan error.
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: Colors.red,
                  ),
                ),
              ],

              const SizedBox(height: 20),

              // Tombol login / daftar email.
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _emailLoading ? null : _submit,
                  child: _emailLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(_isRegister ? 'Daftar dengan Email' : 'Masuk'),
                ),
              ),

              const SizedBox(height: 8),

              Center(
                child: TextButton(
                  onPressed: _emailLoading
                      ? null
                      : () {
                          setState(() {
                            _isRegister = !_isRegister;
                            _error = null;
                          });
                        },
                  child: Text(
                    _isRegister
                        ? 'Sudah punya akun? Masuk'
                        : 'Belum punya akun? Daftar dengan Email',
                  ),
                ),
              ),

              const SizedBox(height: 24),

              if (_isRegister)
                const Text(
                  'Buat akun terlebih dahulu dengan email aktif. Setelah berhasil, akun ini dapat digunakan untuk login dan kata sandinya dapat diubah dari Profil.',
                  style: TextStyle(color: Colors.black54),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
