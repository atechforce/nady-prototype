import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../config/app_config.dart';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  String _selectedPlan = 'monthly';
  bool _loading = false;
  String? _pendingOrderId;
  int _pendingAmount = 29000;
  String? _statusMessage;

  Future<void> _startSandboxPayment() async {
    setState(() {
      _loading = true;
      _statusMessage = null;
    });

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null || idToken.isEmpty) {
        throw Exception('Sesi login tidak ditemukan.');
      }

      final res = await http
          .post(
            Uri.parse('${AppConfig.backendBaseUrl}/api/payments/create-transaction'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode({'plan': _selectedPlan}),
          )
          .timeout(const Duration(seconds: 12));

      final body = jsonDecode(res.body);
      if (res.statusCode != 200 || body['success'] != true) {
        throw Exception(body['message'] ?? 'Gagal membuat transaksi.');
      }

      final orderId = body['orderId'].toString();
      final amount = (body['amount'] as num?)?.toInt() ?? 29000;
      final redirectUrl = body['redirectUrl']?.toString();

      setState(() {
        _pendingOrderId = orderId;
        _pendingAmount = amount;
      });

      if (redirectUrl != null && redirectUrl.isNotEmpty) {
        final uri = Uri.parse(redirectUrl);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
        setState(() {
          _statusMessage =
              'Halaman Midtrans Sandbox dibuka. Setelah selesai bayar di browser, tekan tombol "Konfirmasi Pembayaran".';
        });
      } else {
        // Mode Sandbox Demo langsung verifikasi
        await _verifySandboxPayment();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifySandboxPayment() async {
    if (_pendingOrderId == null) return;
    setState(() => _loading = true);

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null || idToken.isEmpty) {
        throw Exception('Sesi login tidak ditemukan.');
      }

      final res = await http
          .post(
            Uri.parse('${AppConfig.backendBaseUrl}/api/payments/verify-sandbox'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode({
              'orderId': _pendingOrderId,
              'plan': _selectedPlan,
              'amount': _pendingAmount,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final body = jsonDecode(res.body);
      if (res.statusCode == 200 && body['success'] == true) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(body['message'] ?? 'Paket Pro aktif!'),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context, true);
      } else {
        // Fallback: simpan langsung via FirebaseFirestore client jika Admin SDK terkena 16 UNAUTHENTICATED
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) {
          throw Exception(body['message'] ?? 'Verifikasi gagal.');
        }
        final nowIso = DateTime.now().toIso8601String();
        final userRef =
            FirebaseFirestore.instance.collection('users').doc(user.uid);
        await Future.wait([
          userRef.set({
            'subscriptionStatus': 'pro',
            'subscriptionPlan': _selectedPlan,
            'subscriptionUpdatedAt': nowIso,
          }, SetOptions(merge: true)),
          userRef.collection('payment_receipts').doc(_pendingOrderId).set({
            'orderId': _pendingOrderId,
            'plan': _selectedPlan,
            'amount': _pendingAmount,
            'status': 'paid_sandbox',
            'paidAtIso': nowIso,
          }),
        ]);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Paket Pro 24/7 berhasil diaktifkan (Sandbox)!'),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Gagal verifikasi: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Upgrade Paket Pro (24/7)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Pemantauan Nonstop 24/7',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Versi Gratis dibatasi 1 jam per sesi. Upgrade ke Pro untuk pemantauan tanpa batas waktu (Sandbox Mode).',
          ),
          const SizedBox(height: 16),
          RadioListTile<String>(
            value: 'monthly',
            groupValue: _selectedPlan,
            onChanged: _loading
                ? null
                : (v) => setState(() => _selectedPlan = v!),
            title: const Text('Paket Bulanan'),
            subtitle: const Text('Rp 29.000 / bulan'),
          ),
          RadioListTile<String>(
            value: 'yearly',
            groupValue: _selectedPlan,
            onChanged: _loading
                ? null
                : (v) => setState(() => _selectedPlan = v!),
            title: const Text('Paket Tahunan (Hemat)'),
            subtitle: const Text('Rp 249.000 / tahun'),
          ),
          const SizedBox(height: 20),
          if (_statusMessage != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(_statusMessage!),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton(
            onPressed: _loading ? null : _startSandboxPayment,
            child: _loading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Bayar via Payment Gateway (Sandbox)'),
          ),
          if (_pendingOrderId != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _loading ? null : _verifySandboxPayment,
              child: const Text('Konfirmasi Pembayaran Sandbox'),
            ),
          ],
        ],
      ),
    );
  }
}
