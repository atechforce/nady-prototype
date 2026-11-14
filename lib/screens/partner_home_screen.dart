import 'package:flutter/material.dart';
import '../models/auth_session.dart';
import '../models/monitoring_records.dart';
import 'role_selection_screen.dart';

class PartnerHomeScreen extends StatefulWidget {
  const PartnerHomeScreen({super.key});

  @override
  State<PartnerHomeScreen> createState() => _PartnerHomeScreenState();
}

class _PartnerHomeScreenState extends State<PartnerHomeScreen> {
  void _respond(AlertEvent e, PartnerResponse r) {
    setState(() => e.response = r);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Respons tercatat untuk ${e.patientName}')),
    );
  }

  Widget _emptyCard() {
    final color = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: color.primaryContainer,
              child: Icon(Icons.notifications_none,
                  color: color.primary, size: 28),
            ),
            const SizedBox(height: 12),
            const Text('Belum ada peringatan',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text(
              'Saat pasien terdeteksi cemas dan tidak membatalkan '
              'peringatan, notifikasi akan tampil di sini.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }

  Widget _alertCard(AlertEvent e) {
    final answered = e.response != PartnerResponse.none;
    return Card(
      elevation: 0,
      color: answered ? Colors.white : Colors.red.shade50,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${e.patientName} menunjukkan tanda kecemasan',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
              'Pukul ${formatClock(e.time)} • skor '
              '${e.score.toStringAsFixed(0)}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 4),
            const Text(
              'Saran: tetap tenang, hubungi atau temui pasien, ajak bernapas '
              'pelan.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            if (answered)
              Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 18),
                  const SizedBox(width: 6),
                  Text(e.response.label,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => _respond(e, PartnerResponse.calling),
                    child: const Text('Saya menghubungi'),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _respond(e, PartnerResponse.onTheWay),
                    child: const Text('Saya menuju lokasi'),
                  ),
                  OutlinedButton(
                    onPressed: () => _respond(e, PartnerResponse.unavailable),
                    child: const Text('Tidak bisa sekarang'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final events = AlertStore.events;
    return Scaffold(
      appBar: AppBar(
        title: const Text('NaDy Partner',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: 'Keluar',
            icon: const Icon(Icons.logout),
            onPressed: () => logoutToRoleSelection(context),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.amber.shade50,
            padding: const EdgeInsets.all(8),
            child: const Text(
              'Prototype: peringatan berasal dari aplikasi yang sama, bukan '
              'dari perangkat pasien lain.',
              style: TextStyle(fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('Halo, ${AuthSession.name ?? 'Partner'}!',
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                const Text(
                  'Kamu terdaftar sebagai orang terdekat. Peringatan dari '
                  'pasien muncul di sini.',
                  style: TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 16),
                if (events.isEmpty)
                  _emptyCard()
                else
                  for (final e in events) ...[
                    _alertCard(e),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}