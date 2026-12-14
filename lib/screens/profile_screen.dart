import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../models/user_profile.dart';
import 'subscription_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _age;
  late final TextEditingController _email;
  late final TextEditingController _history;

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = UserProfile.current;
    _name = TextEditingController(text: p.name);
    _age = TextEditingController(text: p.age);
    _email = TextEditingController(text: p.email);
    _history = TextEditingController(text: p.medicalHistory);
    _loadProfileFromFirestore();
  }

  Future<void> _loadProfileFromFirestore() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (!doc.exists || !mounted) return;
      final data = doc.data()!;
      setState(() {
        _name.text = (data['name'] as String?) ?? _name.text;
        _age.text = (data['age'] as String?) ?? _age.text;
        _email.text = (data['email'] as String?) ?? user.email ?? _email.text;
        _history.text =
            (data['medicalHistory'] as String?) ?? _history.text;
        UserProfile.current
          ..uid = user.uid
          ..name = _name.text
          ..age = _age.text
          ..email = _email.text
          ..medicalHistory = _history.text;
      });
    } catch (e) {
      debugPrint('Gagal memuat profil dari Firestore: $e');
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _age.dispose();
    _email.dispose();
    _history.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() => _saving = true);

    final name = _name.text.trim();
    final age = _age.text.trim();
    final email = _email.text.trim();
    final history = _history.text.trim();

    UserProfile.current
      ..name = name
      ..age = age
      ..email = email
      ..medicalHistory = history;

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'uid': user.uid,
          'name': name,
          'age': age,
          'email': email,
          'medicalHistory': history,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profil berhasil disimpan ke akun'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menyimpan profil: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              const CircleAvatar(
                radius: 40,
                child: Icon(Icons.person, size: 40),
              ),
              const SizedBox(height: 16),
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: FirebaseAuth.instance.currentUser == null
                    ? null
                    : FirebaseFirestore.instance
                        .collection('users')
                        .doc(FirebaseAuth.instance.currentUser!.uid)
                        .snapshots(),
                builder: (context, snapshot) {
                  final sub = snapshot.data?.data()?['subscriptionStatus']
                          ?.toString()
                          .toLowerCase() ??
                      'free';
                  final isPro = sub == 'pro';
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: isPro
                          ? Colors.amber.shade100
                          : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isPro
                            ? Colors.amber.shade700
                            : Colors.grey.shade400,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isPro
                              ? Icons.workspace_premium
                              : Icons.person_outline,
                          color: isPro
                              ? Colors.amber.shade900
                              : Colors.grey.shade700,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isPro
                                    ? 'AKUN PRO • 24/7 NONSTOP'
                                    : 'AKUN GRATIS • BATAS 1 JAM',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: isPro
                                      ? Colors.amber.shade900
                                      : Colors.grey.shade800,
                                ),
                              ),
                              Text(
                                isPro
                                    ? 'Pemantauan tanpa batas waktu aktif.'
                                    : 'Upgrade ke Pro untuk pemantauan 24/7.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isPro
                                      ? Colors.amber.shade900
                                      : Colors.grey.shade700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(
                    labelText: 'Nama', border: OutlineInputBorder()),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Nama wajib diisi' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _age,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Usia', border: OutlineInputBorder()),
                validator: (v) =>
                    (v == null || int.tryParse(v) == null) ? 'Isi usia dengan angka' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                    labelText: 'Email', border: OutlineInputBorder()),
                validator: (v) =>
                    (v == null || !v.contains('@')) ? 'Format email salah' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _history,
                maxLines: 3,
                decoration: const InputDecoration(
                    labelText: 'Riwayat kondisi (opsional)',
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save),
                  label: const Text('Simpan'),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SubscriptionScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.workspace_premium),
                  label: const Text('Upgrade Paket Pro (24/7)'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}